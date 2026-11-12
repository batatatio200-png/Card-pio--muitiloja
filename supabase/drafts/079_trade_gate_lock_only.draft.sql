-- DRAFT / isolated-lab only. Requires 076 and the trade objects 061-075.
-- Serialize new order/invite admissions with platform gate shutdown. A write
-- that already passed the gate keeps a shared row lock until its transaction
-- ends; the platform setter's UPDATE waits, then later admissions observe off.
-- Under stricter isolation levels callers may receive a serialization failure
-- and must retry; do not silently retry an operation here.
-- Payment/cancel and invitation list/revoke are intentionally not gated.

create or replace function public.trade_platform_assert_feature(p_feature text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_enabled boolean;
begin
  select case p_feature
    when 'invitations' then c.invitations_enabled
    when 'ordering' then c.ordering_enabled
    else false
  end
  into v_enabled
  from public.trade_platform_controls c
  where c.singleton
  for share;

  if not found or v_enabled is distinct from true then
    raise exception 'trade feature is disabled' using errcode = '55000';
  end if;
end;
$$;
revoke all on function public.trade_platform_assert_feature(text)
  from public, anon, authenticated;

create or replace function public.trade_guard_platform_feature()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_feature text;
begin
  if tg_table_name = 'store_trade_orders' and tg_op = 'INSERT' then
    v_feature := 'ordering';
  elsif tg_table_name = 'store_trade_invites' and tg_op = 'INSERT' then
    v_feature := 'invitations';
  elsif tg_table_name = 'store_trade_invites' and tg_op = 'UPDATE'
        and old.status = 'approved' and new.status = 'claimed' then
    v_feature := 'invitations';
  else
    return new;
  end if;

  perform public.trade_platform_assert_feature(v_feature);
  return new;
end;
$$;
revoke all on function public.trade_guard_platform_feature()
  from public, anon, authenticated;

drop trigger if exists trade_orders_platform_gate on public.store_trade_orders;
create trigger trade_orders_platform_gate
before insert on public.store_trade_orders
for each row execute function public.trade_guard_platform_feature();

drop trigger if exists trade_invites_platform_gate on public.store_trade_invites;
create trigger trade_invites_platform_gate
before insert or update of status on public.store_trade_invites
for each row execute function public.trade_guard_platform_feature();
