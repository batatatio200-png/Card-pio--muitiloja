-- DRAFT / isolated-lab only. Requires the 061-075 trade objects and platform_admins.
-- Both features start closed. UI/config flags are not authorization; DB triggers
-- prevent direct RPCs, including future callers, from inserting new orders/invites.
-- Payment and cancellation stay available to authorized admins for reconciliation.

create table if not exists public.trade_platform_controls (
  singleton boolean primary key default true check (singleton),
  invitations_enabled boolean not null default false,
  ordering_enabled boolean not null default false,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);

insert into public.trade_platform_controls(singleton, invitations_enabled, ordering_enabled)
values (true, false, false)
on conflict (singleton) do nothing;

alter table public.trade_platform_controls enable row level security;
revoke all on table public.trade_platform_controls from public, anon, authenticated;

create or replace function public.trade_platform_feature_enabled(p_feature text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select case p_feature
      when 'invitations' then c.invitations_enabled
      when 'ordering' then c.ordering_enabled
      else false
    end
    from public.trade_platform_controls c
    where c.singleton
  ), false)
$$;
revoke all on function public.trade_platform_feature_enabled(text) from public, anon, authenticated;

create or replace function public.trade_platform_set_feature(p_feature text, p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'platform administrator required' using errcode = '42501';
  end if;
  if p_feature not in ('invitations', 'ordering') or p_enabled is null then
    raise exception 'invalid platform feature' using errcode = '22023';
  end if;
  if p_feature = 'invitations' then
    update public.trade_platform_controls
      set invitations_enabled = p_enabled, updated_at = now(), updated_by = auth.uid()
      where singleton;
  else
    update public.trade_platform_controls
      set ordering_enabled = p_enabled, updated_at = now(), updated_by = auth.uid()
      where singleton;
  end if;
  if not found then raise exception 'feature control row missing' using errcode = '55000'; end if;
end;
$$;
revoke all on function public.trade_platform_set_feature(text, boolean) from public, anon;
grant execute on function public.trade_platform_set_feature(text, boolean) to authenticated;

create or replace function public.trade_guard_platform_feature()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare v_feature text;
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
  if not public.trade_platform_feature_enabled(v_feature) then
    raise exception 'trade feature is disabled' using errcode = '55000';
  end if;
  return new;
end;
$$;
revoke all on function public.trade_guard_platform_feature() from public, anon, authenticated;

drop trigger if exists trade_orders_platform_gate on public.store_trade_orders;
create trigger trade_orders_platform_gate
before insert on public.store_trade_orders
for each row execute function public.trade_guard_platform_feature();

drop trigger if exists trade_invites_platform_gate on public.store_trade_invites;
create trigger trade_invites_platform_gate
before insert or update of status on public.store_trade_invites
for each row execute function public.trade_guard_platform_feature();

