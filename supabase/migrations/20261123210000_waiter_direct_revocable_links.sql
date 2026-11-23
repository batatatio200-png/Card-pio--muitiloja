-- Direct bearer links for waiters: no account/password. Revoke link without deleting history.
create table if not exists public.store_guest_waiters(
 id uuid primary key default gen_random_uuid(),store_id uuid not null references public.stores(id) on delete cascade,
 display_name text not null check(length(trim(display_name)) between 2 and 80),
 token_hash bytea not null unique,created_by uuid not null references auth.users(id),created_at timestamptz not null default now(),
 revoked_at timestamptz,revoked_by uuid references auth.users(id)
);
create index if not exists store_guest_waiters_store_idx on public.store_guest_waiters(store_id,created_at desc);
alter table public.store_guest_waiters enable row level security;
revoke all on public.store_guest_waiters from public,anon,authenticated;

alter table public.order_item_delivery_audit alter column actor_user_id drop not null;
alter table public.order_item_delivery_audit add column if not exists guest_waiter_id uuid references public.store_guest_waiters(id) on delete set null;
alter table public.order_item_delivery_audit add constraint order_item_delivery_actor_check check ((actor_user_id is not null)::integer+(guest_waiter_id is not null)::integer=1);

create or replace function public.log_store_table_audit()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_name text;v_action text;v_guest_id uuid;
begin
 if old.status is distinct from new.status and new.status in ('occupied','available') then
  v_action:=case when new.status='occupied' then 'opened' else 'released' end;
  if auth.uid() is not null then
   select coalesce(p.display_name,au.email,'Equipe') into v_name from auth.users au left join public.store_waiter_profiles p on p.user_id=au.id and p.store_id=new.store_id and p.active where au.id=auth.uid();
   insert into public.store_table_audit(store_id,table_id,table_number,action,actor_user_id,actor_name) values(new.store_id,new.id,new.table_number,v_action,auth.uid(),v_name);
   if new.status='occupied' then new.last_opened_by:=auth.uid(); else new.last_released_by:=auth.uid();new.last_released_at:=now();end if;
  else
   begin v_guest_id:=nullif(current_setting('app.guest_waiter_id',true),'')::uuid;exception when others then v_guest_id:=null;end;
   if v_guest_id is not null then
    select display_name into v_name from public.store_guest_waiters where id=v_guest_id and store_id=new.store_id and revoked_at is null;
    if v_name is null then raise exception 'Link do garçom revogado.';end if;
    insert into public.store_table_audit(store_id,table_id,table_number,action,actor_user_id,actor_name) values(new.store_id,new.id,new.table_number,v_action,null,v_name);
    if new.status='occupied' then new.last_opened_by:=null;else new.last_released_by:=null;new.last_released_at:=now();end if;
   end if;
  end if;
 end if;
 return new;
end;$$;

create or replace function public.create_waiter_guest_access(p_store_id uuid,p_display_name text)
returns text language plpgsql security definer set search_path='' as $$
declare v_token text;v_name text;
begin
 v_name:=trim(coalesce(p_display_name,''));
 if length(v_name) not between 2 and 80 then raise exception 'Informe o nome do garçom (2 a 80 caracteres).';end if;
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Somente o responsável da loja pode criar acesso de garçom.';end if;
 if not exists(select 1 from public.stores where id=p_store_id and approval_status='approved' and table_service_enabled) then raise exception 'A loja precisa estar aprovada e aceitar atendimento por mesa.';end if;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 insert into public.store_guest_waiters(store_id,display_name,token_hash,created_by) values(p_store_id,v_name,extensions.digest(v_token,'sha256'),auth.uid());
 return v_token;
end;$$;

create or replace function public.revoke_waiter_guest_access(p_store_id uuid,p_waiter_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Acesso restrito ao responsável da loja.';end if;
 update public.store_guest_waiters set revoked_at=now(),revoked_by=auth.uid() where id=p_waiter_id and store_id=p_store_id and revoked_at is null;
 if not found then raise exception 'Garçom já removido ou não encontrado.';end if;
 return jsonb_build_object('revoked',true);
end;$$;

create or replace function public.waiter_guest_admin_list(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Acesso restrito ao responsável da loja.';end if;
 return jsonb_build_object(
 'waiters',coalesce((select jsonb_agg(x.obj order by x.name) from (select p.display_name name,jsonb_build_object('waiter_id',p.id,'display_name',p.display_name,'active',(p.revoked_at is null),'created_at',p.created_at,'access_type','link') obj from public.store_guest_waiters p where p.store_id=p_store_id union all select p.display_name name,jsonb_build_object('user_id',p.user_id,'display_name',p.display_name,'phone',p.phone,'active',p.active,'created_at',p.created_at,'access_type','account') obj from public.store_waiter_profiles p where p.store_id=p_store_id) x),'[]'::jsonb),
 'audit',coalesce((select jsonb_agg(jsonb_build_object('table_number',a.table_number,'action',a.action,'actor_name',a.actor_name,'created_at',a.created_at) order by a.created_at desc) from (select * from public.store_table_audit where store_id=p_store_id order by created_at desc limit 100) a),'[]'::jsonb));
end;$$;

create or replace function public.waiter_guest_context(p_store_slug text,p_token text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja sem atendimento por mesa ou não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Este link foi removido ou é inválido. Peça um novo acesso ao responsável.';end if;
 return jsonb_build_object('store',jsonb_build_object('id',v_store.id,'name',v_store.name,'slug',v_store.slug),'waiter',jsonb_build_object('id',v_guest.id,'name',v_guest.display_name),'tables',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'table_number',t.table_number,'status',t.status) order by t.table_number) from public.store_tables t where t.store_id=v_store.id and t.is_active),'[]'::jsonb),'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'category_id',p.category_id,'sale_type',p.sale_type,'weight_label',p.weight_label) order by p.sort_order,p.name) from public.products p where p.store_id=v_store.id and p.is_available),'[]'::jsonb));
end;$$;

create or replace function public.waiter_guest_open_table(p_store_slug text,p_token text,p_table_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_table public.store_tables%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja não encontrada ou sem atendimento por mesa.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom removido ou inválido.';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store.id::text,0));
 select * into v_table from public.store_tables where id=p_table_id and store_id=v_store.id and is_active for update;
 if not found then raise exception 'Mesa ativa não encontrada.';end if;
 if v_table.status='occupied' then return true;end if;
 if v_table.status<>'available' then raise exception 'Mesa indisponível.';end if;
 if exists(select 1 from public.orders where table_id=p_table_id and status<>'cancelled' and payment_status<>'paid') then raise exception 'Existe pedido sem pagamento confirmado; a mesa não pode ser aberta.';end if;
 if exists(select 1 from public.store_table_reservations where store_id=v_store.id and table_id=p_table_id and status in ('pending','confirmed') and slot_end>now()) then raise exception 'Mesa reservada: chame o responsável para conferir a reserva.';end if;
 perform set_config('app.guest_waiter_id',v_guest.id::text,true);
 update public.store_tables set status='occupied',occupied_since=coalesce(occupied_since,now()) where id=p_table_id;
 return true;
end;$$;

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
 v_result:=public.create_public_order(v_store.slug,'Mesa '||v_table.table_number||' — '||v_guest.display_name,'00000000','table',null,null,null,v_table.table_number::text,p_payment_method,left('Pedido lançado pelo garçom '||v_guest.display_name||case when nullif(trim(coalesce(p_notes,'')),'') is null then '' else ': '||trim(p_notes) end,500),p_items);
 v_order_id:=(v_result->>'order_id')::uuid;
 update public.orders set created_by_user_id=null,created_by_display_name=v_guest.display_name,table_id=p_table_id where id=v_order_id and store_id=v_store.id;
 if not found then raise exception 'Pedido criado sem registrar o garçom; operação cancelada.';end if;
 return v_result||jsonb_build_object('table_number',v_table.table_number,'created_by',v_guest.display_name);
end;$$;

create or replace function public.waiter_guest_table_orders(p_store_slug text,p_token text,p_table_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom removido ou inválido.';end if;
 if not exists(select 1 from public.store_tables where id=p_table_id and store_id=v_store.id) then raise exception 'Mesa não encontrada.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'order_number',o.order_number,'created_at',o.created_at,'created_by',coalesce(o.created_by_display_name,'Pedido do cliente'),'payment_status',o.payment_status,'payment_method',o.payment_method,'status',o.status,'total',o.total,'items',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit'),'notes',i.notes,'service_status',i.service_status,'delivered_by_display_name',i.delivered_by_display_name,'delivered_at',i.delivered_at) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=v_store.id)) order by o.created_at desc) from public.orders o where o.store_id=v_store.id and o.table_id=p_table_id),'[]'::jsonb);
end;$$;

create or replace function public.waiter_guest_mark_item_delivered(p_store_slug text,p_token text,p_item_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_item public.order_items%rowtype;v_order public.orders%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom removido ou inválido.';end if;
 select * into v_item from public.order_items where id=p_item_id and store_id=v_store.id for update;
 if not found then raise exception 'Item não encontrado.';end if;
 select * into v_order from public.orders where id=v_item.order_id and store_id=v_store.id and fulfillment='table' and status<>'cancelled' for update;
 if not found then raise exception 'Item não pertence a um pedido de mesa ativo.';end if;
 if v_item.service_status='delivered' then return jsonb_build_object('delivered',true,'already_delivered',true,'actor',v_item.delivered_by_display_name,'delivered_at',v_item.delivered_at);end if;
 update public.order_items set service_status='delivered',delivered_by=null,delivered_by_display_name=v_guest.display_name,delivered_at=now() where id=p_item_id and store_id=v_store.id;
 insert into public.order_item_delivery_audit(store_id,order_id,order_item_id,action,actor_user_id,guest_waiter_id,actor_display_name) values(v_store.id,v_item.order_id,p_item_id,'delivered',null,v_guest.id,v_guest.display_name);
 return jsonb_build_object('delivered',true,'already_delivered',false,'actor',v_guest.display_name,'delivered_at',now());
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
 if exists(select 1 from public.orders where table_id=p_table_id and store_id=v_store.id and status<>'cancelled' and payment_status<>'paid') then raise exception 'Ainda há pedido sem pagamento confirmado nesta mesa.';end if;
 perform set_config('app.guest_waiter_id',v_guest.id::text,true);
 update public.store_tables set status='available',occupied_since=null where id=p_table_id and store_id=v_store.id and status='occupied';
 if not found then raise exception 'Mesa não está ocupada.';end if;
 return true;
end;$$;

revoke all on function public.create_waiter_guest_access(uuid,text) from public;
grant execute on function public.create_waiter_guest_access(uuid,text) to authenticated;
revoke all on function public.revoke_waiter_guest_access(uuid,uuid) from public,anon;
grant execute on function public.revoke_waiter_guest_access(uuid,uuid) to authenticated;
revoke all on function public.waiter_guest_admin_list(uuid) from public,anon;
grant execute on function public.waiter_guest_admin_list(uuid) to authenticated;
revoke all on function public.waiter_guest_context(text,text) from public;
grant execute on function public.waiter_guest_context(text,text) to anon,authenticated;
revoke all on function public.waiter_guest_open_table(text,text,uuid) from public;
grant execute on function public.waiter_guest_open_table(text,text,uuid) to anon,authenticated;
revoke all on function public.waiter_guest_create_table_order(text,text,uuid,jsonb,text,text) from public;
grant execute on function public.waiter_guest_create_table_order(text,text,uuid,jsonb,text,text) to anon,authenticated;
revoke all on function public.waiter_guest_table_orders(text,text,uuid) from public;
grant execute on function public.waiter_guest_table_orders(text,text,uuid) to anon,authenticated;
revoke all on function public.waiter_guest_mark_item_delivered(text,text,uuid) from public;
grant execute on function public.waiter_guest_mark_item_delivered(text,text,uuid) to anon,authenticated;
revoke all on function public.waiter_guest_close_table(text,text,uuid) from public;
grant execute on function public.waiter_guest_close_table(text,text,uuid) to anon,authenticated;
