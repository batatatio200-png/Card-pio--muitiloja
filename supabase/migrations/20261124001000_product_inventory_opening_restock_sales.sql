alter table public.products add column if not exists track_stock boolean not null default false;

create table if not exists public.product_inventory (
 store_id uuid not null,
 product_id uuid not null,
 quantity_on_hand numeric(12,3) not null default 0 check(quantity_on_hand>=0),
 unit text not null check(unit in ('unit','kg')),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 primary key(product_id),
 foreign key(store_id,product_id) references public.products(store_id,id) on delete cascade
);

create table if not exists public.product_inventory_movements (
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null,
 product_id uuid not null,
 movement_type text not null check(movement_type in ('opening','restock','sale','sale_reversal')),
 quantity_delta numeric(12,3) not null check(quantity_delta<>0),
 quantity_after numeric(12,3) not null check(quantity_after>=0),
 order_id uuid references public.orders(id) on delete set null,
 note text,
 actor_user_id uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 foreign key(store_id,product_id) references public.products(store_id,id) on delete cascade
);
create unique index if not exists product_inventory_sale_once on public.product_inventory_movements(order_id,product_id) where movement_type='sale';
create unique index if not exists product_inventory_sale_reversal_once on public.product_inventory_movements(order_id,product_id) where movement_type='sale_reversal';
create index if not exists product_inventory_movements_store_time on public.product_inventory_movements(store_id,created_at desc);
create index if not exists product_inventory_movements_product_time on public.product_inventory_movements(product_id,created_at desc);

alter table public.product_inventory enable row level security;
alter table public.product_inventory_movements enable row level security;
revoke all on public.product_inventory,public.product_inventory_movements from public,anon,authenticated;
grant select on public.product_inventory,public.product_inventory_movements to authenticated;
grant select,insert,update,delete on public.product_inventory,public.product_inventory_movements to service_role;
create policy product_inventory_admin_read on public.product_inventory for select to authenticated using(public.is_store_admin(store_id));
create policy product_inventory_movements_admin_read on public.product_inventory_movements for select to authenticated using(public.is_store_admin(store_id));

create or replace function public.enable_product_stock(p_product_id uuid,p_opening_quantity numeric)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_product public.products%rowtype;v_existing public.product_inventory%rowtype;
begin
 select * into v_product from public.products where id=p_product_id for update;
 if not found or auth.uid() is null or not public.is_store_admin(v_product.store_id) then raise exception 'Produto não encontrado ou sem permissão.';end if;
 if p_opening_quantity is null or p_opening_quantity<0 or p_opening_quantity>1000000 then raise exception 'Informe um estoque inicial entre zero e 1.000.000.';end if;
 if v_product.sale_type='unit' and p_opening_quantity<>trunc(p_opening_quantity) then raise exception 'Estoque por unidade deve ser um número inteiro.';end if;
 select * into v_existing from public.product_inventory where product_id=p_product_id for update;
 if found then return jsonb_build_object('enabled',true,'quantity_on_hand',v_existing.quantity_on_hand,'already_enabled',true);end if;
 insert into public.product_inventory(store_id,product_id,quantity_on_hand,unit) values(v_product.store_id,v_product.id,p_opening_quantity,case when v_product.sale_type='weight' then 'kg' else 'unit' end);
 perform set_config('app.inventory_rpc','on',true);
 update public.products set track_stock=true where id=p_product_id and store_id=v_product.store_id;
 insert into public.product_inventory_movements(store_id,product_id,movement_type,quantity_delta,quantity_after,note,actor_user_id) values(v_product.store_id,v_product.id,'opening',p_opening_quantity,p_opening_quantity,'Estoque inicial',auth.uid());
 return jsonb_build_object('enabled',true,'quantity_on_hand',p_opening_quantity,'already_enabled',false);
end;$$;
revoke all on function public.enable_product_stock(uuid,numeric) from public,anon;
grant execute on function public.enable_product_stock(uuid,numeric) to authenticated,service_role;

create or replace function public.restock_product(p_product_id uuid,p_quantity numeric,p_note text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_product public.products%rowtype;v_stock public.product_inventory%rowtype;v_new numeric(12,3);
begin
 select * into v_product from public.products where id=p_product_id for update;
 if not found or auth.uid() is null or not public.is_store_admin(v_product.store_id) then raise exception 'Produto não encontrado ou sem permissão.';end if;
 if p_quantity is null or p_quantity<=0 or p_quantity>1000000 then raise exception 'A reposição precisa ser maior que zero e menor que 1.000.000.';end if;
 if v_product.sale_type='unit' and p_quantity<>trunc(p_quantity) then raise exception 'Reposição por unidade deve ser um número inteiro.';end if;
 select * into v_stock from public.product_inventory where product_id=p_product_id and store_id=v_product.store_id for update;
 if not found or not v_product.track_stock then raise exception 'Ative o controle de estoque e informe o estoque inicial primeiro.';end if;
 v_new:=v_stock.quantity_on_hand+p_quantity;
 if v_new>1000000 then raise exception 'O estoque total excederia o limite permitido.';end if;
 update public.product_inventory set quantity_on_hand=v_new,updated_at=now() where product_id=p_product_id;
 insert into public.product_inventory_movements(store_id,product_id,movement_type,quantity_delta,quantity_after,note,actor_user_id) values(v_product.store_id,v_product.id,'restock',p_quantity,v_new,nullif(left(trim(coalesce(p_note,'')),250),''),auth.uid());
 return jsonb_build_object('quantity_on_hand',v_new,'unit',case when v_product.sale_type='weight' then 'kg' else 'unit' end);
end;$$;
revoke all on function public.restock_product(uuid,numeric,text) from public,anon;
grant execute on function public.restock_product(uuid,numeric,text) to authenticated,service_role;

create or replace function public.get_product_inventory(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Somente o ADM da loja pode consultar o estoque.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('product_id',p.id,'track_stock',p.track_stock,'quantity_on_hand',i.quantity_on_hand,'unit',i.unit,'stock_created_at',i.created_at,'updated_at',i.updated_at,'last_movement_type',m.movement_type,'last_movement_quantity',m.quantity_delta,'last_movement_at',m.created_at) order by p.name) from public.products p left join public.product_inventory i on i.product_id=p.id and i.store_id=p.store_id left join lateral(select x.movement_type,x.quantity_delta,x.created_at from public.product_inventory_movements x where x.product_id=p.id and x.store_id=p.store_id order by x.created_at desc,x.id desc limit 1)m on true where p.store_id=p_store_id),'[]'::jsonb);
end;$$;
revoke all on function public.get_product_inventory(uuid) from public,anon;
grant execute on function public.get_product_inventory(uuid) to authenticated,service_role;

create or replace function public.guard_product_stock_tracking()
returns trigger language plpgsql set search_path='' as $$
begin
 if new.track_stock is distinct from old.track_stock and current_setting('app.inventory_rpc',true) is distinct from 'on' then raise exception 'Use o controle de estoque do ADM para alterar esse campo.';end if;
 return new;
end;$$;
drop trigger if exists products_guard_stock_tracking on public.products;
create trigger products_guard_stock_tracking before update of track_stock on public.products for each row execute function public.guard_product_stock_tracking();
revoke all on function public.guard_product_stock_tracking() from public,anon,authenticated;

-- Preserve the public order/payment/weight constructor and wrap it with shared stock checks.
alter function public.create_public_order(text,text,text,text,text,text,text,text,text,text,jsonb) rename to create_public_order_before_inventory_stock;
create or replace function public.create_public_order(
 p_store_slug text,p_customer_name text,p_customer_phone text,p_fulfillment text,p_address text,p_address_complement text,p_neighborhood text,p_table_number text,p_payment_method text,p_customer_notes text,p_items jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store_id uuid;v_product public.products%rowtype;v_stock public.product_inventory%rowtype;v_item record;v_result jsonb;v_order_id uuid;v_after numeric;
begin
 select id into v_store_id from public.stores where slug=lower(trim(p_store_slug)) and is_published=true order by id limit 1;
 if v_store_id is null then raise exception 'Loja não encontrada ou cardápio não publicado.';end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>20 then raise exception 'O pedido deve conter de 1 a 20 produtos.';end if;
 -- Lock tracked products in a stable order, then validate the entire requested quantity.
 for v_item in select (value->>'product_id')::uuid product_id,sum((value->>'quantity')::numeric) quantity from jsonb_array_elements(p_items) x(value) group by (value->>'product_id')::uuid order by (value->>'product_id')::uuid loop
  select * into v_product from public.products where id=v_item.product_id and store_id=v_store_id for update;
  if not found then raise exception 'Um produto não pertence a esta loja.';end if;
  if v_product.track_stock then
   select * into v_stock from public.product_inventory where product_id=v_product.id and store_id=v_store_id for update;
   if not found then raise exception 'O estoque de % não foi inicializado. Peça ao ADM para conferir o cadastro.',v_product.name;end if;
   if v_stock.quantity_on_hand<v_item.quantity then raise exception 'Estoque insuficiente para %. Disponível: % %; solicitado: % %.',v_product.name,v_stock.quantity_on_hand,case when v_stock.unit='kg' then 'kg' else 'un.' end,v_item.quantity,case when v_stock.unit='kg' then 'kg' else 'un.' end;end if;
  end if;
 end loop;
 v_result:=public.create_public_order_before_inventory_stock(p_store_slug,p_customer_name,p_customer_phone,p_fulfillment,p_address,p_address_complement,p_neighborhood,p_table_number,p_payment_method,p_customer_notes,p_items);
 v_order_id:=(v_result->>'order_id')::uuid;
 if v_order_id is null then raise exception 'Não foi possível localizar o pedido criado.';end if;
 for v_item in select (value->>'product_id')::uuid product_id,sum((value->>'quantity')::numeric) quantity from jsonb_array_elements(p_items) x(value) group by (value->>'product_id')::uuid order by (value->>'product_id')::uuid loop
  select * into v_product from public.products where id=v_item.product_id and store_id=v_store_id;
  if v_product.track_stock then
   update public.product_inventory set quantity_on_hand=quantity_on_hand-v_item.quantity,updated_at=now() where product_id=v_item.product_id and store_id=v_store_id and quantity_on_hand>=v_item.quantity returning quantity_on_hand into v_after;
   if not found then raise exception 'Estoque alterado durante a venda de %. Confira e repita o pedido.',v_product.name;end if;
   insert into public.product_inventory_movements(store_id,product_id,movement_type,quantity_delta,quantity_after,order_id,note,actor_user_id) values(v_store_id,v_item.product_id,'sale',-v_item.quantity,v_after,v_order_id,'Venda — pedido #'||(v_result->>'order_number'),auth.uid());
  end if;
 end loop;
 return v_result;
end;$$;
revoke all on function public.create_public_order(text,text,text,text,text,text,text,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.create_public_order(text,text,text,text,text,text,text,text,text,text,jsonb) to service_role;

create or replace function public.restore_stock_for_cancelled_order()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_sale record;v_after numeric;
begin
 if new.status='cancelled' and old.status<>'cancelled' then
  for v_sale in select * from public.product_inventory_movements where order_id=new.id and store_id=new.store_id and movement_type='sale' order by product_id loop
   if exists(select 1 from public.product_inventory_movements r where r.order_id=new.id and r.product_id=v_sale.product_id and r.movement_type='sale_reversal') then continue;end if;
   update public.product_inventory set quantity_on_hand=quantity_on_hand+abs(v_sale.quantity_delta),updated_at=now() where store_id=new.store_id and product_id=v_sale.product_id returning quantity_on_hand into v_after;
   if found then insert into public.product_inventory_movements(store_id,product_id,movement_type,quantity_delta,quantity_after,order_id,note) values(new.store_id,v_sale.product_id,'sale_reversal',abs(v_sale.quantity_delta),v_after,new.id,'Estorno por cancelamento do pedido #'||new.order_number);end if;
  end loop;
 end if;
 return new;
end;$$;
drop trigger if exists orders_restore_stock_when_cancelled on public.orders;
create trigger orders_restore_stock_when_cancelled after update of status on public.orders for each row execute function public.restore_stock_for_cancelled_order();
