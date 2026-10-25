-- Migration 011: pedidos cancelados não mantêm mesa ocupada.
-- Execute uma única vez, depois da 007. Não altera pedidos nem pagamentos existentes.
-- Cancelar o último pedido não cancelado da ocupação atual libera a mesa;
-- pedidos não cancelados continuam exigindo pagamento e fechamento manual pela loja.

alter table public.store_tables
  add column if not exists occupied_since timestamptz;

-- Marca o início de cada ocupação; mesas já ocupadas antes desta migração
-- ficam sem marca e continuam sendo liberadas manualmente em "Liberar mesa".
create or replace function public.track_store_table_occupation()
returns trigger
language plpgsql
set search_path = ''
as 'begin
  if new.status = ''occupied'' and old.status <> ''occupied'' then
    new.occupied_since := coalesce(new.occupied_since, now());
  elsif new.status = ''available'' then
    new.occupied_since := null;
  end if;
  return new;
end;';

drop trigger if exists store_tables_track_occupation on public.store_tables;

create trigger store_tables_track_occupation
before update of status on public.store_tables
for each row
execute function public.track_store_table_occupation();

revoke all on function public.track_store_table_occupation()
from public, anon, authenticated;

-- Reabrir um pedido de mesa cancelado só é permitido se a mesa ainda estiver
-- na mesma ocupação ou estiver livre (nesse caso ela volta a ser ocupada).
create or replace function public.guard_table_order_reopen()
returns trigger
language plpgsql
security definer
set search_path = ''
as 'begin
  if old.status = ''cancelled''
     and new.status <> ''cancelled''
     and new.table_id is not null then
    update public.store_tables t
    set status = ''occupied'',
        occupied_since = old.created_at
    where t.id = new.table_id
      and t.status = ''available'';

    if not found and not exists (
      select 1
      from public.store_tables t
      where t.id = new.table_id
        and t.status = ''occupied''
        and (t.occupied_since is null or t.occupied_since <= old.created_at)
    ) then
      raise exception ''A mesa já foi ocupada por outro pedido. Não é possível reabrir este pedido cancelado.'';
    end if;
  end if;
  return new;
end;';

drop trigger if exists orders_guard_table_reopen on public.orders;

create trigger orders_guard_table_reopen
before update of status on public.orders
for each row
execute function public.guard_table_order_reopen();

revoke all on function public.guard_table_order_reopen()
from public, anon, authenticated;

-- Ao cancelar, libera a mesa se não restar pedido não cancelado nesta ocupação.
-- Pedidos não cancelados (pagos ou não) mantêm a mesa ocupada até o fechamento.
create or replace function public.release_table_on_order_cancel()
returns trigger
language plpgsql
security definer
set search_path = ''
as 'begin
  if new.status = ''cancelled''
     and old.status <> ''cancelled''
     and new.table_id is not null then
    update public.store_tables t
    set status = ''available''
    where t.id = new.table_id
      and t.status = ''occupied''
      and t.occupied_since is not null
      and new.created_at >= t.occupied_since
      and not exists (
        select 1
        from public.orders o
        where o.table_id = t.id
          and o.id <> new.id
          and o.status <> ''cancelled''
          and o.created_at >= t.occupied_since
      );
  end if;
  return null;
end;';

drop trigger if exists orders_release_table_on_cancel on public.orders;

create trigger orders_release_table_on_cancel
after update of status on public.orders
for each row
execute function public.release_table_on_order_cancel();

revoke all on function public.release_table_on_order_cancel()
from public, anon, authenticated;
