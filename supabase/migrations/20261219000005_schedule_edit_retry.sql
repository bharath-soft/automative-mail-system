-- Automated Mail System - Phase 5 schedule editing / retry RPCs
--
-- Clients may edit a still-pending scheduled email (the original guard already
-- restricted status transitions to scheduled -> scheduled/cancelled). This
-- migration tightens the guard so client edits clear any retry hold, and adds
-- a scoped RPC that safely restores a failed/cancelled email to the queue.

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
    raise exception 'Clients may only edit or cancel a scheduled email'
      using errcode = '42501';
  end if;

  new.attempts := old.attempts;
  new.last_attempt_at := old.last_attempt_at;
  -- Editing a pending email (or cancelling it) clears any backoff hold so the
  -- engine picks up the new schedule immediately.
  new.next_attempt_at := null;
  new.claim_token := null;
  new.locked_at := null;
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

create or replace function public.retry_scheduled_email(p_id uuid)
returns public.scheduled_emails
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_row public.scheduled_emails;
begin
  if v_user_id is null then
    raise exception 'not authenticated' using errcode = '28000';
  end if;

  update public.scheduled_emails se
     set status = 'scheduled',
         attempts = 0,
         last_attempt_at = null,
         next_attempt_at = null,
         claim_token = null,
         locked_at = null,
         gmail_message_id = null,
         sent_at = null,
         error_message = null,
         scheduled_at = greatest(se.scheduled_at, now())
   where se.id = p_id
     and se.user_id = v_user_id
     and se.status in ('failed', 'cancelled')
  returning se.* into v_row;

  if v_row.id is null then
    raise exception 'Only failed or cancelled scheduled emails can be retried'
      using errcode = 'P0002';
  end if;

  return v_row;
end;
$$;

revoke all on function public.retry_scheduled_email(uuid)
  from public, anon;
grant execute on function public.retry_scheduled_email(uuid)
  to authenticated, service_role;
