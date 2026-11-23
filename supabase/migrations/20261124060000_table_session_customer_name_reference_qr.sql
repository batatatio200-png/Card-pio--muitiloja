alter table public.store_tables
 add column if not exists service_customer_name text,
 add column if not exists service_reference text;

create or replace function public.waiter_guest_open_table_for_customer(p_store_slug text,p_token text,p_table_id uuid,p_customer_name text,p_reference text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_table public.store_tables%rowtype;v_name text;v_reference text;
begin
 v_name:=left(trim(coalesce(p_customer_name,'')),100);v_reference:=nullif(left(trim(coalesce(p_reference,'')),160),'');
 if v_name='' then raise exception 'Informe o nome do cliente para abrir a comanda.';end if;
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja sem atendimento por mesa ou não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom removido ou inválido.';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store.id::text,0));
 select * into v_table from public.store_tables where id=p_table_id and store_id=v_store.id and is_active for update;
 if not found then raise exception 'Mesa ativa não encontrada.';end if;
 if v_table.status='available' then
  if exists(select 1 from public.orders where store_id=v_store.id and table_id=p_table_id and status<>'cancelled' and payment_status<>'paid') then raise exception 'Existe pedido sem pagamento confirmado; a mesa não pode ser aberta.';end if;
  if exists(select 1 from public.store_table_reservations where store_id=v_store.id and table_id=p_table_id and status in ('pending','confirmed') and slot_end>now()) then raise exception 'Mesa reservada: chame o responsável para conferir a reserva.';end if;
  update public.store_tables set status='occupied',occupied_since=coalesce(occupied_since,now()),service_customer_name=v_name,service_reference=v_reference where id=p_table_id returning * into v_table;
 elsif exists(select 1 from public.orders where store_id=v_store.id and table_id=p_table_id and status<>'cancelled' and payment_status<>'paid') then
  if nullif(trim(coalesce(v_table.service_customer_name,'')),'') is not null and v_table.service_customer_name<>v_name then raise exception 'Esta mesa já tem uma comanda em andamento para %.',v_table.service_customer_name;end if;
  if nullif(trim(coalesce(v_table.service_customer_name,'')),'') is null then update public.store_tables set service_customer_name=v_name,service_reference=v_reference where id=p_table_id returning * into v_table;end if;
 else
  update public.store_tables set service_customer_name=v_name,service_reference=v_reference where id=p_table_id returning * into v_table;
 end if;
 perform set_config('app.guest_waiter_id',v_guest.id::text,true);
 return jsonb_build_object('table_id',v_table.id,'table_number',v_table.table_number,'status',v_table.status,'service_customer_name',v_table.service_customer_name,'service_reference',v_table.service_reference);
end;$$;

create or replace function public.waiter_open_table_for_customer(p_store_id uuid,p_table_id uuid,p_customer_name text,p_reference text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_table public.store_tables%rowtype;v_name text;v_reference text;
begin
 v_name:=left(trim(coalesce(p_customer_name,'')),100);v_reference:=nullif(left(trim(coalesce(p_reference,'')),160),'');
 if v_name='' then raise exception 'Informe o nome do cliente para abrir a comanda.';end if;
 if auth.uid() is null or not exists(select 1 from public.store_members m join public.store_waiter_profiles p on p.store_id=m.store_id and p.user_id=m.user_id and p.active where m.store_id=p_store_id and m.user_id=auth.uid() and m.role='waiter') then raise exception 'Acesso restrito ao garçom desta loja.';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_store_id::text,0));
 select t.* into v_table from public.store_tables t join public.stores s on s.id=t.store_id where t.id=p_table_id and t.store_id=p_store_id and t.is_active and s.approval_status='approved' and s.table_service_enabled for update of t;
 if not found then raise exception 'Mesa ativa não encontrada.';end if;
 if v_table.status='available' then
  if exists(select 1 from public.orders where store_id=p_store_id and table_id=p_table_id and status<>'cancelled' and payment_status<>'paid') then raise exception 'Existe pedido sem pagamento confirmado; a mesa não pode ser aberta.';end if;
  if exists(select 1 from public.store_table_reservations where store_id=p_store_id and table_id=p_table_id and status in ('pending','confirmed') and slot_end>now()) then raise exception 'Mesa reservada: chame o responsável para conferir a reserva.';end if;
  update public.store_tables set status='occupied',occupied_since=coalesce(occupied_since,now()),last_opened_by=auth.uid(),service_customer_name=v_name,service_reference=v_reference where id=p_table_id returning * into v_table;
 elsif exists(select 1 from public.orders where store_id=p_store_id and table_id=p_table_id and status<>'cancelled' and payment_status<>'paid') then
  if nullif(trim(coalesce(v_table.service_customer_name,'')),'') is not null and v_table.service_customer_name<>v_name then raise exception 'Esta mesa já tem uma comanda em andamento para %.',v_table.service_customer_name;end if;
  if nullif(trim(coalesce(v_table.service_customer_name,'')),'') is null then update public.store_tables set service_customer_name=v_name,service_reference=v_reference where id=p_table_id returning * into v_table;end if;
 else
  update public.store_tables set service_customer_name=v_name,service_reference=v_reference where id=p_table_id returning * into v_table;
 end if;
 return jsonb_build_object('table_id',v_table.id,'table_number',v_table.table_number,'status',v_table.status,'service_customer_name',v_table.service_customer_name,'service_reference',v_table.service_reference);
end;$$;

create or replace function public.get_public_table_service_session(p_store_slug text,p_table_number integer)
returns jsonb language sql stable security definer set search_path='' as $$
 select case when t.id is null or t.status<>'occupied' or nullif(trim(coalesce(t.service_customer_name,'')),'') is null then jsonb_build_object('active',false)
 else jsonb_build_object('active',true,'table_number',t.table_number,'customer_name',t.service_customer_name,'reference',t.service_reference) end
 from public.stores s left join public.store_tables t on t.store_id=s.id and t.table_number=p_table_number and t.is_active
 where s.slug=lower(trim(p_store_slug)) and s.is_published and s.approval_status='approved' and s.table_service_enabled
$$;

create or replace function public.waiter_guest_table_statuses(p_store_slug text,p_token text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja sem atendimento por mesa ou não encontrada.';end if;
 if not exists(select 1 from public.store_guest_waiters w where w.store_id=v_store.id and w.token_hash=extensions.digest(coalesce(p_token,''),'sha256') and w.revoked_at is null) then raise exception 'Link do garçom removido ou inválido.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'table_number',t.table_number,'status',t.status,'service_customer_name',t.service_customer_name,'service_reference',t.service_reference) order by t.table_number) from public.store_tables t where t.store_id=v_store.id and t.is_active),'[]'::jsonb);
end;$$;

create or replace function public.waiter_claimed_table_statuses(p_store_slug text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.';end if;
 select s.* into v_store from public.stores s join public.store_members m on m.store_id=s.id and m.user_id=auth.uid() and m.role='waiter' where s.slug=lower(trim(p_store_slug)) and s.approval_status='approved' and s.table_service_enabled;
 if not found or not exists(select 1 from public.store_waiter_profiles p where p.store_id=v_store.id and p.user_id=auth.uid() and p.active) then raise exception 'Acesso de garçom não autorizado ou desativado.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'table_number',t.table_number,'status',t.status,'service_customer_name',t.service_customer_name,'service_reference',t.service_reference) order by t.table_number) from public.store_tables t where t.store_id=v_store.id and t.is_active),'[]'::jsonb);
end;$$;

create or replace function public.waiter_guest_context(p_store_slug text,p_token text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja sem atendimento por mesa ou não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Este link foi removido ou é inválido. Peça um novo acesso ao responsável.';end if;
 return jsonb_build_object('store',jsonb_build_object('id',v_store.id,'name',v_store.name,'slug',v_store.slug,'table_origin',(select o.origin_key from public.store_qr_origins o where o.store_id=v_store.id and o.origin_key='loja' and o.is_active limit 1)),'waiter',jsonb_build_object('id',v_guest.id,'name',v_guest.display_name),'tables',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'table_number',t.table_number,'status',t.status,'service_customer_name',t.service_customer_name,'service_reference',t.service_reference) order by t.table_number) from public.store_tables t where t.store_id=v_store.id and t.is_active),'[]'::jsonb),'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'category_id',p.category_id,'sale_type',p.sale_type,'weight_label',p.weight_label) order by p.sort_order,p.name) from public.products p where p.store_id=v_store.id and p.is_available),'[]'::jsonb));
end;$$;

create or replace function public.waiter_claimed_context(p_store_slug text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_profile public.store_waiter_profiles%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre para abrir o painel do garçom.';end if;
 select s.* into v_store from public.stores s join public.store_members m on m.store_id=s.id and m.user_id=auth.uid() and m.role='waiter' where s.slug=lower(trim(p_store_slug)) and s.approval_status='approved' and s.table_service_enabled;
 if not found then raise exception 'Acesso de garçom não autorizado para esta loja.';end if;
 select * into v_profile from public.store_waiter_profiles where store_id=v_store.id and user_id=auth.uid() and active;
 if not found then raise exception 'Acesso de garçom desativado.';end if;
 return jsonb_build_object('store',jsonb_build_object('id',v_store.id,'name',v_store.name,'slug',v_store.slug),'waiter',jsonb_build_object('name',v_profile.display_name,'phone',v_profile.phone),'tables',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'table_number',t.table_number,'status',t.status,'service_customer_name',t.service_customer_name,'service_reference',t.service_reference) order by t.table_number) from public.store_tables t where t.store_id=v_store.id and t.is_active),'[]'::jsonb),'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'category_id',p.category_id,'sale_type',p.sale_type,'weight_label',p.weight_label) order by p.sort_order,p.name) from public.products p where p.store_id=v_store.id and p.is_available),'[]'::jsonb));
end;$$;

create or replace function public.close_store_table(p_table_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_store_id uuid;
begin
 if auth.uid() is null then raise exception 'Entre no painel da loja.';end if;
 select t.store_id into v_store_id from public.store_tables t join public.store_members m on m.store_id=t.store_id where t.id=p_table_id and m.user_id=auth.uid() and m.role in ('owner','admin','cashier','waiter');
 if v_store_id is null then raise exception 'Mesa não encontrada ou sem permissão para liberá-la.';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store_id::text,0));
 if exists(select 1 from public.table_bill_payments b where b.store_id=v_store_id and b.table_id=p_table_id and b.status='pending') then raise exception 'Há uma conta aguardando confirmação do pagamento nesta mesa.';end if;
 if exists(select 1 from public.orders o where o.table_id=p_table_id and o.store_id=v_store_id and o.status<>'cancelled' and o.payment_status<>'paid') then raise exception 'Ainda há pedido sem pagamento confirmado nesta mesa.';end if;
 update public.store_tables set status='available',occupied_since=null,service_customer_name=null,service_reference=null where id=p_table_id and store_id=v_store_id and status='occupied';
 if not found then raise exception 'Mesa não está ocupada ou não foi possível liberá-la.';end if;
 return true;
end;$$;

create or replace function public.waiter_guest_close_table(p_store_slug text,p_token text,p_table_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom removido ou inválido.';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store.id::text,0));
 if exists(select 1 from public.table_bill_payments b where b.store_id=v_store.id and b.table_id=p_table_id and b.status='pending') then raise exception 'Há uma conta aguardando confirmação do pagamento nesta mesa.';end if;
 if exists(select 1 from public.orders where table_id=p_table_id and store_id=v_store.id and status<>'cancelled' and payment_status<>'paid') then raise exception 'Ainda há pedido sem pagamento confirmado nesta mesa.';end if;
 perform set_config('app.guest_waiter_id',v_guest.id::text,true);
 update public.store_tables set status='available',occupied_since=null,service_customer_name=null,service_reference=null where id=p_table_id and store_id=v_store.id and status='occupied';
 if not found then raise exception 'Mesa não está ocupada.';end if;
 return true;
end;$$;

create or replace function public.release_all_store_tables(p_store_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_released integer;v_available integer;
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Somente o ADM da loja pode liberar todas as mesas.';end if;
 if not exists(select 1 from public.stores s where s.id=p_store_id and s.approval_status='approved' and s.table_service_enabled) then raise exception 'A loja precisa estar aprovada e com atendimento por mesa ativo.';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_store_id::text,0));
 if exists(select 1 from public.table_bill_payments b where b.store_id=p_store_id and b.status='pending') then raise exception 'Há uma conta aguardando conferência do ADM. Nenhuma mesa foi liberada.';end if;
 if exists(select 1 from public.store_tables t join public.orders o on o.store_id=t.store_id and o.table_id=t.id where t.store_id=p_store_id and t.is_active and t.status='occupied' and o.status<>'cancelled' and o.payment_status<>'paid') then raise exception 'Há pedido sem pagamento confirmado em uma ou mais mesas. Nenhuma mesa foi liberada.';end if;
 update public.store_tables set status='available',occupied_since=null,service_customer_name=null,service_reference=null where store_id=p_store_id and is_active and status='occupied';
 get diagnostics v_released=row_count;
 select count(*) into v_available from public.store_tables where store_id=p_store_id and is_active and status='available';
 return jsonb_build_object('released_count',v_released,'available_count',v_available,'all_clear',true);
end;$$;

create or replace function public.create_public_order(p_store_slug text,p_customer_name text,p_customer_phone text,p_fulfillment text,p_address text,p_address_complement text,p_neighborhood text,p_table_number text,p_payment_method text,p_customer_notes text,p_items jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_result jsonb;v_order_id uuid;v_store_id uuid;v_channel text;v_session_name text;v_session_reference text;
begin
 v_channel:=case when current_setting('app.sales_channel',true)='waiter' then 'waiter' when p_fulfillment='table' then 'table' else 'online' end;
 v_result:=public.create_public_order_before_channel_tracking(p_store_slug,p_customer_name,p_customer_phone,p_fulfillment,p_address,p_address_complement,p_neighborhood,p_table_number,p_payment_method,p_customer_notes,p_items);
 perform set_config('app.sales_channel','off',true);
 v_order_id:=(v_result->>'order_id')::uuid;
 select id into v_store_id from public.stores where slug=lower(trim(p_store_slug)) and is_published order by id limit 1;
 if v_order_id is null or v_store_id is null then raise exception 'Não foi possível identificar o pedido.';end if;
 if p_fulfillment='table' and p_table_number is not null then
  select t.service_customer_name,t.service_reference into v_session_name,v_session_reference from public.store_tables t where t.store_id=v_store_id and t.table_number::text=trim(p_table_number) and t.is_active and t.status='occupied';
 end if;
 update public.orders set sales_channel=v_channel,customer_name=coalesce(nullif(trim(v_session_name),''),customer_name),address_complement=coalesce(nullif(trim(v_session_reference),''),address_complement) where id=v_order_id and store_id=v_store_id;
 return v_result;
end;$$;
revoke all on function public.waiter_guest_open_table_for_customer(text,text,uuid,text,text) from public;
grant execute on function public.waiter_guest_open_table_for_customer(text,text,uuid,text,text) to anon,authenticated,service_role;
revoke all on function public.waiter_open_table_for_customer(uuid,uuid,text,text) from public,anon;
grant execute on function public.waiter_open_table_for_customer(uuid,uuid,text,text) to authenticated,service_role;
revoke all on function public.get_public_table_service_session(text,integer) from public;
grant execute on function public.get_public_table_service_session(text,integer) to anon,authenticated,service_role;
revoke all on function public.waiter_guest_table_statuses(text,text) from public;
grant execute on function public.waiter_guest_table_statuses(text,text) to anon,authenticated,service_role;
revoke all on function public.waiter_claimed_table_statuses(text) from public,anon;
grant execute on function public.waiter_claimed_table_statuses(text) to authenticated,service_role;
