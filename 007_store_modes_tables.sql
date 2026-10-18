-- Migration 007: opções de atendimento e controle de até 20 mesas por loja.
-- Pedidos de mesa ocupam a mesa. Ela só é liberada manualmente após todos os pedidos
-- terem pagamento confirmado. O Pix automático depende da integração Mercado Pago.

alter table public.stores
  add column if not exists delivery_enabled boolean not null default true,
  add column if not exists pickup_enabled boolean not null default true,
  add column if not exists table_service_enabled boolean not null default false;

alter table public.stores
  add constraint stores_at_least_one_service_mode
  check (delivery_enabled or pickup_enabled or table_service_enabled);

grant select (delivery_enabled,pickup_enabled,table_service_enabled)
  on public.stores to anon;

create table if not exists public.store_tables (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  table_number integer not null check (table_number between 1 and 20),
  status text not null default 'available' check (status in ('available','occupied')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (store_id,table_number),
  unique (store_id,id)
);
alter table public.store_tables enable row level security;
revoke all on public.store_tables from anon,authenticated;
grant select on public.store_tables to authenticated;
create policy store_tables_member_read on public.store_tables
for select to authenticated using (public.is_store_member(store_id));

alter table public.orders add column if not exists table_id uuid;
alter table public.orders add constraint orders_store_table_fk
  foreign key (store_id,table_id)
  references public.store_tables(store_id,id) on delete restrict;
create index if not exists idx_orders_table on public.orders(store_id,table_id,status);

create or replace function public.get_public_store_tables(p_store_slug text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $public_tables$
  select coalesce(jsonb_agg(t.table_number order by t.table_number),'[]'::jsonb)
  from public.store_tables t
  join public.stores s on s.id = t.store_id
  where s.slug = lower(trim(p_store_slug))
    and s.is_published = true
    and s.table_service_enabled = true
    and t.is_active = true;
$public_tables$;

create or replace function public.configure_store_modes(
  p_store_id uuid,
  p_delivery_enabled boolean,
  p_pickup_enabled boolean,
  p_table_service_enabled boolean
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $configure_modes$
declare
  v_approval text;
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) then
    raise exception 'Sem permissão para configurar o atendimento desta loja.';
  end if;
  if p_delivery_enabled is null or p_pickup_enabled is null or p_table_service_enabled is null then
    raise exception 'Selecione as opções de atendimento.';
  end if;
  if not (p_delivery_enabled or p_pickup_enabled or p_table_service_enabled) then
    raise exception 'Ative pelo menos uma opção de atendimento.';
  end if;
  select approval_status into v_approval from public.stores where id = p_store_id;
  if v_approval is distinct from 'approved' then
    raise exception 'A loja precisa estar liberada antes de alterar o atendimento.';
  end if;
  if not p_table_service_enabled and exists (
    select 1 from public.store_tables t
    where t.store_id = p_store_id
      and (t.status = 'occupied' or exists (
        select 1 from public.orders o
        where o.store_id = t.store_id and o.table_id = t.id
          and o.status <> 'cancelled' and o.payment_status <> 'paid'
      ))
  ) then
    raise exception 'Feche as mesas ocupadas antes de desativar o atendimento por mesa.';
  end if;
  update public.stores
  set delivery_enabled = p_delivery_enabled,
      pickup_enabled = p_pickup_enabled,
      table_service_enabled = p_table_service_enabled
  where id = p_store_id;
  return true;
end;
$configure_modes$;

create or replace function public.configure_store_tables(
  p_store_id uuid,
  p_table_count integer
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $configure_tables$
declare
  v_approval text;
  v_enabled boolean;
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) then
    raise exception 'Sem permissão para configurar as mesas desta loja.';
  end if;
  if p_table_count is null or p_table_count < 1 or p_table_count > 20 then
    raise exception 'Cadastre de 1 a 20 mesas.';
  end if;
  select approval_status,table_service_enabled into v_approval,v_enabled
  from public.stores where id = p_store_id;
  if v_approval is distinct from 'approved' then
    raise exception 'A loja precisa estar liberada antes de configurar mesas.';
  end if;
  if not v_enabled then
    raise exception 'Ative o atendimento por mesa primeiro.';
  end if;
  if exists (
    select 1 from public.store_tables t
    where t.store_id = p_store_id and t.table_number > p_table_count
      and (t.status = 'occupied' or exists (
        select 1 from public.orders o
        where o.store_id = t.store_id and o.table_id = t.id
          and o.status <> 'cancelled' and o.payment_status <> 'paid'
      ))
  ) then
    raise exception 'Há mesa ocupada ou conta pendente acima desse número. Quite e libere antes de reduzir.';
  end if;
  update public.store_tables
  set is_active = (table_number <= p_table_count)
  where store_id = p_store_id;
  insert into public.store_tables (store_id,table_number,status,is_active)
  select p_store_id,table_number,'available',true
  from generate_series(1,p_table_count) as nums(table_number)
  on conflict (store_id,table_number) do update set is_active = true;
  return true;
end;
$configure_tables$;

create or replace function public.close_store_table(p_table_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $close_table$
declare
  v_store_id uuid;
  v_status text;
begin
  if auth.uid() is null then
    raise exception 'Entre no painel da loja.';
  end if;
  select store_id,status into v_store_id,v_status
  from public.store_tables where id = p_table_id;
  if v_store_id is null then
    raise exception 'Mesa não encontrada.';
  end if;
  if not exists (
    select 1 from public.store_members m
    where m.store_id = v_store_id and m.user_id = auth.uid()
      and m.role in ('owner','admin','cashier')
  ) then
    raise exception 'Sem permissão para liberar esta mesa.';
  end if;
  if exists (
    select 1 from public.orders o
    where o.store_id = v_store_id and o.table_id = p_table_id
      and o.status <> 'cancelled' and o.payment_status <> 'paid'
  ) then
    raise exception 'Ainda há pedido sem pagamento confirmado nesta mesa.';
  end if;
  update public.store_tables set status = 'available'
  where id = p_table_id;
  return true;
end;
$close_table$;

revoke all on function public.get_public_store_tables(text) from public;
revoke all on function public.configure_store_modes(uuid,boolean,boolean,boolean) from public;
revoke all on function public.configure_store_tables(uuid,integer) from public;
revoke all on function public.close_store_table(uuid) from public;
grant execute on function public.get_public_store_tables(text) to anon,authenticated;
grant execute on function public.configure_store_modes(uuid,boolean,boolean,boolean) to authenticated;
grant execute on function public.configure_store_tables(uuid,integer) to authenticated;
grant execute on function public.close_store_table(uuid) to authenticated;

create or replace function public.validate_order_service_mode_and_reserve_table()
returns trigger
language plpgsql
security definer
set search_path = ''
as $reserve_order_table$
declare
  v_store public.stores%rowtype;
  v_table_number integer;
  v_table_id uuid;
begin
  select * into v_store
  from public.stores
  where id = new.store_id and is_published = true;
  if not found then
    raise exception 'Loja não encontrada ou cardápio não publicado.';
  end if;

  if new.fulfillment = 'delivery' then
    if not v_store.delivery_enabled then
      raise exception 'Esta loja não recebe pedidos por delivery.';
    end if;
    new.table_id := null;
  elsif new.fulfillment = 'pickup' then
    if not v_store.pickup_enabled then
      raise exception 'Esta loja não oferece retirada.';
    end if;
    new.table_id := null;
  elsif new.fulfillment = 'table' then
    if not v_store.table_service_enabled then
      raise exception 'Esta loja não aceita pedidos por mesa.';
    end if;
    if new.table_number is null or trim(new.table_number) !~ '^[0-9]{1,2}$' then
      raise exception 'Número de mesa inválido.';
    end if;
    v_table_number := trim(new.table_number)::integer;
    if v_table_number < 1 or v_table_number > 20 then
      raise exception 'Mesa fora do limite cadastrado.';
    end if;
    select id into v_table_id
    from public.store_tables
    where store_id = new.store_id
      and table_number = v_table_number
      and is_active = true;
    if not found then
      raise exception 'Essa mesa não está cadastrada ou ativa.';
    end if;
    new.table_id := v_table_id;
    update public.store_tables set status = 'occupied' where id = v_table_id;
  else
    raise exception 'Modo de atendimento inválido.';
  end if;
  return new;
end;
$reserve_order_table$;

create trigger orders_validate_service_mode
before insert on public.orders
for each row execute function public.validate_order_service_mode_and_reserve_table();
revoke all on function public.validate_order_service_mode_and_reserve_table() from public,anon,authenticated;
