-- Automated Mail System - Phase 5-7 backend automation engine
--
-- Adds:
--   * server-side OAuth credential storage (refresh token in Supabase Vault)
--   * reliable scheduled email claiming / retry metadata
--   * automation rules / auto-reply execution history and dedup state
--   * protected notification records and FCM device tokens
--   * service-role-only RPCs used by the Edge Functions
--   * pg_cron + pg_net trigger that invokes `automation-engine` every minute

create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;

-- ---------------------------------------------------------------------------
-- Notification / preference / automation column extensions
-- ---------------------------------------------------------------------------

alter table public.notifications
  drop constraint if exists notifications_type_check;
alter table public.notifications
  add constraint notifications_type_check
  check (type in (
    'new_email',
    'scheduled_email',
    'automation_activity',
    'system',
    'reminder',
    'automation_failed'
  ));
alter table public.notifications
  add column if not exists read_at timestamptz;

alter table public.notification_preferences
  add column if not exists utc_offset_minutes integer not null default 0;
alter table public.notification_preferences
  drop constraint if exists notification_preferences_utc_offset_check;
alter table public.notification_preferences
  add constraint notification_preferences_utc_offset_check
  check (utc_offset_minutes between -840 and 840);

alter table public.reminders
  add column if not exists notified_at timestamptz;

alter table public.scheduled_emails
  add column if not exists attempts integer not null default 0;
alter table public.scheduled_emails
  add column if not exists last_attempt_at timestamptz;
alter table public.scheduled_emails
  add column if not exists next_attempt_at timestamptz;
alter table public.scheduled_emails
  add column if not exists claim_token uuid;
alter table public.scheduled_emails
  add column if not exists locked_at timestamptz;
alter table public.scheduled_emails
  drop constraint if exists scheduled_emails_attempts_check;
alter table public.scheduled_emails
  add constraint scheduled_emails_attempts_check check (attempts >= 0);

create index if not exists scheduled_emails_due_idx
  on public.scheduled_emails (coalesce(next_attempt_at, scheduled_at))
  where status in ('scheduled', 'sending');

alter table public.auto_reply_history
  drop constraint if exists auto_reply_history_status_check;
alter table public.auto_reply_history
  add constraint auto_reply_history_status_check
  check (status in ('sending', 'sent', 'skipped', 'failed'));
alter table public.auto_reply_history
  add column if not exists attempts integer not null default 1;
alter table public.auto_reply_history
  add column if not exists reply_message_id text;

drop index if exists public.auto_reply_history_user_thread_sent_key;
create unique index if not exists auto_reply_history_user_thread_active_key
  on public.auto_reply_history (user_id, thread_id)
  where thread_id is not null and status in ('sending', 'sent');

create unique index if not exists auto_reply_templates_single_active_idx
  on public.auto_reply_templates (user_id)
  where is_active = true;

-- ---------------------------------------------------------------------------
-- Internal credential, state and history tables (not directly client-accessible)
-- ---------------------------------------------------------------------------

create table if not exists public.gmail_credentials (
  user_id uuid primary key references auth.users (id) on delete cascade,
  account_id uuid not null references public.connected_accounts (id) on delete cascade,
  vault_secret_id uuid not null,
  email text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.gmail_credentials is
  'Service-only pointer from a Supabase user to a Gmail refresh token stored in Supabase Vault.';

create table if not exists public.automation_account_state (
  user_id uuid primary key references auth.users (id) on delete cascade,
  account_id uuid,
  last_history_id text,
  last_polled_at timestamptz,
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.automation_account_state is
  'Per-user Gmail history cursor used by the server-side automation engine.';

create table if not exists public.automation_processed_messages (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  account_id uuid,
  gmail_message_id text not null,
  thread_id text,
  rfc_message_id text,
  references_header text,
  sender_email text,
  sender_name text,
  subject text,
  snippet text,
  label_ids text[] not null default '{}',
  status text not null default 'processed'
    constraint automation_processed_messages_status_check
    check (status in ('processed', 'skipped')),
  rules_matched integer not null default 0
    constraint automation_processed_messages_rules_matched_check
    check (rules_matched >= 0),
  auto_reply_status text not null default 'none'
    constraint automation_processed_messages_auto_reply_status_check
    check (auto_reply_status in (
      'none', 'pending', 'sent', 'skipped', 'failed', 'exhausted'
    )),
  auto_reply_attempts integer not null default 0
    constraint automation_processed_messages_auto_reply_attempts_check
    check (auto_reply_attempts >= 0),
  auto_reply_next_attempt_at timestamptz,
  auto_reply_history_id uuid,
  processed_at timestamptz not null default now(),
  constraint automation_processed_messages_user_message_key
    unique (user_id, gmail_message_id)
);

comment on table public.automation_processed_messages is
  'Deduplication ledger so each incoming Gmail message is evaluated once (plus retried auto-replies).';

create index if not exists automation_processed_messages_retry_idx
  on public.automation_processed_messages (
    user_id,
    auto_reply_status,
    auto_reply_next_attempt_at
  );

create table if not exists public.automation_rule_runs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  rule_id uuid references public.email_automation_rules (id) on delete set null,
  rule_name text not null,
  gmail_message_id text not null,
  thread_id text,
  sender_email text,
  subject text,
  actions_applied jsonb not null default '[]'::jsonb
    constraint automation_rule_runs_actions_is_array
    check (jsonb_typeof(actions_applied) = 'array'),
  status text not null default 'succeeded'
    constraint automation_rule_runs_status_check
    check (status in ('succeeded', 'partial', 'failed')),
  error_message text,
  executed_at timestamptz not null default now()
);

comment on table public.automation_rule_runs is
  'User-visible execution history for automation rules.';

create index if not exists automation_rule_runs_user_executed_idx
  on public.automation_rule_runs (user_id, executed_at desc);
create unique index if not exists automation_rule_runs_dedup_idx
  on public.automation_rule_runs (user_id, rule_id, gmail_message_id)
  where rule_id is not null;

create table if not exists public.automation_engine_runs (
  id uuid primary key default gen_random_uuid(),
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  status text not null default 'running'
    constraint automation_engine_runs_status_check
    check (status in ('running', 'succeeded', 'failed', 'timeout')),
  stats jsonb not null default '{}'::jsonb
    constraint automation_engine_runs_stats_is_object
    check (jsonb_typeof(stats) = 'object'),
  error_message text
);

comment on table public.automation_engine_runs is
  'Internal observability log for automation-engine invocations.';

create unique index if not exists automation_engine_runs_single_running_idx
  on public.automation_engine_runs (status)
  where status = 'running';

create table if not exists public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  platform text not null
    constraint device_tokens_platform_check
    check (platform in ('android', 'ios', 'web', 'windows', 'macos', 'linux')),
  token text not null
    constraint device_tokens_token_not_blank
    check (length(btrim(token)) > 0),
  device_label text,
  app_version text,
  is_active boolean not null default true,
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint device_tokens_user_token_key unique (user_id, token)
);

comment on table public.device_tokens is
  'FCM registration tokens for the signed-in user. One token is only ever active for one user.';

create index if not exists device_tokens_user_active_idx
  on public.device_tokens (user_id, is_active);
create index if not exists device_tokens_token_idx
  on public.device_tokens (token);

drop trigger if exists device_tokens_set_updated_at on public.device_tokens;
create trigger device_tokens_set_updated_at
  before update on public.device_tokens
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Vault cleanup and service-role credential helpers
-- ---------------------------------------------------------------------------

create or replace function public.cleanup_gmail_vault_secret()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from vault.secrets where id = old.vault_secret_id;
  return old;
end;
$$;

revoke all on function public.cleanup_gmail_vault_secret() from public, anon, authenticated;

drop trigger if exists gmail_credentials_cleanup_vault on public.gmail_credentials;
create trigger gmail_credentials_cleanup_vault
  after delete on public.gmail_credentials
  for each row execute function public.cleanup_gmail_vault_secret();

create or replace function public.store_gmail_credential(
  p_user_id uuid,
  p_email text,
  p_refresh_token text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_account_id uuid;
  v_secret_id uuid;
  v_email text := lower(btrim(coalesce(p_email, '')));
begin
  if p_user_id is null or v_email = '' or coalesce(btrim(p_refresh_token), '') = '' then
    raise exception 'invalid credential input' using errcode = '22023';
  end if;

  insert into public.connected_accounts (
    user_id, provider, provider_account_id, email, scopes, status,
    connected_at, last_synced_at, disconnected_at
  )
  values (
    p_user_id, 'gmail', v_email, v_email,
    array['https://www.googleapis.com/auth/gmail.modify'],
    'connected', now(), now(), null
  )
  on conflict (user_id, provider, provider_account_id) do update
    set email = excluded.email,
        scopes = excluded.scopes,
        status = 'connected',
        last_synced_at = now(),
        disconnected_at = null
  returning id into v_account_id;

  -- Trigger removes any previous Vault secret.
  delete from public.gmail_credentials where user_id = p_user_id;
  delete from vault.secrets where name = 'gmail_refresh_' || p_user_id::text;

  select vault.create_secret(
    p_refresh_token,
    'gmail_refresh_' || p_user_id::text,
    'Gmail refresh token for AutoMail'
  ) into v_secret_id;

  insert into public.gmail_credentials (
    user_id, account_id, vault_secret_id, email
  )
  values (p_user_id, v_account_id, v_secret_id, v_email);

  return v_account_id;
end;
$$;

revoke all on function public.store_gmail_credential(uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.store_gmail_credential(uuid, text, text)
  to service_role;

create or replace function public.get_gmail_refresh_token(p_user_id uuid)
returns table (account_id uuid, email text, refresh_token text)
language sql
security definer
set search_path = ''
as $$
  select gc.account_id, gc.email, ds.decrypted_secret
  from public.gmail_credentials gc
  join vault.decrypted_secrets ds on ds.id = gc.vault_secret_id
  where gc.user_id = p_user_id
  limit 1;
$$;

revoke all on function public.get_gmail_refresh_token(uuid)
  from public, anon, authenticated;
grant execute on function public.get_gmail_refresh_token(uuid) to service_role;

create or replace function public.list_gmail_credentials()
returns table (user_id uuid, account_id uuid, email text, refresh_token text)
language sql
security definer
set search_path = ''
as $$
  select gc.user_id, gc.account_id, gc.email, ds.decrypted_secret
  from public.gmail_credentials gc
  join vault.decrypted_secrets ds on ds.id = gc.vault_secret_id;
$$;

revoke all on function public.list_gmail_credentials()
  from public, anon, authenticated;
grant execute on function public.list_gmail_credentials() to service_role;

create or replace function public.delete_gmail_credential(p_user_id uuid)
returns table (email text, refresh_token text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text;
  v_token text;
begin
  select gc.email, ds.decrypted_secret
    into v_email, v_token
  from public.gmail_credentials gc
  join vault.decrypted_secrets ds on ds.id = gc.vault_secret_id
  where gc.user_id = p_user_id;

  delete from public.gmail_credentials where user_id = p_user_id;

  update public.connected_accounts
    set status = 'disconnected',
        disconnected_at = now()
  where user_id = p_user_id
    and provider = 'gmail';

  if v_email is not null then
    return query select v_email, v_token;
  end if;
end;
$$;

revoke all on function public.delete_gmail_credential(uuid)
  from public, anon, authenticated;
grant execute on function public.delete_gmail_credential(uuid) to service_role;

-- ---------------------------------------------------------------------------
-- Engine coordination and queue RPCs
-- ---------------------------------------------------------------------------

create or replace function public.claim_automation_engine_run()
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  update public.automation_engine_runs
    set status = 'timeout',
        finished_at = now(),
        error_message = 'Previous run exceeded the lock window'
  where status = 'running'
    and started_at < now() - interval '5 minutes';

  begin
    insert into public.automation_engine_runs default values
    returning id into v_id;
  exception when unique_violation then
    return null;
  end;

  return v_id;
end;
$$;

revoke all on function public.claim_automation_engine_run()
  from public, anon, authenticated;
grant execute on function public.claim_automation_engine_run() to service_role;

create or replace function public.claim_due_scheduled_emails(p_limit integer default 10)
returns setof public.scheduled_emails
language sql
security definer
set search_path = ''
as $$
  with due as (
    select se.id
    from public.scheduled_emails se
    where (
      se.status = 'scheduled'
      and coalesce(se.next_attempt_at, se.scheduled_at) <= now()
    ) or (
      se.status = 'sending'
      and (
        (se.locked_at is not null and se.locked_at < now() - interval '10 minutes')
        or (se.locked_at is null and coalesce(se.last_attempt_at, se.updated_at) < now() - interval '10 minutes')
      )
    )
    order by coalesce(se.next_attempt_at, se.scheduled_at) asc
    limit greatest(1, least(coalesce(p_limit, 10), 50))
    for update skip locked
  )
  update public.scheduled_emails se
    set status = 'sending',
        attempts = se.attempts + 1,
        last_attempt_at = now(),
        locked_at = now(),
        claim_token = gen_random_uuid(),
        error_message = null
  from due
  where se.id = due.id
  returning se.*;
$$;

revoke all on function public.claim_due_scheduled_emails(integer)
  from public, anon, authenticated;
grant execute on function public.claim_due_scheduled_emails(integer) to service_role;

create or replace function public.increment_rule_match(p_rule_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.email_automation_rules
    set match_count = match_count + 1,
        last_matched_at = now()
  where id = p_rule_id;
$$;

revoke all on function public.increment_rule_match(uuid)
  from public, anon, authenticated;
grant execute on function public.increment_rule_match(uuid) to service_role;

-- ---------------------------------------------------------------------------
-- Device token registration (security definer, always scoped to auth.uid())
-- ---------------------------------------------------------------------------

create or replace function public.register_device_token(
  p_platform text,
  p_token text,
  p_device_label text default null,
  p_app_version text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_platform text := lower(btrim(coalesce(p_platform, '')));
  v_token text := btrim(coalesce(p_token, ''));
  v_id uuid;
begin
  if v_user_id is null then
    raise exception 'not authenticated' using errcode = '28000';
  end if;
  if v_token = '' or length(v_token) > 4096 then
    raise exception 'invalid device token' using errcode = '22023';
  end if;
  if v_platform not in ('android', 'ios', 'web', 'windows', 'macos', 'linux') then
    raise exception 'invalid platform' using errcode = '22023';
  end if;

  -- A device token must never deliver a previous user's notifications.
  delete from public.device_tokens
   where token = v_token
     and user_id <> v_user_id;

  insert into public.device_tokens (
    user_id, platform, token, device_label, app_version,
    is_active, last_seen_at
  )
  values (
    v_user_id, v_platform, v_token,
    nullif(btrim(coalesce(p_device_label, '')), ''),
    nullif(btrim(coalesce(p_app_version, '')), ''),
    true, now()
  )
  on conflict (user_id, token) do update
    set platform = excluded.platform,
        device_label = coalesce(excluded.device_label, public.device_tokens.device_label),
        app_version = coalesce(excluded.app_version, public.device_tokens.app_version),
        is_active = true,
        last_seen_at = now()
  returning id into v_id;

  return v_id;
end;
$$;

revoke all on function public.register_device_token(text, text, text, text)
  from public, anon;
grant execute on function public.register_device_token(text, text, text, text)
  to authenticated;

create or replace function public.unregister_device_token(p_token text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'not authenticated' using errcode = '28000';
  end if;
  delete from public.device_tokens
   where user_id = v_user_id
     and token = btrim(coalesce(p_token, ''));
end;
$$;

revoke all on function public.unregister_device_token(text)
  from public, anon;
grant execute on function public.unregister_device_token(text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- Client write guards (keep audit/engine fields immutable from clients)
-- ---------------------------------------------------------------------------

create or replace function public.guard_scheduled_email_write()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;

  if tg_op = 'INSERT' then
    new.status := 'scheduled';
    new.attempts := 0;
    new.last_attempt_at := null;
    new.next_attempt_at := null;
    new.claim_token := null;
    new.locked_at := null;
    new.gmail_message_id := null;
    new.sent_at := null;
    new.error_message := null;
    return new;
  end if;

  if old.status <> 'scheduled' then
    raise exception 'Only scheduled emails can be modified'
      using errcode = '42501';
  end if;

  if new.status not in ('scheduled', 'cancelled') then
    raise exception 'Clients may only cancel a scheduled email'
      using errcode = '42501';
  end if;

  new.attempts := old.attempts;
  new.last_attempt_at := old.last_attempt_at;
  new.next_attempt_at := old.next_attempt_at;
  new.claim_token := old.claim_token;
  new.locked_at := old.locked_at;
  new.gmail_message_id := old.gmail_message_id;
  new.sent_at := old.sent_at;
  new.error_message := old.error_message;
  new.user_id := old.user_id;
  new.created_at := old.created_at;

  return new;
end;
$$;

revoke all on function public.guard_scheduled_email_write()
  from public, anon, authenticated;

drop trigger if exists scheduled_emails_guard_write on public.scheduled_emails;
create trigger scheduled_emails_guard_write
  before insert or update on public.scheduled_emails
  for each row execute function public.guard_scheduled_email_write();

create or replace function public.guard_automation_rule_write()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;

  if tg_op = 'INSERT' then
    new.match_count := 0;
    new.last_matched_at := null;
  else
    new.match_count := old.match_count;
    new.last_matched_at := old.last_matched_at;
    new.user_id := old.user_id;
    new.created_at := old.created_at;
  end if;
  return new;
end;
$$;

revoke all on function public.guard_automation_rule_write()
  from public, anon, authenticated;

drop trigger if exists email_automation_rules_guard_write on public.email_automation_rules;
create trigger email_automation_rules_guard_write
  before insert or update on public.email_automation_rules
  for each row execute function public.guard_automation_rule_write();

create or replace function public.guard_notification_write()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;

  if tg_op = 'INSERT' then
    raise exception 'Notifications are created by the server only'
      using errcode = '42501';
  end if;

  new.id := old.id;
  new.user_id := old.user_id;
  new.title := old.title;
  new.body := old.body;
  new.type := old.type;
  new.action_route := old.action_route;
  new.metadata := old.metadata;
  new.created_at := old.created_at;
  new.read_at := case when new.is_read then coalesce(old.read_at, now()) else null end;
  return new;
end;
$$;

revoke all on function public.guard_notification_write()
  from public, anon, authenticated;

drop trigger if exists notifications_guard_write on public.notifications;
create trigger notifications_guard_write
  before insert or update on public.notifications
  for each row execute function public.guard_notification_write();

-- ---------------------------------------------------------------------------
-- Least-privilege table grants and Row Level Security
-- ---------------------------------------------------------------------------

revoke all on table public.gmail_credentials from anon, authenticated;
revoke all on table public.automation_account_state from anon, authenticated;
revoke all on table public.automation_processed_messages from anon, authenticated;
revoke all on table public.automation_engine_runs from anon, authenticated;
revoke all on table public.automation_rule_runs from anon, authenticated;
revoke all on table public.device_tokens from anon, authenticated;

grant all on table public.gmail_credentials to service_role;
grant all on table public.automation_account_state to service_role;
grant all on table public.automation_processed_messages to service_role;
grant all on table public.automation_engine_runs to service_role;
grant all on table public.automation_rule_runs to service_role;
grant all on table public.device_tokens to service_role;
grant select on table public.automation_rule_runs to authenticated;
grant select on table public.device_tokens to authenticated;

alter table public.gmail_credentials enable row level security;
alter table public.automation_account_state enable row level security;
alter table public.automation_processed_messages enable row level security;
alter table public.automation_engine_runs enable row level security;
alter table public.automation_rule_runs enable row level security;
alter table public.device_tokens enable row level security;

drop policy if exists "automation_rule_runs_owner_select" on public.automation_rule_runs;
create policy "automation_rule_runs_owner_select" on public.automation_rule_runs
  for select to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "device_tokens_owner_select" on public.device_tokens;
create policy "device_tokens_owner_select" on public.device_tokens
  for select to authenticated
  using ((select auth.uid()) = user_id);

-- Auto-reply history is read-only for clients; the engine owns writes.
revoke insert, update, delete on table public.auto_reply_history from authenticated;
grant select on table public.auto_reply_history to authenticated;
grant all on table public.auto_reply_history to service_role;
drop policy if exists "auto_reply_history_owner_all" on public.auto_reply_history;
drop policy if exists "auto_reply_history_owner_select" on public.auto_reply_history;
create policy "auto_reply_history_owner_select" on public.auto_reply_history
  for select to authenticated
  using ((select auth.uid()) = user_id);

-- Notifications are server-created; clients may only read and mark as read.
revoke insert, delete on table public.notifications from authenticated;
grant select, update on table public.notifications to authenticated;
grant all on table public.notifications to service_role;
drop policy if exists "notifications_owner_all" on public.notifications;
drop policy if exists "notifications_owner_select" on public.notifications;
drop policy if exists "notifications_owner_update" on public.notifications;
create policy "notifications_owner_select" on public.notifications
  for select to authenticated
  using ((select auth.uid()) = user_id);
create policy "notifications_owner_update" on public.notifications
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- Activity log: append-only from the client.
revoke update, delete on table public.email_activity_logs from authenticated;
grant select, insert on table public.email_activity_logs to authenticated;
grant all on table public.email_activity_logs to service_role;
drop policy if exists "email_activity_logs_owner_all" on public.email_activity_logs;
drop policy if exists "email_activity_logs_owner_select" on public.email_activity_logs;
drop policy if exists "email_activity_logs_owner_insert" on public.email_activity_logs;
create policy "email_activity_logs_owner_select" on public.email_activity_logs
  for select to authenticated
  using ((select auth.uid()) = user_id);
create policy "email_activity_logs_owner_insert" on public.email_activity_logs
  for insert to authenticated
  with check ((select auth.uid()) = user_id);

-- Engine also writes these user-owned tables via service_role.
grant all on table public.scheduled_emails to service_role;
grant all on table public.auto_reply_templates to service_role;
grant all on table public.email_automation_rules to service_role;
grant all on table public.connected_accounts to service_role;
grant all on table public.notification_preferences to service_role;
grant all on table public.reminders to service_role;

-- ---------------------------------------------------------------------------
-- Database-triggered engine invocation (pg_cron -> pg_net -> Edge Function)
-- ---------------------------------------------------------------------------

create or replace function public.invoke_automation_engine()
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_secret text;
  v_request_id bigint;
begin
  select ds.decrypted_secret
    into v_secret
  from vault.decrypted_secrets ds
  where ds.name = 'automation_engine_secret'
  limit 1;

  if v_secret is null or length(v_secret) < 16 then
    return null;
  end if;

  select net.http_post(
    url := 'https://etqadogrxirqdxgleczk.supabase.co/functions/v1/automation-engine',
    body := '{}'::jsonb,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', v_secret
    ),
    timeout_milliseconds := 55000
  ) into v_request_id;

  return v_request_id;
end;
$$;

revoke all on function public.invoke_automation_engine()
  from public, anon, authenticated;

select cron.unschedule(jobid)
from cron.job
where jobname = 'automail-automation-engine';

select cron.schedule(
  'automail-automation-engine',
  '* * * * *',
  'select public.invoke_automation_engine()'
);
