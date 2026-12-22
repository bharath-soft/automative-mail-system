-- Automated Mail System - compose templates and follow-up reminders
-- Adds the two user-owned tables backing Phase 2 UI features (Email templates
-- and Follow-up reminders) with the same UUID/RLS conventions as the initial
-- schema migration.

-- ---------------------------------------------------------------------------
-- email_templates
-- ---------------------------------------------------------------------------

create table if not exists public.email_templates (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null constraint email_templates_name_not_blank check (length(btrim(name)) > 0),
  subject text not null default '',
  body text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.email_templates is 'Reusable per-user compose templates.';

create index if not exists email_templates_user_created_at_idx
  on public.email_templates (user_id, created_at);

drop trigger if exists email_templates_set_updated_at on public.email_templates;
create trigger email_templates_set_updated_at
  before update on public.email_templates
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- reminders
-- ---------------------------------------------------------------------------

create table if not exists public.reminders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title text not null constraint reminders_title_not_blank check (length(btrim(title)) > 0),
  due_at timestamptz,
  is_completed boolean not null default false,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint reminders_completed_at_check
    check ((is_completed = false and completed_at is null) or is_completed = true)
);

comment on table public.reminders is 'Per-user follow-up reminders. In-app reminder notifications are a later phase.';

create index if not exists reminders_user_pending_idx
  on public.reminders (user_id, is_completed, created_at desc);

drop trigger if exists reminders_set_updated_at on public.reminders;
create trigger reminders_set_updated_at
  before update on public.reminders
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Privileges and Row Level Security
-- ---------------------------------------------------------------------------

revoke all on table public.email_templates from anon;
revoke all on table public.reminders from anon;

grant select, insert, update, delete on table public.email_templates to authenticated;
grant select, insert, update, delete on table public.reminders to authenticated;

alter table public.email_templates enable row level security;
alter table public.reminders enable row level security;

drop policy if exists "email_templates_owner_all" on public.email_templates;
create policy "email_templates_owner_all" on public.email_templates
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "reminders_owner_all" on public.reminders;
create policy "reminders_owner_all" on public.reminders
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
