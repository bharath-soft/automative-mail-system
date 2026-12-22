-- Automated Mail System - Phase 5-7 engine helper functions
-- Adds the secret verification RPC used by the automation engine Edge Function
-- and keeps all credential/engine helpers service-role only.

create or replace function public.verify_automation_engine_secret(p_secret text)
returns boolean
language sql
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from vault.decrypted_secrets ds
    where ds.name = 'automation_engine_secret'
      and length(coalesce(p_secret, '')) >= 16
      and ds.decrypted_secret = p_secret
  );
$$;

revoke all on function public.verify_automation_engine_secret(text)
  from public, anon, authenticated;
grant execute on function public.verify_automation_engine_secret(text)
  to service_role;

-- Engine helper to attach a history cursor when a Gmail credential is stored.
create or replace function public.seed_automation_account_state(
  p_user_id uuid,
  p_account_id uuid,
  p_history_id text
)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.automation_account_state (
    user_id, account_id, last_history_id, last_polled_at, last_error
  )
  values (p_user_id, p_account_id, nullif(btrim(coalesce(p_history_id, '')), ''), now(), null)
  on conflict (user_id) do update
    set account_id = excluded.account_id,
        last_history_id = excluded.last_history_id,
        last_polled_at = now(),
        last_error = null,
        updated_at = now();
$$;

revoke all on function public.seed_automation_account_state(uuid, uuid, text)
  from public, anon, authenticated;
grant execute on function public.seed_automation_account_state(uuid, uuid, text)
  to service_role;
