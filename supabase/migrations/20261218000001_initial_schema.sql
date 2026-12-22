-- Automated Mail System - initial schema
-- All application tables live in `public`, use UUID primary keys, and are
-- protected by Row Level Security scoped to the authenticated user.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- Shared helpers
-- ---------------------------------------------------------------------------

create or replace function public.set_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  email text not null,
  full_name text,
  avatar_url text,
  provider text not null default 'google',
  theme_mode text not null default 'system'
    constraint profiles_theme_mode_check check (theme_mode in ('system', 'light', 'dark')),
  onboarding_completed boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.profiles is 'Public profile and app preferences for each authenticated user.';

drop trigger if exists profiles_set_updated_at on public.profiles;
create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- connected_accounts
-- ---------------------------------------------------------------------------

create table if not exists public.connected_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  provider text not null default 'gmail'
    constraint connected_accounts_provider_check check (provider in ('gmail')),
  provider_account_id text not null,
  email text not null,
  scopes text[] not null default '{}',
  status text not null default 'connected'
    constraint connected_accounts_status_check check (status in ('connected', 'disconnected', 'error')),
  connected_at timestamptz not null default now(),
  last_synced_at timestamptz,
  disconnected_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint connected_accounts_user_provider_account_key
    unique (user_id, provider, provider_account_id)
);

comment on table public.connected_accounts is
  'Metadata for connected mailbox providers. OAuth tokens are intentionally never stored in rows readable by the client.';

create index if not exists connected_accounts_user_id_idx
  on public.connected_accounts (user_id);
create index if not exists connected_accounts_user_status_idx
  on public.connected_accounts (user_id, status);

drop trigger if exists connected_accounts_set_updated_at on public.connected_accounts;
create trigger connected_accounts_set_updated_at
  before update on public.connected_accounts
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- scheduled_emails
-- ---------------------------------------------------------------------------

create table if not exists public.scheduled_emails (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  recipient_email text not null,
  cc text,
  bcc text,
  subject text not null,
  body text not null,
  attachments jsonb not null default '[]'::jsonb
    constraint scheduled_emails_attachments_is_array check (jsonb_typeof(attachments) = 'array'),
  scheduled_at timestamptz not null,
  timezone text not null default 'UTC',
  status text not null default 'scheduled'
    constraint scheduled_emails_status_check
      check (status in ('scheduled', 'sending', 'sent', 'cancelled', 'failed')),
  gmail_message_id text,
  error_message text,
  sent_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.scheduled_emails is 'User scheduled email deliveries and delivery status.';

create index if not exists scheduled_emails_user_scheduled_at_idx
  on public.scheduled_emails (user_id, scheduled_at);
create index if not exists scheduled_emails_user_status_idx
  on public.scheduled_emails (user_id, status);

drop trigger if exists scheduled_emails_set_updated_at on public.scheduled_emails;
create trigger scheduled_emails_set_updated_at
  before update on public.scheduled_emails
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- email_automation_rules
-- ---------------------------------------------------------------------------

create table if not exists public.email_automation_rules (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null,
  is_enabled boolean not null default true,
  conditions jsonb not null default '{}'::jsonb
    constraint email_automation_rules_conditions_is_object check (jsonb_typeof(conditions) = 'object'),
  actions jsonb not null default '{}'::jsonb
    constraint email_automation_rules_actions_is_object check (jsonb_typeof(actions) = 'object'),
  match_count integer not null default 0 constraint email_automation_rules_match_count_check check (match_count >= 0),
  last_matched_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.email_automation_rules is 'Per-user rules that categorise, label and triage incoming mail.';

create index if not exists email_automation_rules_user_enabled_idx
  on public.email_automation_rules (user_id, is_enabled);

drop trigger if exists email_automation_rules_set_updated_at on public.email_automation_rules;
create trigger email_automation_rules_set_updated_at
  before update on public.email_automation_rules
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- auto_reply_templates
-- ---------------------------------------------------------------------------

create table if not exists public.auto_reply_templates (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null,
  subject text not null,
  body text not null,
  is_active boolean not null default false,
  start_at timestamptz,
  end_at timestamptz,
  conditions jsonb not null default '{}'::jsonb
    constraint auto_reply_templates_conditions_is_object check (jsonb_typeof(conditions) = 'object'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint auto_reply_templates_date_range_check
    check (start_at is null or end_at is null or end_at > start_at)
);

comment on table public.auto_reply_templates is 'Auto-reply templates, schedules and reply conditions.';

create index if not exists auto_reply_templates_user_active_idx
  on public.auto_reply_templates (user_id, is_active);

drop trigger if exists auto_reply_templates_set_updated_at on public.auto_reply_templates;
create trigger auto_reply_templates_set_updated_at
  before update on public.auto_reply_templates
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- auto_reply_history
-- ---------------------------------------------------------------------------

create table if not exists public.auto_reply_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  template_id uuid references public.auto_reply_templates (id) on delete set null,
  thread_id text,
  gmail_message_id text,
  sender_email text not null,
  subject text,
  replied_at timestamptz not null default now(),
  status text not null default 'sent'
    constraint auto_reply_history_status_check check (status in ('sent', 'skipped', 'failed')),
  error_message text,
  created_at timestamptz not null default now()
);

comment on table public.auto_reply_history is
  'Audit log of auto-replies. The partial unique index prevents replying more than once to the same Gmail thread.';

create index if not exists auto_reply_history_user_replied_at_idx
  on public.auto_reply_history (user_id, replied_at desc);
create unique index if not exists auto_reply_history_user_thread_sent_key
  on public.auto_reply_history (user_id, thread_id)
  where thread_id is not null and status = 'sent';

-- ---------------------------------------------------------------------------
-- notification_preferences
-- ---------------------------------------------------------------------------

create table if not exists public.notification_preferences (
  user_id uuid primary key references auth.users (id) on delete cascade,
  new_email boolean not null default true,
  scheduled_email boolean not null default true,
  automation_activity boolean not null default true,
  push_enabled boolean not null default false,
  quiet_hours_start time,
  quiet_hours_end time,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint notification_preferences_quiet_hours_pair_check
    check ((quiet_hours_start is null) = (quiet_hours_end is null))
);

comment on table public.notification_preferences is 'Per-user notification channel preferences.';

drop trigger if exists notification_preferences_set_updated_at on public.notification_preferences;
create trigger notification_preferences_set_updated_at
  before update on public.notification_preferences
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- notifications
-- ---------------------------------------------------------------------------

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title text not null,
  body text not null,
  type text not null default 'system'
    constraint notifications_type_check
      check (type in ('new_email', 'scheduled_email', 'automation_activity', 'system')),
  is_read boolean not null default false,
  action_route text,
  metadata jsonb not null default '{}'::jsonb
    constraint notifications_metadata_is_object check (jsonb_typeof(metadata) = 'object'),
  created_at timestamptz not null default now()
);

comment on table public.notifications is 'In-app notification records for each user.';

create index if not exists notifications_user_created_at_idx
  on public.notifications (user_id, created_at desc);
create index if not exists notifications_user_unread_idx
  on public.notifications (user_id, is_read) where is_read = false;

-- ---------------------------------------------------------------------------
-- email_activity_logs
-- ---------------------------------------------------------------------------

create table if not exists public.email_activity_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  action text not null,
  entity_type text,
  entity_id text,
  description text not null,
  metadata jsonb not null default '{}'::jsonb
    constraint email_activity_logs_metadata_is_object check (jsonb_typeof(metadata) = 'object'),
  created_at timestamptz not null default now()
);

comment on table public.email_activity_logs is 'Recent account activity shown on the dashboard.';

create index if not exists email_activity_logs_user_created_at_idx
  on public.email_activity_logs (user_id, created_at desc);

-- ---------------------------------------------------------------------------
-- New user bootstrap
-- ---------------------------------------------------------------------------

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, email, full_name, avatar_url, provider)
  values (
    new.id,
    coalesce(new.email, ''),
    coalesce(
      nullif(new.raw_user_meta_data ->> 'full_name', ''),
      nullif(new.raw_user_meta_data ->> 'name', '')
    ),
    coalesce(
      nullif(new.raw_user_meta_data ->> 'avatar_url', ''),
      nullif(new.raw_user_meta_data ->> 'picture', '')
    ),
    coalesce(nullif(new.raw_app_meta_data ->> 'provider', ''), 'google')
  )
  on conflict (id) do nothing;

  insert into public.notification_preferences (user_id)
  values (new.id)
  on conflict (user_id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- Privileges and Row Level Security
-- ---------------------------------------------------------------------------

revoke all on table public.profiles from anon;
revoke all on table public.connected_accounts from anon;
revoke all on table public.scheduled_emails from anon;
revoke all on table public.email_automation_rules from anon;
revoke all on table public.auto_reply_templates from anon;
revoke all on table public.auto_reply_history from anon;
revoke all on table public.notification_preferences from anon;
revoke all on table public.notifications from anon;
revoke all on table public.email_activity_logs from anon;

grant select, insert, update, delete on table public.profiles to authenticated;
grant select, insert, update, delete on table public.connected_accounts to authenticated;
grant select, insert, update, delete on table public.scheduled_emails to authenticated;
grant select, insert, update, delete on table public.email_automation_rules to authenticated;
grant select, insert, update, delete on table public.auto_reply_templates to authenticated;
grant select, insert, update, delete on table public.auto_reply_history to authenticated;
grant select, insert, update, delete on table public.notification_preferences to authenticated;
grant select, insert, update, delete on table public.notifications to authenticated;
grant select, insert, update, delete on table public.email_activity_logs to authenticated;

alter table public.profiles enable row level security;
alter table public.connected_accounts enable row level security;
alter table public.scheduled_emails enable row level security;
alter table public.email_automation_rules enable row level security;
alter table public.auto_reply_templates enable row level security;
alter table public.auto_reply_history enable row level security;
alter table public.notification_preferences enable row level security;
alter table public.notifications enable row level security;
alter table public.email_activity_logs enable row level security;

drop policy if exists "profiles_owner_all" on public.profiles;
create policy "profiles_owner_all" on public.profiles
  for all to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

drop policy if exists "connected_accounts_owner_all" on public.connected_accounts;
create policy "connected_accounts_owner_all" on public.connected_accounts
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "scheduled_emails_owner_all" on public.scheduled_emails;
create policy "scheduled_emails_owner_all" on public.scheduled_emails
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "email_automation_rules_owner_all" on public.email_automation_rules;
create policy "email_automation_rules_owner_all" on public.email_automation_rules
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "auto_reply_templates_owner_all" on public.auto_reply_templates;
create policy "auto_reply_templates_owner_all" on public.auto_reply_templates
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "auto_reply_history_owner_all" on public.auto_reply_history;
create policy "auto_reply_history_owner_all" on public.auto_reply_history
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "notification_preferences_owner_all" on public.notification_preferences;
create policy "notification_preferences_owner_all" on public.notification_preferences
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "notifications_owner_all" on public.notifications;
create policy "notifications_owner_all" on public.notifications
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "email_activity_logs_owner_all" on public.email_activity_logs;
create policy "email_activity_logs_owner_all" on public.email_activity_logs
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
