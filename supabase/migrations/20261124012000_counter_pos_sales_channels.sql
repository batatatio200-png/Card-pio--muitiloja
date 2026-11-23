alter table public.orders add column if not exists sales_channel text not null default 'online';
alter table public.orders drop constraint if exists orders_sales_channel_check;
alter table public.orders add constraint orders_sales_channel_check check(sales_channel in ('online','table','waiter','counter'));
update public.orders set sales_channel=case when fulfillment='table' and (created_by_display_name is not null or created_by_user_id is not null) then 'waiter' when fulfillment='table' then 'table' else 'online' end where sales_channel='online';
create index if not exists orders_store_channel_time_idx on public.orders(store_id,sales_channel,created_at desc);

create or replace function public.validate_order_service_mode_and_reserve_table()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_table_number integer;v_table_status text;v_occupied_since timestamptz;
begin
 if not exists(select 1 from public.stores where id=new.store_id and is_published=true) then raise exception 'Loja não encontrada ou cardápio não publicado.';end if;
 if current_setting('app.counter_sale',true)='on' then new.fulfillment:='pickup';new.table_id:=null;new.table_number:=null;return new;end if;
 if new.fulfillment='delivery' then
  if not exists(select 1 from public.stores where id=new.store_id and delivery_enabled=true) then raise exception 'Esta loja não recebe pedidos por delivery.';end if;
  new.table_id:=null;
 elsif new.fulfillment='pickup' then
  if not exists(select 1 from public.stores where id=new.store_id and pickup_enabled=true) then raise exception 'Esta loja não oferece retirada.';end if;
  new.table_id:=null;
 elsif new.fulfillment='table' then
  if new.table_number is null or coalesce(length(trim(new.table_number)),0)=0 or trim(new.table_number) ~ '[^0-9]' then raise exception 'Número de mesa inválido.';end if;
  v_table_number:=trim(new.table_number)::integer;
  if v_table_number<1 or v_table_number>20 then raise exception 'Mesa fora do limite cadastrado.';end if;
  if not exists(select 1 from public.stores where id=new.store_id and table_service_enabled=true) then raise exception 'Esta loja não aceita pedidos por mesa.';end if;
  select t.id,t.status,t.occupied_since into new.table_id,v_table_status,v_occupied_since from public.store_tables t where t.store_id=new.store_id and t.table_number=v_table_number and t.is_active for update;
  if new.table_id is null then raise exception 'Essa mesa não está cadastrada ou ativa.';end if;
  if v_table_status='available' then update public.store_tables set status='occupied' where id=new.table_id and status='available';if not found then raise exception 'Essa mesa acabou de ficar indisponível.';end if;
  elsif v_table_status='occupied' and v_occupied_since is not null then null;
  else raise exception 'Essa mesa não está em uma sessão aberta.';end if;
 else raise exception 'Modo de atendimento inválido.';
 end if;
 return new;
end;$$;

create or replace function public.create_counter_sale(p_store_id uuid,p_items jsonb,p_payment_method text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_item record;v_product public.products%rowtype;v_stock public.product_inventory%rowtype;v_order_id uuid;v_order_number bigint;v_total numeric(10,2):=0;v_line numeric(10,2);v_after numeric(12,3);v_actor_name text;
begin
 if auth.uid() is null or not exists(select 1 from public.store_members m where m.store_id=p_store_id and m.user_id=auth.uid() and m.role in ('owner','admin','cashier')) then raise exception 'Apenas ADM, dono ou caixa autorizado pode finalizar venda de balcão.';end if;
 if not exists(select 1 from public.stores s where s.id=p_store_id and s.is_published and s.approval_status='approved') then raise exception 'A loja precisa estar aprovada e publicada para vender.';end if;
 if p_payment_method not in ('pix','cash','card_machine') or p_payment_method is null then raise exception 'Escolha Pix, dinheiro ou cartão na maquininha.';end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>20 then raise exception 'Adicione de 1 a 20 produtos.';end if;
 for v_item in select (value->>'product_id')::uuid product_id,sum((value->>'quantity')::numeric) quantity from jsonb_array_elements(p_items) x(value) group by (value->>'product_id')::uuid order by (value->>'product_id')::uuid loop
  if v_item.quantity is null or v_item.quantity<0.1 or v_item.quantity>200 then raise exception 'Quantidade inválida.';end if;
  select * into v_product from public.products where id=v_item.product_id and store_id=p_store_id and is_available for update;
  if not found then raise exception 'Produto não disponível ou não pertence à loja.';end if;
  if v_product.sale_type='weight' then if v_item.quantity*10<>trunc(v_item.quantity*10) then raise exception 'Venda por kg deve ser em passos de 100 g.';end if;
  elsif v_item.quantity<>trunc(v_item.quantity) then raise exception 'Produto por unidade exige quantidade inteira.';end if;
  if v_product.track_stock then select * into v_stock from public.product_inventory where product_id=v_product.id and store_id=p_store_id for update;if not found then raise exception 'Estoque de % não foi inicializado.',v_product.name;end if;if v_stock.quantity_on_hand<v_item.quantity then raise exception 'Estoque insuficiente para %. Disponível: % %.',v_product.name,v_stock.quantity_on_hand,case when v_stock.unit='kg' then 'kg' else 'un.' end;end if;end if;
  v_total:=v_total+round(v_product.price*v_item.quantity,2);
 end loop;
 select coalesce(nullif(trim(u.raw_user_meta_data->>'full_name'),''),'Caixa') into v_actor_name from auth.users u where u.id=auth.uid();
 perform set_config('app.counter_sale','on',true);
 insert into public.orders(store_id,customer_name,customer_phone,status,payment_method,payment_status,fulfillment,address,address_complement,neighborhood,table_number,subtotal,delivery_fee,discount,total,customer_notes,created_by_user_id,created_by_display_name,sales_channel)
 values(p_store_id,'Venda balcão','00000000','delivered',p_payment_method,'pending','pickup',null,null,null,null,v_total,0,0,v_total,'PDV balcão',auth.uid(),coalesce(v_actor_name,'Caixa'),'counter') returning id,order_number into v_order_id,v_order_number;
 perform set_config('app.counter_sale','off',true);
 for v_item in select (value->>'product_id')::uuid product_id,sum((value->>'quantity')::numeric) quantity from jsonb_array_elements(p_items) x(value) group by (value->>'product_id')::uuid order by (value->>'product_id')::uuid loop
  select * into v_product from public.products where id=v_item.product_id and store_id=p_store_id and is_available;
  v_line:=round(v_product.price*v_item.quantity,2);
  insert into public.order_items(store_id,order_id,product_id,product_name_snapshot,unit_price,quantity,line_total,quantity_unit,prep_station) values(p_store_id,v_order_id,v_product.id,v_product.name,v_product.price,v_item.quantity,v_line,case when v_product.sale_type='weight' then 'kg' else 'unit' end,v_product.prep_station);
  if v_product.track_stock then update public.product_inventory set quantity_on_hand=quantity_on_hand-v_item.quantity,updated_at=now() where product_id=v_product.id and store_id=p_store_id and quantity_on_hand>=v_item.quantity returning quantity_on_hand into v_after;if not found then raise exception 'Estoque alterado durante a venda de %. Confira e refaça a venda.',v_product.name;end if;insert into public.product_inventory_movements(store_id,product_id,movement_type,quantity_delta,quantity_after,order_id,note,actor_user_id) values(p_store_id,v_product.id,'sale',-v_item.quantity,v_after,v_order_id,'Venda balcão — pedido #'||v_order_number,auth.uid());end if;
 end loop;
 perform public.update_order_payment_status(v_order_id,'paid');
 return jsonb_build_object('order_id',v_order_id,'order_number',v_order_number,'total',v_total,'payment_status','paid','sales_channel','counter');
end;$$;
revoke all on function public.create_counter_sale(uuid,jsonb,text) from public,anon;
grant execute on function public.create_counter_sale(uuid,jsonb,text) to authenticated,service_role;

alter function public.create_public_order(text,text,text,text,text,text,text,text,text,text,jsonb) rename to create_public_order_before_channel_tracking;
create or replace function public.create_public_order(
 p_store_slug text,p_customer_name text,p_customer_phone text,p_fulfillment text,p_address text,p_address_complement text,p_neighborhood text,p_table_number text,p_payment_method text,p_customer_notes text,p_items jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_result jsonb;v_order_id uuid;v_store_id uuid;v_channel text;
begin
 v_channel:=case when current_setting('app.sales_channel',true)='waiter' then 'waiter' when p_fulfillment='table' then 'table' else 'online' end;
 v_result:=public.create_public_order_before_channel_tracking(p_store_slug,p_customer_name,p_customer_phone,p_fulfillment,p_address,p_address_complement,p_neighborhood,p_table_number,p_payment_method,p_customer_notes,p_items);
 perform set_config('app.sales_channel','off',true);
 v_order_id:=(v_result->>'order_id')::uuid;select id into v_store_id from public.stores where slug=lower(trim(p_store_slug)) and is_published order by id limit 1;
 if v_order_id is null or v_store_id is null then raise exception 'Não foi possível identificar o pedido.';end if;
 update public.orders set sales_channel=v_channel where id=v_order_id and store_id=v_store_id;
 return v_result;
end;$$;
revoke all on function public.create_public_order(text,text,text,text,text,text,text,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.create_public_order(text,text,text,text,text,text,text,text,text,text,jsonb) to service_role;

-- Mark the two waiter order creation paths explicitly; table QR orders remain channel=table.

create or replace function public.waiter_guest_create_table_order(p_store_slug text,p_token text,p_table_id uuid,p_items jsonb,p_payment_method text,p_notes text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_table public.store_tables%rowtype;v_result jsonb;v_order_id uuid;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja não encontrada ou sem atendimento por mesa.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom removido ou inválido.';end if;
 select * into v_table from public.store_tables where id=p_table_id and store_id=v_store.id and is_active and status='occupied' and occupied_since is not null;
 if not found then raise exception 'Abra primeiro uma mesa disponível.';end if;
 if p_payment_method not in ('cash','card_machine') or p_payment_method is null then raise exception 'Escolha dinheiro ou cartão presencial. Pix será feito pelo cliente no QR da mesa.';end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>20 then raise exception 'Escolha de 1 a 20 produtos.';end if;
 perform set_config('app.sales_channel','waiter',true);
 v_result:=public.create_public_order(v_store.slug,'Mesa '||v_table.table_number||' — '||v_guest.display_name,'00000000','table',null,null,null,v_table.table_number::text,p_payment_method,left('Pedido lançado pelo garçom '||v_guest.display_name||case when nullif(trim(coalesce(p_notes,'')),'') is null then '' else ': '||trim(p_notes) end,500),p_items);
 v_order_id:=(v_result->>'order_id')::uuid;
 update public.orders set created_by_user_id=null,created_by_display_name=v_guest.display_name,table_id=p_table_id,sales_channel='waiter' where id=v_order_id and store_id=v_store.id;
 if not found then raise exception 'Pedido criado sem registrar o garçom; operação cancelada.';end if;
 return v_result||jsonb_build_object('table_number',v_table.table_number,'created_by',v_guest.display_name);
end;$$;
revoke all on function public.waiter_guest_create_table_order(text,text,uuid,jsonb,text,text) from public;
grant execute on function public.waiter_guest_create_table_order(text,text,uuid,jsonb,text,text) to anon,authenticated,service_role;

create or replace function public.waiter_create_table_order(p_store_id uuid,p_table_id uuid,p_items jsonb,p_notes text,p_payment_method text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_profile public.store_waiter_profiles%rowtype;v_table public.store_tables%rowtype;v_store public.stores%rowtype;v_result jsonb;v_order_id uuid;
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.';end if;
 select p.* into v_profile from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if not found then raise exception 'Garçom não autorizado nesta loja.';end if;
 select * into v_store from public.stores where id=p_store_id and is_published and approval_status='approved' and table_service_enabled;
 if not found then raise exception 'Loja não publicada ou sem atendimento por mesa.';end if;
 select * into v_table from public.store_tables where id=p_table_id and store_id=p_store_id and is_active and status='occupied' and occupied_since is not null;
 if not found then raise exception 'Abra primeiro uma mesa disponível no painel do garçom.';end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>20 then raise exception 'Escolha de 1 a 20 produtos.';end if;
 if p_payment_method not in ('cash','card_machine') or p_payment_method is null then raise exception 'Escolha dinheiro ou cartão presencial; Pix será pelo checkout do cliente.';end if;
 perform set_config('app.sales_channel','waiter',true);
 v_result:=public.create_public_order(v_store.slug,'Mesa '||v_table.table_number||' — '||v_profile.display_name,v_profile.phone,'table'::text,null::text,null::text,null::text,v_table.table_number::text,p_payment_method,left('Pedido lançado pelo garçom '||v_profile.display_name||case when nullif(trim(coalesce(p_notes,'')),'') is null then '' else ': '||trim(p_notes) end,500),p_items);
 v_order_id:=(v_result->>'order_id')::uuid;
 update public.orders set created_by_user_id=auth.uid(),created_by_display_name=v_profile.display_name,table_id=p_table_id,sales_channel='waiter' where id=v_order_id and store_id=p_store_id;
 if not found then raise exception 'Pedido criado sem registrar a autoria; operação cancelada.';end if;
 return v_result||jsonb_build_object('table_number',v_table.table_number,'created_by',v_profile.display_name);
end;$$;
revoke all on function public.waiter_create_table_order(uuid,uuid,jsonb,text,text) from public,anon;
grant execute on function public.waiter_create_table_order(uuid,uuid,jsonb,text,text) to authenticated,service_role;

create or replace function public.get_counter_catalog(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.store_members m where m.store_id=p_store_id and m.user_id=auth.uid() and m.role in ('owner','admin','cashier')) then raise exception 'Apenas ADM, dono ou caixa pode abrir o PDV.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'sale_type',p.sale_type,'weight_label',p.weight_label,'track_stock',p.track_stock,'quantity_on_hand',i.quantity_on_hand,'stock_unit',i.unit) order by p.sort_order,p.name) from public.products p left join public.product_inventory i on i.product_id=p.id and i.store_id=p.store_id where p.store_id=p_store_id and p.is_available=true),'[]'::jsonb);
end;$$;
revoke all on function public.get_counter_catalog(uuid) from public,anon;
grant execute on function public.get_counter_catalog(uuid) to authenticated,service_role;
