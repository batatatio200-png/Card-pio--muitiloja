-- DRAFT / lab-only. Returns invitation metadata but never token_hash.
create or replace function public.trade_invite_list(p_store_id uuid)
returns table (
  invite_id uuid,
  recipient_email text,
  customer_type text,
  display_name text,
  status text,
  expires_at timestamptz,
  created_at timestamptz
)
language plpgsql
security definer
stable
set search_path = ''
as $$
begin
  if auth.uid() is null or p_store_id is null or not public.is_store_admin(p_store_id) then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  return query
    select i.id, i.recipient_email, i.customer_type, i.display_name,
           case when i.status='approved' and i.expires_at<=now() then 'expired' else i.status end,
           i.expires_at, i.created_at
    from public.store_trade_invites i
    where i.store_id=p_store_id
    order by i.created_at desc
    limit 100;
end;
$$;
revoke all on function public.trade_invite_list(uuid) from public, anon;
grant execute on function public.trade_invite_list(uuid) to authenticated;
