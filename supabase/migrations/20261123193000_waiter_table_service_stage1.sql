-- Waiter access, table orders, per-item delivery and table audit.
alter table public.store_members drop constraint if exists store_members_role_check;
alter table public.store_members add constraint store_members_role_check check(role in ('owner','admin','kitchen','cashier','waiter'));

create table if not exists public.store_waiter_invites(
 id uuid primary key default gen_random_uuid(),store_id uuid not null references public.stores(id) on delete cascade,
 token_hash bytea not null unique,created_by uuid not null references auth.users(id),created_at timestamptz not null default now(),
 expires_at timestamptz not null,claimed_by uuid references auth.users(id),claimed_at timestamptz
);
create table if not exists public.store_waiter_profiles(
 store_id uuid not null references public.stores(id) on delete cascade,user_id uuid not null references auth.users(id) on delete cascade,
 display_name text not null check(length(trim(display_name)) between 2 and 80),phone text not null check(length(regexp_replace(phone,'[^0-9]','','g'))>=8),
 active boolean not null default true,created_at timestamptz not null default now(),primary key(store_id,user_id)
);
create table if not exists public.store_table_audit(
 id uuid primary key default gen_random_uuid(),store_id uuid not null references public.stores(id) on delete cascade,
 table_id uuid not null references public.store_tables(id) on delete cascade,table_number integer not null,
 action text not null check(action in ('opened','released')),actor_user_id uuid references auth.users(id),
 actor_name text,created_at timestamptz not null default now()
);
revoke all on public.store_waiter_invites,public.store_waiter_profiles,public.store_table_audit from public,anon,authenticated;
alter table public.store_waiter_invites enable row level security;
alter table public.store_waiter_profiles enable row level security;
alter table public.store_table_audit enable row level security;

alter table public.orders add column if not exists created_by_user_id uuid references auth.users(id);
alter table public.orders add column if not exists created_by_display_name text;
alter table public.order_items add column if not exists service_status text not null default 'pending' check(service_status in ('pending','delivered'));
alter table public.order_items add column if not exists delivered_by uuid references auth.users(id);
alter table public.order_items add column if not exists delivered_at timestamptz;
alter table public.store_tables add column if not exists last_opened_by uuid references auth.users(id);
alter table public.store_tables add column if not exists last_released_by uuid references auth.users(id);
alter table public.store_tables add column if not exists last_released_at timestamptz;

create or replace function public.create_waiter_invite(p_store_id uuid)
returns text language plpgsql security definer set search_path='' as $$
declare v_token text; v_store public.stores%rowtype;
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Somente o responsável da loja pode convidar garçons.'; end if;
 select * into v_store from public.stores where id=p_store_id and approval_status='approved' and table_service_enabled;
 if not found then raise exception 'A loja precisa estar aprovada e aceitar atendimento por mesa.'; end if;
 v_token:=encode(extensions.gen_random_bytes(24),'hex');
 insert into public.store_waiter_invites(store_id,token_hash,created_by,expires_at) values(p_store_id,extensions.digest(v_token,'sha256'),auth.uid(),now()+interval '7 days');
 return v_token;
end; $$;

create or replace function public.claim_waiter_invite(p_store_slug text,p_token text,p_display_name text,p_phone text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_invite public.store_waiter_invites%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre ou crie sua conta antes de aceitar o convite.'; end if;
 if length(trim(coalesce(p_display_name,''))) not between 2 and 80 or length(regexp_replace(coalesce(p_phone,''),'[^0-9]','','g'))<8 then raise exception 'Informe nome e telefone válidos.'; end if;
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled;
 if not found then raise exception 'Loja sem atendimento por mesa ou não encontrada.'; end if;
 select * into v_invite from public.store_waiter_invites where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and claimed_at is null and expires_at>now() for update;
 if not found then raise exception 'Convite inválido, expirado ou já utilizado.'; end if;
 if exists(select 1 from public.store_members where store_id=v_store.id and user_id=auth.uid() and role in ('owner','admin','cashier','kitchen')) then raise exception 'Esta conta já possui acesso de equipe nesta loja.'; end if;
 insert into public.store_members(store_id,user_id,role) values(v_store.id,auth.uid(),'waiter') on conflict(store_id,user_id) do update set role='waiter';
 insert into public.store_waiter_profiles(store_id,user_id,display_name,phone,active) values(v_store.id,auth.uid(),trim(p_display_name),trim(p_phone),true)
 on conflict(store_id,user_id) do update set display_name=excluded.display_name,phone=excluded.phone,active=true;
 update public.store_waiter_invites set claimed_by=auth.uid(),claimed_at=now() where id=v_invite.id;
 return jsonb_build_object('store_id',v_store.id,'store_name',v_store.name,'slug',v_store.slug,'display_name',trim(p_display_name));
end; $$;

create or replace function public.waiter_admin_list(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Acesso restrito ao responsável da loja.'; end if;
 return jsonb_build_object(
  'waiters',coalesce((select jsonb_agg(jsonb_build_object('user_id',p.user_id,'display_name',p.display_name,'phone',p.phone,'active',p.active,'created_at',p.created_at) order by p.display_name) from public.store_waiter_profiles p where p.store_id=p_store_id),'[]'::jsonb),
  'audit',coalesce((select jsonb_agg(jsonb_build_object('table_number',a.table_number,'action',a.action,'actor_name',a.actor_name,'created_at',a.created_at) order by a.created_at desc) from (select * from public.store_table_audit where store_id=p_store_id order by created_at desc limit 100) a),'[]'::jsonb));
end; $$;

create or replace function public.waiter_admin_deactivate(p_store_id uuid,p_user_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Acesso restrito ao responsável da loja.'; end if;
 update public.store_waiter_profiles set active=false where store_id=p_store_id and user_id=p_user_id;
 delete from public.store_members where store_id=p_store_id and user_id=p_user_id and role='waiter';
 if not found then raise exception 'Garçom não encontrado.'; end if;
 return jsonb_build_object('deactivated',true);
end; $$;

create or replace function public.waiter_claimed_context(p_store_slug text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_profile public.store_waiter_profiles%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre para abrir o painel do garçom.'; end if;
 select s.* into v_store from public.stores s join public.store_members m on m.store_id=s.id and m.user_id=auth.uid() and m.role='waiter' where s.slug=lower(trim(p_store_slug)) and s.approval_status='approved' and s.table_service_enabled;
 if not found then raise exception 'Acesso de garçom não autorizado para esta loja.'; end if;
 select * into v_profile from public.store_waiter_profiles where store_id=v_store.id and user_id=auth.uid() and active;
 if not found then raise exception 'Acesso de garçom desativado.'; end if;
 return jsonb_build_object('store',jsonb_build_object('id',v_store.id,'name',v_store.name,'slug',v_store.slug),'waiter',jsonb_build_object('name',v_profile.display_name,'phone',v_profile.phone),
 'tables',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'table_number',t.table_number,'status',t.status) order by t.table_number) from public.store_tables t where t.store_id=v_store.id and t.is_active),'[]'::jsonb),
 'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'category_id',p.category_id,'sale_type',p.sale_type) order by p.sort_order,p.name) from public.products p where p.store_id=v_store.id and p.is_available and p.sale_type='unit'),'[]'::jsonb));
end; $$;

create or replace function public.waiter_open_table(p_store_id uuid,p_table_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_table public.store_tables%rowtype;
begin
 if auth.uid() is null or not exists(select 1 from public.store_members m join public.store_waiter_profiles p on p.store_id=m.store_id and p.user_id=m.user_id and p.active where m.store_id=p_store_id and m.user_id=auth.uid() and m.role='waiter') then raise exception 'Acesso restrito ao garçom desta loja.'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_store_id::text,0));
 select t.* into v_table from public.store_tables t join public.stores s on s.id=t.store_id where t.id=p_table_id and t.store_id=p_store_id and t.is_active and s.approval_status='approved' and s.table_service_enabled for update of t;
 if not found then raise exception 'Mesa ativa não encontrada.'; end if;
 if v_table.status='occupied' then return true; end if;
 if v_table.status<>'available' then raise exception 'Mesa indisponível.'; end if;
 if exists(select 1 from public.orders where table_id=p_table_id and status<>'cancelled' and payment_status<>'paid') then raise exception 'Existe pedido sem pagamento confirmado; a mesa não pode ser aberta.'; end if;
 if exists(select 1 from public.store_table_reservations where store_id=p_store_id and table_id=p_table_id and status in ('pending','confirmed') and slot_end>now()) then raise exception 'Mesa reservada: chame o responsável para conferir a reserva.'; end if;
 update public.store_tables set status='occupied',occupied_since=coalesce(occupied_since,now()),last_opened_by=auth.uid() where id=p_table_id;
 return true;
end; $$;

create or replace function public.waiter_create_table_order(p_store_id uuid,p_table_id uuid,p_items jsonb,p_notes text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_profile public.store_waiter_profiles%rowtype;v_table public.store_tables%rowtype;v_store public.stores%rowtype;v_result jsonb;v_order_id uuid;
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.'; end if;
 select p.* into v_profile from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if not found then raise exception 'Garçom não autorizado nesta loja.'; end if;
 select * into v_store from public.stores where id=p_store_id and is_published and approval_status='approved' and table_service_enabled;
 if not found then raise exception 'Loja não publicada ou sem atendimento por mesa.'; end if;
 select * into v_table from public.store_tables where id=p_table_id and store_id=p_store_id and is_active and status='occupied' and occupied_since is not null;
 if not found then raise exception 'Abra primeiro uma mesa disponível no painel do garçom.'; end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>20 then raise exception 'Escolha de 1 a 20 produtos.'; end if;
 v_result:=public.create_public_order(v_store.slug,'Mesa '||v_table.table_number||' — '||v_profile.display_name,v_profile.phone,'table'::text,null::text,null::text,null::text,v_table.table_number::text,'cash'::text,left('Pedido lançado pelo garçom '||v_profile.display_name||case when nullif(trim(coalesce(p_notes,'')),'') is null then '' else ': '||trim(p_notes) end,500),p_items);
 v_order_id:=(v_result->>'order_id')::uuid;
 update public.orders set created_by_user_id=auth.uid(),created_by_display_name=v_profile.display_name,table_id=p_table_id where id=v_order_id and store_id=p_store_id;
 if not found then raise exception 'Pedido criado sem registrar a autoria; operação cancelada.'; end if;
 return v_result||jsonb_build_object('table_number',v_table.table_number,'created_by',v_profile.display_name);
end; $$;

create or replace function public.waiter_table_orders(p_store_id uuid,p_table_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.store_members m join public.store_waiter_profiles p on p.store_id=m.store_id and p.user_id=m.user_id and p.active where m.store_id=p_store_id and m.user_id=auth.uid() and m.role='waiter') then raise exception 'Acesso restrito ao garçom desta loja.'; end if;
 if not exists(select 1 from public.store_tables where id=p_table_id and store_id=p_store_id) then raise exception 'Mesa não encontrada.'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'order_number',o.order_number,'created_at',o.created_at,'created_by',coalesce(o.created_by_display_name,'Pedido do cliente'),'payment_status',o.payment_status,'payment_method',o.payment_method,'status',o.status,'total',o.total,'items',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit','unit','notes',i.notes,'service_status',i.service_status) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=p_store_id)) order by o.created_at desc) from public.orders o where o.store_id=p_store_id and o.table_id=p_table_id),'[]'::jsonb);
end; $$;

create or replace function public.waiter_mark_item_delivered(p_store_id uuid,p_item_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.store_members m join public.store_waiter_profiles p on p.store_id=m.store_id and p.user_id=m.user_id and p.active where m.store_id=p_store_id and m.user_id=auth.uid() and m.role='waiter') then raise exception 'Acesso restrito ao garçom desta loja.'; end if;
 update public.order_items i set service_status='delivered',delivered_by=auth.uid(),delivered_at=now() from public.orders o where i.id=p_item_id and i.store_id=p_store_id and o.id=i.order_id and o.store_id=p_store_id and o.table_id is not null and o.status<>'cancelled' and i.service_status='pending';
 if not found then raise exception 'Item não encontrado, já entregue ou pedido cancelado.'; end if;
 return jsonb_build_object('delivered',true,'delivered_by',auth.uid());
end; $$;

create or replace function public.log_store_table_audit()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_name text;v_action text;
begin
 if old.status is distinct from new.status and new.status in ('occupied','available') and auth.uid() is not null then
  v_action:=case when new.status='occupied' then 'opened' else 'released' end;
  select coalesce(p.display_name,au.email,'Equipe') into v_name from auth.users au left join public.store_waiter_profiles p on p.user_id=au.id and p.store_id=new.store_id and p.active where au.id=auth.uid();
  insert into public.store_table_audit(store_id,table_id,table_number,action,actor_user_id,actor_name) values(new.store_id,new.id,new.table_number,v_action,auth.uid(),v_name);
  if new.status='occupied' then new.last_opened_by:=auth.uid(); else new.last_released_by:=auth.uid();new.last_released_at:=now(); end if;
 end if;
 return new;
end; $$;
drop trigger if exists store_table_audit_status on public.store_tables;
create trigger store_table_audit_status before update of status on public.store_tables for each row execute function public.log_store_table_audit();

create or replace function public.is_store_waiter(p_store_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.store_members m where m.store_id=p_store_id and m.user_id=auth.uid() and m.role='waiter')
$$;
revoke all on function public.is_store_waiter(uuid) from public,anon;
grant execute on function public.is_store_waiter(uuid) to authenticated;

-- Waiters can inspect only table orders/items, not delivery/pickup customer data or staff roster.
drop policy if exists orders_member_read on public.orders;
create policy orders_member_read on public.orders for select to authenticated using (
 exists(select 1 from public.store_members m where m.store_id=orders.store_id and m.user_id=auth.uid()
  and (m.role<>'waiter' or orders.fulfillment='table'))
);
drop policy if exists order_items_member_read on public.order_items;
create policy order_items_member_read on public.order_items for select to authenticated using (
 exists(select 1 from public.store_members m where m.store_id=order_items.store_id and m.user_id=auth.uid()
  and (m.role<>'waiter' or exists(select 1 from public.orders o where o.id=order_items.order_id and o.store_id=order_items.store_id and o.fulfillment='table')))
);
drop policy if exists members_read_store on public.store_members;
create policy members_read_store on public.store_members for select to authenticated using (
 is_store_member(store_id) and (not public.is_store_waiter(store_id) or user_id=auth.uid())
);

-- Existing open/close procedures retain their payment and reservation checks; include waiter role.
create or replace function public.close_store_table(p_table_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_store_id uuid;
begin
 if auth.uid() is null then raise exception 'Entre no painel da loja.'; end if;
 select t.store_id into v_store_id from public.store_tables t join public.store_members m on m.store_id=t.store_id where t.id=p_table_id and m.user_id=auth.uid() and m.role in ('owner','admin','cashier','waiter');
 if v_store_id is null then raise exception 'Mesa não encontrada ou sem permissão para liberá-la.'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store_id::text,0));
 if exists(select 1 from public.orders o where o.table_id=p_table_id and o.store_id=v_store_id and o.status<>'cancelled' and o.payment_status<>'paid') then raise exception 'Ainda há pedido sem pagamento confirmado nesta mesa.'; end if;
 update public.store_tables set status='available',occupied_since=null where id=p_table_id and store_id=v_store_id and status='occupied';
 if not found then raise exception 'Mesa não está ocupada ou não foi possível liberá-la.'; end if;
 return true;
end; $$;

create or replace function public.open_store_table(p_table_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_store_id uuid;v_status text;
begin
 if auth.uid() is null then raise exception 'Entre no painel da loja.'; end if;
 select t.store_id into v_store_id from public.store_tables t join public.store_members m on m.store_id=t.store_id where t.id=p_table_id and m.user_id=auth.uid() and m.role in ('owner','admin','cashier','waiter');
 if v_store_id is null then raise exception 'Mesa não encontrada ou sem permissão para abri-la.'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store_id::text,0));
 select t.status into v_status from public.store_tables t join public.stores s on s.id=t.store_id where t.id=p_table_id and t.store_id=v_store_id and t.is_active and s.approval_status='approved' and s.table_service_enabled for update of t;
 if not found then raise exception 'Mesa ativa não encontrada nesta loja ou atendimento por mesa indisponível.'; end if;
 if v_status='occupied' then return true; end if;
 if v_status<>'available' then raise exception 'Esta mesa não está disponível para abertura.'; end if;
 if exists(select 1 from public.orders where store_id=v_store_id and table_id=p_table_id and status<>'cancelled' and payment_status<>'paid') then raise exception 'Há pedido sem pagamento confirmado nesta mesa; ela não pode ser aberta manualmente.'; end if;
 if exists(select 1 from public.store_table_reservations where store_id=v_store_id and table_id=p_table_id and status in ('pending','confirmed') and slot_end>now()) then raise exception 'Esta mesa tem reserva ativa; gerencie a reserva antes de abri-la manualmente.'; end if;
 update public.store_tables set status='occupied',occupied_since=now() where id=p_table_id and store_id=v_store_id and status='available';
 if not found then raise exception 'Não foi possível abrir esta mesa.'; end if;
 return true;
end; $$;

revoke all on function public.create_waiter_invite(uuid) from public,anon;
revoke all on function public.claim_waiter_invite(text,text,text,text) from public,anon;
revoke all on function public.waiter_admin_list(uuid) from public,anon;
revoke all on function public.waiter_admin_deactivate(uuid,uuid) from public,anon;
revoke all on function public.waiter_claimed_context(text) from public,anon;
revoke all on function public.waiter_open_table(uuid,uuid) from public,anon;
revoke all on function public.waiter_create_table_order(uuid,uuid,jsonb,text) from public,anon;
revoke all on function public.waiter_table_orders(uuid,uuid) from public,anon;
revoke all on function public.waiter_mark_item_delivered(uuid,uuid) from public,anon;
revoke all on function public.open_store_table(uuid) from public,anon;
revoke all on function public.close_store_table(uuid) from public,anon;
grant execute on function public.create_waiter_invite(uuid) to authenticated;
grant execute on function public.claim_waiter_invite(text,text,text,text) to authenticated;
grant execute on function public.waiter_admin_list(uuid) to authenticated;
grant execute on function public.waiter_admin_deactivate(uuid,uuid) to authenticated;
grant execute on function public.waiter_claimed_context(text) to authenticated;
grant execute on function public.waiter_open_table(uuid,uuid) to authenticated;
grant execute on function public.waiter_create_table_order(uuid,uuid,jsonb,text) to authenticated;
grant execute on function public.waiter_table_orders(uuid,uuid) to authenticated;
grant execute on function public.waiter_mark_item_delivered(uuid,uuid) to authenticated;
grant execute on function public.open_store_table(uuid) to authenticated;
grant execute on function public.close_store_table(uuid) to authenticated;
