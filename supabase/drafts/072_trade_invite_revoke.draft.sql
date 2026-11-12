-- DRAFT / isolated lab only. Revokes an unused invite for its own store admin.
-- No email send, token return, customer provisioning, or production rollout.
create or replace function public.trade_invite_revoke(p_invite_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare v_store_id uuid; v_status text;
begin
  if auth.uid() is null or p_invite_id is null then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  select i.store_id, i.status into v_store_id, v_status
  from public.store_trade_invites i
  where i.id = p_invite_id
  for update;
  if not found or not public.is_store_admin(v_store_id) then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if v_status = 'revoked' then return true; end if;
  if v_status <> 'approved' then
    raise exception 'only an unused invitation can be revoked' using errcode = '22023';
  end if;
  update public.store_trade_invites set status = 'revoked' where id = p_invite_id;
  return true;
end;
$$;
revoke all on function public.trade_invite_revoke(uuid) from public, anon;
grant execute on function public.trade_invite_revoke(uuid) to authenticated;
