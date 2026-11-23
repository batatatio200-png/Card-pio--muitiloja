alter table public.products add column if not exists prep_station text not null default 'general';
alter table public.order_items add column if not exists prep_station text not null default 'general';
do $$begin if not exists(select 1 from pg_constraint where conrelid='public.products'::regclass and conname='products_prep_station_check') then alter table public.products add constraint products_prep_station_check check(prep_station in ('kitchen','bar','general'));end if;end$$;
do $$begin if not exists(select 1 from pg_constraint where conrelid='public.order_items'::regclass and conname='order_items_prep_station_check') then alter table public.order_items add constraint order_items_prep_station_check check(prep_station in ('kitchen','bar','general'));end if;end$$;
create or replace function public.set_order_item_prep_station()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.product_id is not null then
  select coalesce(p.prep_station,'general') into new.prep_station from public.products p where p.id=new.product_id and p.store_id=new.store_id;
  if not found then new.prep_station:='general';end if;
 else new.prep_station:='general';end if;
 return new;
end;$$;
drop trigger if exists order_items_set_prep_station on public.order_items;
create trigger order_items_set_prep_station before insert on public.order_items for each row execute function public.set_order_item_prep_station();

revoke all on function public.set_order_item_prep_station() from public,anon,authenticated;
