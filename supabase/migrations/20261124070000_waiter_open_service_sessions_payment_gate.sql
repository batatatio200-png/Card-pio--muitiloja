create table if not exists public.waiter_service_sessions(
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id) on delete cascade,
 public_token uuid not null default gen_random_uuid() unique,
 customer_name text not null check(length(trim(customer_name)) between 2 and 100),
 location_reference text check(location_reference is null or length(location_reference)<=160),
 created_by_guest_waiter_id uuid references public.store_guest_waiters(id) on delete set null,
 created_by_user_id uuid references auth.users(id) on delete set null,
 created_by_name text not null,
 status text not null default 'open' check(status in ('open','closed','expired')),
 expires_at timestamptz not null,
 closed_at timestamptz,
 closed_by_guest_waiter_id uuid references public.store_guest_waiters(id) on delete set null,
 closed_by_user_id uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 check(((created_by_guest_waiter_id is null)::int+(created_by_user_id is null)::int)=1)
);
create index if not exists waiter_service_sessions_store_open_idx on public.waiter_service_sessions(store_id,status,expires_at);
alter table public.waiter_service_sessions enable row level security;

alter table public.orders add column if not exists service_session_id uuid references public.waiter_service_sessions(id) on delete set null;
alter table public.orders add column if not exists service_payment_payer_name text;
alter table public.orders add column if not exists service_payment_reported_amount numeric(10,2);
alter table public.orders add column if not exists service_payment_note text;
alter table public.orders add column if not exists service_payment_reported_at timestamptz;
alter table public.orders add column if not exists service_payment_reported_by_guest_waiter_id uuid references public.store_guest_waiters(id) on delete set null;
alter table public.orders add column if not exists service_payment_reported_by_user_id uuid references auth.users(id) on delete set null;
alter table public.orders add column if not exists service_payment_confirmed_at timestamptz;
alter table public.orders add column if not exists service_payment_confirmed_by uuid references auth.users(id) on delete set null;

create or replace function public.validate_order_service_mode_and_reserve_table()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_table_number integer;v_table_status text;v_occupied_since timestamptz;v_session_id uuid;
begin
 if not exists(select 1 from public.stores where id=new.store_id and is_published=true) then raise exception 'Loja não encontrada ou cardápio não publicado.';end if;
 if nullif(current_setting('app.waiter_service_session_id',true),'') is not null and current_setting('app.waiter_service_session_id',true)<>'off' then
  begin v_session_id:=current_setting('app.waiter_service_session_id',true)::uuid;exception when others then raise exception 'Sessão de comanda inválida.';end;
  if not exists(select 1 from public.waiter_service_sessions s where s.id=v_session_id and s.store_id=new.store_id and s.status='open' and s.expires_at>now()) then raise exception 'Comanda avulsa encerrada ou inválida.';end if;
  new.fulfillment:='pickup';new.table_id:=null;new.table_number:=null;return new;
 end if;
 if current_setting('app.counter_sale',true)='on' then new.fulfillment:='pickup';new.table_id:=null;new.table_number:=null;return new;end if;
 if new.fulfillment='delivery' then
  if not exists(select 1 from public.stores where id=new.store_id and delivery_enabled=true) then raise exception 'Esta loja não recebe pedidos por delivery.';end if;new.table_id:=null;
 elsif new.fulfillment='pickup' then
  if not exists(select 1 from public.stores where id=new.store_id and pickup_enabled=true) then raise exception 'Esta loja não oferece retirada.';end if;new.table_id:=null;
 elsif new.fulfillment='table' then
  if new.table_number is null or coalesce(length(trim(new.table_number)),0)=0 or trim(new.table_number) ~ '[^0-9]' then raise exception 'Número de mesa inválido.';end if;
  v_table_number:=trim(new.table_number)::integer;
  if v_table_number<1 or v_table_number>20 then raise exception 'Mesa fora do limite cadastrado.';end if;
  if not exists(select 1 from public.stores where id=new.store_id and table_service_enabled=true) then raise exception 'Esta loja não aceita pedidos por mesa.';end if;
  select t.id,t.status,t.occupied_since into new.table_id,v_table_status,v_occupied_since from public.store_tables t where t.store_id=new.store_id and t.table_number=v_table_number and t.is_active for update;
  if new.table_id is null then raise exception 'Essa mesa não está cadastrada ou ativa.';end if;
  if v_table_status='available' then update public.store_tables set status='occupied' where id=new.table_id and status='available';if not found then raise exception 'Essa mesa acabou de ficar indisponível.';end if;
  elsif v_table_status='occupied' and v_occupied_since is not null then null;else raise exception 'Essa mesa não está em uma sessão aberta.';end if;
 else raise exception 'Modo de atendimento inválido.';end if;
 return new;
end;$$;

create or replace function public._create_waiter_service_session(p_store_id uuid,p_customer_name text,p_reference text,p_guest_id uuid,p_user_id uuid,p_waiter_name text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_now timestamptz:=now();v_cutoff timestamptz;v_session public.waiter_service_sessions%rowtype;
begin
 if (p_guest_id is null)=(p_user_id is null) then raise exception 'Acesso do garçom inválido.';end if;
 if length(trim(coalesce(p_customer_name,'')))<2 or length(trim(coalesce(p_customer_name,'')))>100 then raise exception 'Informe um nome válido para o cliente.';end if;
 v_cutoff:=((v_now at time zone 'America/Sao_Paulo')::date+time '18:00') at time zone 'America/Sao_Paulo';
 if v_now>=v_cutoff then raise exception 'Comandas avulsas podem ser abertas até as 18h.';end if;
 if not exists(select 1 from public.stores s where s.id=p_store_id and s.approval_status='approved' and s.is_published and s.table_service_enabled) then raise exception 'A loja não está habilitada para atendimento por garçom.';end if;
 insert into public.waiter_service_sessions(store_id,customer_name,location_reference,created_by_guest_waiter_id,created_by_user_id,created_by_name,expires_at)
 values(p_store_id,left(trim(p_customer_name),100),nullif(left(trim(coalesce(p_reference,'')),160),''),p_guest_id,p_user_id,left(trim(p_waiter_name),80),v_cutoff)
 returning * into v_session;
 return jsonb_build_object('id',v_session.id,'public_token',v_session.public_token,'customer_name',v_session.customer_name,'reference',v_session.location_reference,'status',v_session.status,'expires_at',v_session.expires_at,'created_by_name',v_session.created_by_name);
end;$$;

create or replace function public.waiter_guest_open_service_session(p_store_slug text,p_token text,p_customer_name text,p_reference text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and is_published and table_service_enabled;
 if not found then raise exception 'Loja não encontrada ou sem atendimento por garçom.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom removido ou inválido.';end if;
 return public._create_waiter_service_session(v_store.id,p_customer_name,p_reference,v_guest.id,null,v_guest.display_name);
end;$$;

create or replace function public.waiter_open_service_session(p_store_id uuid,p_customer_name text,p_reference text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_profile public.store_waiter_profiles%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.';end if;
 select p.* into v_profile from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if not found then raise exception 'Garçom não autorizado nesta loja.';end if;
 return public._create_waiter_service_session(p_store_id,p_customer_name,p_reference,null,auth.uid(),v_profile.display_name);
end;$$;

create or replace function public.waiter_guest_list_service_sessions(p_store_slug text,p_token text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and is_published and table_service_enabled;
 if not found then raise exception 'Loja não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom inválido ou revogado.';end if;
 update public.waiter_service_sessions set status='expired',closed_at=coalesce(closed_at,expires_at) where store_id=v_store.id and status='open' and expires_at<=now();
 return coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'public_token',s.public_token,'customer_name',s.customer_name,'reference',s.location_reference,'status',s.status,'expires_at',s.expires_at,'created_by_name',s.created_by_name,'order_count',(select count(*) from public.orders o where o.service_session_id=s.id and o.store_id=s.store_id and o.status<>'cancelled'),'unpaid_count',(select count(*) from public.orders o where o.service_session_id=s.id and o.store_id=s.store_id and o.status<>'cancelled' and o.payment_status<>'paid')) order by s.created_at desc) from public.waiter_service_sessions s where s.store_id=v_store.id and s.created_by_guest_waiter_id=v_guest.id and s.created_at::date=(now() at time zone 'America/Sao_Paulo')::date),'[]'::jsonb);
end;$$;

create or replace function public.waiter_list_service_sessions(p_store_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_profile public.store_waiter_profiles%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.';end if;
 select p.* into v_profile from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if not found then raise exception 'Garçom não autorizado nesta loja.';end if;
 update public.waiter_service_sessions set status='expired',closed_at=coalesce(closed_at,expires_at) where store_id=p_store_id and status='open' and expires_at<=now();
 return coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'public_token',s.public_token,'customer_name',s.customer_name,'reference',s.location_reference,'status',s.status,'expires_at',s.expires_at,'created_by_name',s.created_by_name,'order_count',(select count(*) from public.orders o where o.service_session_id=s.id and o.store_id=s.store_id and o.status<>'cancelled'),'unpaid_count',(select count(*) from public.orders o where o.service_session_id=s.id and o.store_id=s.store_id and o.status<>'cancelled' and o.payment_status<>'paid')) order by s.created_at desc) from public.waiter_service_sessions s where s.store_id=p_store_id and s.created_by_user_id=auth.uid() and s.created_at::date=(now() at time zone 'America/Sao_Paulo')::date),'[]'::jsonb);
end;$$;

create or replace function public.waiter_close_service_session(p_store_id uuid,p_session_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_profile public.store_waiter_profiles%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.';end if;
 select p.* into v_profile from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if not found then raise exception 'Garçom não autorizado nesta loja.';end if;
 update public.waiter_service_sessions set status='closed',closed_at=now(),closed_by_user_id=auth.uid() where id=p_session_id and store_id=p_store_id and created_by_user_id=auth.uid() and status='open';
 if not found then raise exception 'Comanda avulsa não está aberta ou não pertence a você.';end if;
 return true;
end;$$;

create or replace function public.waiter_guest_close_service_session(p_store_slug text,p_token text,p_session_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and is_published and table_service_enabled;
 if not found then raise exception 'Loja não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom inválido ou revogado.';end if;
 update public.waiter_service_sessions set status='closed',closed_at=now(),closed_by_guest_waiter_id=v_guest.id where id=p_session_id and store_id=v_store.id and created_by_guest_waiter_id=v_guest.id and status='open';
 if not found then raise exception 'Comanda avulsa não está aberta ou não pertence a você.';end if;
 return true;
end;$$;

create or replace function public.get_public_waiter_service_session(p_store_slug text,p_token uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_session public.waiter_service_sessions%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and is_published;
 if not found then return jsonb_build_object('active',false,'reason','Loja indisponível.');end if;
 select * into v_session from public.waiter_service_sessions where store_id=v_store.id and public_token=p_token;
 if not found then return jsonb_build_object('active',false,'reason','QR de comanda inválido.');end if;
 if v_session.status='open' and v_session.expires_at<=now() then update public.waiter_service_sessions set status='expired',closed_at=expires_at where id=v_session.id returning * into v_session;end if;
 if v_session.status<>'open' then return jsonb_build_object('active',false,'reason',case when v_session.status='expired' then 'Esta comanda encerrou às 18h.' else 'Esta comanda foi encerrada pelo garçom.' end);end if;
 return jsonb_build_object('active',true,'session_id',v_session.id,'customer_name',v_session.customer_name,'reference',v_session.location_reference,'store_name',v_store.name,'store_slug',v_store.slug,'expires_at',v_session.expires_at,'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'sale_type',p.sale_type,'weight_label',p.weight_label,'prep_station',p.prep_station) order by p.sort_order,p.name) from public.products p where p.store_id=v_store.id and p.is_available),'[]'::jsonb));
end;$$;

create or replace function public._create_waiter_service_order(p_store_id uuid,p_session_id uuid,p_items jsonb,p_payment_method text,p_notes text,p_guest_id uuid,p_user_id uuid,p_customer_name text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_session public.waiter_service_sessions%rowtype;v_store public.stores%rowtype;v_result jsonb;v_order_id uuid;
begin
 if (p_guest_id is null)=(p_user_id is null) then raise exception 'Acesso do garçom inválido.';end if;
 if p_payment_method not in ('pix','cash','card_machine') then raise exception 'Selecione Pix, dinheiro ou cartão na maquininha.';end if;
 select * into v_session from public.waiter_service_sessions where id=p_session_id and store_id=p_store_id for update;
 if not found then raise exception 'Comanda avulsa não encontrada.';end if;
 if v_session.status='open' and v_session.expires_at<=now() then update public.waiter_service_sessions set status='expired',closed_at=expires_at where id=v_session.id returning * into v_session;end if;
 if v_session.status<>'open' then raise exception 'Esta comanda encerrou; não recebe novos pedidos.';end if;
 if p_guest_id is not null and v_session.created_by_guest_waiter_id is distinct from p_guest_id then raise exception 'Esta comanda pertence a outro garçom.';end if;
 if p_user_id is not null and v_session.created_by_user_id is distinct from p_user_id then raise exception 'Esta comanda pertence a outro garçom.';end if;
 select * into v_store from public.stores where id=p_store_id and approval_status='approved' and is_published;
 if not found then raise exception 'Loja não disponível.';end if;
 perform set_config('app.sales_channel','waiter',true);
 perform set_config('app.waiter_service_session_id',v_session.id::text,true);
 v_result:=public.create_public_order(v_store.slug,v_session.customer_name,'00000000','pickup',null,v_session.location_reference,null,null,p_payment_method,left('Comanda avulsa • '||v_session.customer_name||case when nullif(trim(coalesce(v_session.location_reference,'')),'') is null then '' else ' • '||v_session.location_reference end||case when nullif(trim(coalesce(p_notes,'')),'') is null then '' else ' • '||trim(p_notes) end,500),p_items);
 perform set_config('app.waiter_service_session_id','off',true);
 v_order_id:=(v_result->>'order_id')::uuid;
 update public.orders set service_session_id=v_session.id,created_by_user_id=p_user_id,created_by_display_name=v_session.created_by_name,assigned_waiter_guest_id=p_guest_id,assigned_waiter_user_id=p_user_id,assigned_waiter_name=v_session.created_by_name,table_id=null,table_number=null,customer_name=v_session.customer_name,address_complement=v_session.location_reference,sales_channel='waiter',payment_status='pending',status='new' where id=v_order_id and store_id=p_store_id;
 if not found then raise exception 'Não foi possível vincular o pedido à comanda avulsa.';end if;
 return v_result||jsonb_build_object('service_session_id',v_session.id,'customer_name',v_session.customer_name,'reference',v_session.location_reference,'payment_status','pending');
end;$$;

create or replace function public.waiter_guest_create_service_order(p_store_slug text,p_token text,p_session_id uuid,p_items jsonb,p_payment_method text,p_notes text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and is_published and table_service_enabled;
 if not found then raise exception 'Loja não disponível.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link de garçom inválido ou revogado.';end if;
 return public._create_waiter_service_order(v_store.id,p_session_id,p_items,p_payment_method,p_notes,v_guest.id,null,null);
end;$$;

create or replace function public.waiter_create_service_order(p_store_id uuid,p_session_id uuid,p_items jsonb,p_payment_method text,p_notes text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.';end if;
 return public._create_waiter_service_order(p_store_id,p_session_id,p_items,p_payment_method,p_notes,null,auth.uid(),null);
end;$$;

create or replace function public.public_create_service_session_order(p_store_slug text,p_session_token uuid,p_items jsonb,p_payment_method text,p_notes text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_session public.waiter_service_sessions%rowtype;v_result jsonb;v_order_id uuid;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and is_published;
 if not found then raise exception 'Loja indisponível.';end if;
 select * into v_session from public.waiter_service_sessions where store_id=v_store.id and public_token=p_session_token for update;
 if not found then raise exception 'QR de comanda inválido.';end if;
 if v_session.status='open' and v_session.expires_at<=now() then update public.waiter_service_sessions set status='expired',closed_at=expires_at where id=v_session.id returning * into v_session;end if;
 if v_session.status<>'open' then raise exception 'Esta comanda encerrou e não recebe novos pedidos.';end if;
 if p_payment_method not in ('pix','cash','card_machine') then raise exception 'Selecione Pix, dinheiro ou cartão na maquininha.';end if;
 perform set_config('app.sales_channel','waiter',true);
 perform set_config('app.waiter_service_session_id',v_session.id::text,true);
 v_result:=public.create_public_order(v_store.slug,v_session.customer_name,'00000000','pickup',null,v_session.location_reference,null,null,p_payment_method,left('Pedido pelo QR da comanda • '||coalesce(v_session.location_reference,'' )||case when nullif(trim(coalesce(p_notes,'')),'') is null then '' else ' • '||trim(p_notes) end,500),p_items);
 perform set_config('app.waiter_service_session_id','off',true);
 v_order_id:=(v_result->>'order_id')::uuid;
 update public.orders set service_session_id=v_session.id,created_by_display_name='Cliente pelo QR da comanda',assigned_waiter_guest_id=v_session.created_by_guest_waiter_id,assigned_waiter_user_id=v_session.created_by_user_id,assigned_waiter_name=v_session.created_by_name,table_id=null,table_number=null,customer_name=v_session.customer_name,address_complement=v_session.location_reference,sales_channel='waiter',payment_status='pending',status='new' where id=v_order_id and store_id=v_store.id;
 if not found then raise exception 'Não foi possível vincular o pedido à comanda.';end if;
 return v_result||jsonb_build_object('service_session_id',v_session.id,'customer_name',v_session.customer_name,'reference',v_session.location_reference,'payment_status','pending');
end;$$;

create or replace function public.waiter_guest_service_session_orders(p_store_slug text,p_token text,p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and is_published and table_service_enabled;
 if not found then raise exception 'Loja não disponível.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom inválido ou revogado.';end if;
 if not exists(select 1 from public.waiter_service_sessions s where s.id=p_session_id and s.store_id=v_store.id and s.created_by_guest_waiter_id=v_guest.id) then raise exception 'Comanda avulsa não pertence a você.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'order_number',o.order_number,'created_at',o.created_at,'created_by',coalesce(o.created_by_display_name,'Cliente pelo QR'),'payment_status',o.payment_status,'payment_method',o.payment_method,'status',o.status,'total',o.total,'payer_name',o.service_payment_payer_name,'reported_amount',o.service_payment_reported_amount,'payment_note',o.service_payment_note,'items',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit'),'notes',i.notes,'service_status',i.service_status,'delivered_by_display_name',i.delivered_by_display_name,'delivered_at',i.delivered_at) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=v_store.id)) order by o.created_at desc) from public.orders o where o.store_id=v_store.id and o.service_session_id=p_session_id and o.status<>'cancelled'),'[]'::jsonb);
end;$$;

create or replace function public.waiter_service_session_orders(p_store_id uuid,p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_profile public.store_waiter_profiles%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.';end if;
 select p.* into v_profile from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if not found then raise exception 'Garçom não autorizado nesta loja.';end if;
 if not exists(select 1 from public.waiter_service_sessions s where s.id=p_session_id and s.store_id=p_store_id and s.created_by_user_id=auth.uid()) then raise exception 'Comanda avulsa não pertence a você.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'order_number',o.order_number,'created_at',o.created_at,'created_by',coalesce(o.created_by_display_name,'Cliente pelo QR'),'payment_status',o.payment_status,'payment_method',o.payment_method,'status',o.status,'total',o.total,'payer_name',o.service_payment_payer_name,'reported_amount',o.service_payment_reported_amount,'payment_note',o.service_payment_note,'items',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit'),'notes',i.notes,'service_status',i.service_status,'delivered_by_display_name',i.delivered_by_display_name,'delivered_at',i.delivered_at) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=p_store_id)) order by o.created_at desc) from public.orders o where o.store_id=p_store_id and o.service_session_id=p_session_id and o.status<>'cancelled'),'[]'::jsonb);
end;$$;

create or replace function public.waiter_report_service_order_payment(p_store_id uuid,p_order_id uuid,p_payer_name text,p_amount numeric,p_note text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_profile public.store_waiter_profiles%rowtype;v_order public.orders%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.';end if;
 select p.* into v_profile from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and p.active where p.store_id=p_store_id and p.user_id=auth.uid() and m.role='waiter';
 if not found then raise exception 'Garçom não autorizado nesta loja.';end if;
 select * into v_order from public.orders where id=p_order_id and store_id=p_store_id and service_session_id is not null for update;
 if not found or not exists(select 1 from public.waiter_service_sessions s where s.id=v_order.service_session_id and s.created_by_user_id=auth.uid()) then raise exception 'Pedido avulso não pertence a você.';end if;
 if v_order.payment_status='paid' or v_order.status in ('cancelled','delivered') then raise exception 'Este pedido não pode receber aviso de pagamento.';end if;
 if length(trim(coalesce(p_payer_name,'')))<2 or length(trim(coalesce(p_payer_name,'')))>100 then raise exception 'Informe o nome que aparece no comprovante.';end if;
 if p_amount is null or p_amount<=0 then raise exception 'Informe o valor recebido.';end if;
 update public.orders set service_payment_payer_name=left(trim(p_payer_name),100),service_payment_reported_amount=round(p_amount,2),service_payment_note=nullif(left(trim(coalesce(p_note,'')),300),''),service_payment_reported_at=now(),service_payment_reported_by_user_id=auth.uid(),service_payment_reported_by_guest_waiter_id=null,updated_at=now() where id=p_order_id;
 return jsonb_build_object('reported',true,'order_number',v_order.order_number,'amount',round(p_amount,2));
end;$$;

create or replace function public.waiter_guest_report_service_order_payment(p_store_slug text,p_token text,p_order_id uuid,p_payer_name text,p_amount numeric,p_note text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_order public.orders%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and is_published and table_service_enabled;
 if not found then raise exception 'Loja não disponível.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom inválido ou revogado.';end if;
 select * into v_order from public.orders where id=p_order_id and store_id=v_store.id and service_session_id is not null for update;
 if not found or not exists(select 1 from public.waiter_service_sessions s where s.id=v_order.service_session_id and s.created_by_guest_waiter_id=v_guest.id) then raise exception 'Pedido avulso não pertence a você.';end if;
 if v_order.payment_status='paid' or v_order.status in ('cancelled','delivered') then raise exception 'Este pedido não pode receber aviso de pagamento.';end if;
 if length(trim(coalesce(p_payer_name,'')))<2 or length(trim(coalesce(p_payer_name,'')))>100 then raise exception 'Informe o nome que aparece no comprovante.';end if;
 if p_amount is null or p_amount<=0 then raise exception 'Informe o valor recebido.';end if;
 update public.orders set service_payment_payer_name=left(trim(p_payer_name),100),service_payment_reported_amount=round(p_amount,2),service_payment_note=nullif(left(trim(coalesce(p_note,'')),300),''),service_payment_reported_at=now(),service_payment_reported_by_guest_waiter_id=v_guest.id,service_payment_reported_by_user_id=null,updated_at=now() where id=p_order_id;
 return jsonb_build_object('reported',true,'order_number',v_order.order_number,'amount',round(p_amount,2));
end;$$;

create or replace function public.confirm_service_session_order_payment(p_order_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_order public.orders%rowtype;
begin
 select * into v_order from public.orders where id=p_order_id for update;
 if not found or auth.uid() is null or not public.is_store_admin(v_order.store_id) then raise exception 'Somente o ADM pode confirmar este pagamento.';end if;
 if v_order.service_session_id is null then raise exception 'Pedido não pertence a uma comanda avulsa.';end if;
 if v_order.payment_status='paid' then return jsonb_build_object('paid',true,'already_paid',true);end if;
 if v_order.status='cancelled' or v_order.service_payment_reported_at is null or v_order.service_payment_payer_name is null or v_order.service_payment_reported_amount is null then raise exception 'Confira o aviso de pagamento antes de confirmar.';end if;
 if round(v_order.service_payment_reported_amount,2)<>round(v_order.total,2) then raise exception 'Valor informado (%) diferente do pedido (%). Confira com o garçom.',v_order.service_payment_reported_amount,v_order.total;end if;
 update public.orders set payment_status='paid',status='confirmed',service_payment_confirmed_at=now(),service_payment_confirmed_by=auth.uid(),updated_at=now() where id=p_order_id;
 return jsonb_build_object('paid',true,'released_to_prep',true,'order_number',v_order.order_number,'amount',v_order.total);
end;$$;

create or replace function public.update_order_status(p_order_id uuid,p_status text,p_eta_minutes integer default null)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_order public.orders%rowtype;
begin
 if auth.uid() is null then raise exception 'É necessário entrar no painel.';end if;
 if p_status is null or p_status not in ('new','confirmed','preparing','ready','out_for_delivery','delivered','cancelled') then raise exception 'Status inválido.';end if;
 if p_eta_minutes is not null and (p_eta_minutes<0 or p_eta_minutes>360) then raise exception 'Previsão inválida.';end if;
 select * into v_order from public.orders where id=p_order_id for update;
 if not found or not exists(select 1 from public.store_members m where m.store_id=v_order.store_id and m.user_id=auth.uid() and m.role in ('owner','admin','kitchen')) then raise exception 'Pedido não encontrado ou sem permissão.';end if;
 if v_order.service_session_id is not null and p_status in ('confirmed','preparing','ready','out_for_delivery','delivered') and v_order.payment_status<>'paid' then raise exception 'Aguarde o ADM confirmar o pagamento antes de liberar este pedido para preparo.';end if;
 if v_order.service_session_id is not null and p_status='new' and v_order.payment_status='paid' then raise exception 'Pedido avulso pago já liberado não pode voltar para novo.';end if;
 if v_order.service_session_id is not null and p_status='delivered' then raise exception 'A entrega da comanda avulsa deve ser confirmada pelo garçom responsável.';end if;
 update public.orders set status=p_status,eta_minutes=p_eta_minutes,updated_at=now() where id=p_order_id;
 return true;
end;$$;

create or replace function public.update_order_payment_status(p_order_id uuid,p_payment_status text)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_order public.orders%rowtype;
begin
 if auth.uid() is null then raise exception 'É necessário entrar no painel.';end if;
 if p_payment_status not in ('paid','failed','refunded') then raise exception 'Status de pagamento inválido.';end if;
 select * into v_order from public.orders where id=p_order_id for update;
 if not found or not exists(select 1 from public.store_members m where m.store_id=v_order.store_id and m.user_id=auth.uid() and m.role in ('owner','admin','cashier')) then raise exception 'Pedido não encontrado ou sem permissão.';end if;
 if v_order.service_session_id is not null and p_payment_status='paid' then raise exception 'Para liberar comanda avulsa, confira o pagador e use a confirmação própria do ADM.';end if;
 update public.orders set payment_status=p_payment_status,updated_at=now() where id=p_order_id;
 return true;
end;$$;

create or replace function public.waiter_guest_assigned_ready_orders(p_store_slug text,p_token text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja sem atendimento por mesa ou não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Este link foi removido ou é inválido.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'order_number',o.order_number,'table_number',o.table_number,'service_session_id',o.service_session_id,'reference',case when o.service_session_id is not null then coalesce(s.location_reference,'Comanda avulsa') else null end,'status',o.status,'created_at',o.created_at,'customer_name',o.customer_name,'total',o.total,'payment_status',o.payment_status,'assigned_waiter_name',o.assigned_waiter_name,'available_to_all',o.waiter_pool_released_at is not null and o.assigned_waiter_guest_id is null and o.assigned_waiter_user_id is null,'picked_up_at',o.waiter_picked_up_at,'picked_up_by_name',o.waiter_picked_up_by_name,'items',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit')) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=v_store.id)) order by o.created_at desc) from public.orders o left join public.waiter_service_sessions s on s.id=o.service_session_id where o.store_id=v_store.id and o.status='ready' and o.waiter_handed_off_at is null and ((o.assigned_waiter_guest_id=v_guest.id) or (o.waiter_pool_released_at is not null and o.assigned_waiter_guest_id is null and o.assigned_waiter_user_id is null)) and (o.fulfillment='table' or o.service_session_id is not null)),'[]'::jsonb);
end;$$;

create or replace function public.waiter_assigned_ready_orders(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_name text;
begin
 if auth.uid() is null then raise exception 'Entre para consultar pedidos liberados.';end if;
 select p.display_name into v_name from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if v_name is null then raise exception 'Acesso de garçom não autorizado nesta loja.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'order_number',o.order_number,'table_number',o.table_number,'service_session_id',o.service_session_id,'reference',case when o.service_session_id is not null then coalesce(s.location_reference,'Comanda avulsa') else null end,'status',o.status,'created_at',o.created_at,'customer_name',o.customer_name,'total',o.total,'payment_status',o.payment_status,'assigned_waiter_name',o.assigned_waiter_name,'available_to_all',o.waiter_pool_released_at is not null and o.assigned_waiter_guest_id is null and o.assigned_waiter_user_id is null,'picked_up_at',o.waiter_picked_up_at,'picked_up_by_name',o.waiter_picked_up_by_name,'items',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit')) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=p_store_id)) order by o.created_at desc) from public.orders o left join public.waiter_service_sessions s on s.id=o.service_session_id where o.store_id=p_store_id and o.status='ready' and o.waiter_handed_off_at is null and ((o.assigned_waiter_user_id=auth.uid()) or (o.waiter_pool_released_at is not null and o.assigned_waiter_guest_id is null and o.assigned_waiter_user_id is null)) and (o.fulfillment='table' or o.service_session_id is not null)),'[]'::jsonb);
end;$$;

revoke all on function public._create_waiter_service_session(uuid,text,text,uuid,uuid,text) from public,anon,authenticated;
grant execute on function public._create_waiter_service_session(uuid,text,text,uuid,uuid,text) to service_role;
revoke all on function public._create_waiter_service_order(uuid,uuid,jsonb,text,text,uuid,uuid,text) from public,anon,authenticated;
grant execute on function public._create_waiter_service_order(uuid,uuid,jsonb,text,text,uuid,uuid,text) to service_role;
revoke all on function public.waiter_guest_open_service_session(text,text,text,text) from public;
grant execute on function public.waiter_guest_open_service_session(text,text,text,text) to anon,authenticated,service_role;
revoke all on function public.waiter_open_service_session(uuid,text,text) from public,anon;
grant execute on function public.waiter_open_service_session(uuid,text,text) to authenticated,service_role;
revoke all on function public.waiter_guest_list_service_sessions(text,text) from public;
grant execute on function public.waiter_guest_list_service_sessions(text,text) to anon,authenticated,service_role;
revoke all on function public.waiter_list_service_sessions(uuid) from public,anon;
grant execute on function public.waiter_list_service_sessions(uuid) to authenticated,service_role;
revoke all on function public.waiter_close_service_session(uuid,uuid) from public,anon;
grant execute on function public.waiter_close_service_session(uuid,uuid) to authenticated,service_role;
revoke all on function public.waiter_guest_close_service_session(text,text,uuid) from public;
grant execute on function public.waiter_guest_close_service_session(text,text,uuid) to anon,authenticated,service_role;
revoke all on function public.get_public_waiter_service_session(text,uuid) from public;
grant execute on function public.get_public_waiter_service_session(text,uuid) to anon,authenticated,service_role;
revoke all on function public.waiter_guest_create_service_order(text,text,uuid,jsonb,text,text) from public;
grant execute on function public.waiter_guest_create_service_order(text,text,uuid,jsonb,text,text) to anon,authenticated,service_role;
revoke all on function public.waiter_create_service_order(uuid,uuid,jsonb,text,text) from public,anon;
grant execute on function public.waiter_create_service_order(uuid,uuid,jsonb,text,text) to authenticated,service_role;
revoke all on function public.public_create_service_session_order(text,uuid,jsonb,text,text) from public;
grant execute on function public.public_create_service_session_order(text,uuid,jsonb,text,text) to anon,authenticated,service_role;
revoke all on function public.waiter_guest_service_session_orders(text,text,uuid) from public;
grant execute on function public.waiter_guest_service_session_orders(text,text,uuid) to anon,authenticated,service_role;
revoke all on function public.waiter_service_session_orders(uuid,uuid) from public,anon;
grant execute on function public.waiter_service_session_orders(uuid,uuid) to authenticated,service_role;
revoke all on function public.waiter_report_service_order_payment(uuid,uuid,text,numeric,text) from public,anon;
grant execute on function public.waiter_report_service_order_payment(uuid,uuid,text,numeric,text) to authenticated,service_role;
revoke all on function public.waiter_guest_report_service_order_payment(text,text,uuid,text,numeric,text) from public;
grant execute on function public.waiter_guest_report_service_order_payment(text,text,uuid,text,numeric,text) to anon,authenticated,service_role;
revoke all on function public.confirm_service_session_order_payment(uuid) from public,anon;
grant execute on function public.confirm_service_session_order_payment(uuid) to authenticated,service_role;
revoke all on function public.update_order_status(uuid,text,integer) from public,anon;
grant execute on function public.update_order_status(uuid,text,integer) to authenticated,service_role;
revoke all on function public.update_order_payment_status(uuid,text) from public,anon;
grant execute on function public.update_order_payment_status(uuid,text) to authenticated,service_role;
revoke all on function public.waiter_guest_assigned_ready_orders(text,text) from public;
grant execute on function public.waiter_guest_assigned_ready_orders(text,text) to anon,authenticated,service_role;
revoke all on function public.waiter_assigned_ready_orders(uuid) from public,anon;
grant execute on function public.waiter_assigned_ready_orders(uuid) to authenticated,service_role;

create or replace function public.waiter_guest_service_pickup_ready_order(p_store_slug text,p_token text,p_order_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_order public.orders%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and is_published and table_service_enabled;
 if not found then raise exception 'Loja não disponível.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom inválido ou revogado.';end if;
 select * into v_order from public.orders where id=p_order_id and store_id=v_store.id and service_session_id is not null for update;
 if not found or v_order.assigned_waiter_guest_id is distinct from v_guest.id then raise exception 'Este pedido não está atribuído a você.';end if;
 if v_order.status<>'ready' or v_order.payment_status<>'paid' then raise exception 'O pedido precisa estar pago e pronto antes da retirada.';end if;
 if v_order.waiter_picked_up_at is not null then return jsonb_build_object('picked_up',true,'already_picked_up',true);end if;
 update public.orders set waiter_picked_up_at=now(),waiter_picked_up_by_guest_id=v_guest.id,waiter_picked_up_by_name=v_guest.display_name,updated_at=now() where id=p_order_id;
 return jsonb_build_object('picked_up',true,'already_picked_up',false,'waiter_name',v_guest.display_name);
end;$$;
create or replace function public.waiter_guest_service_handoff_ready_order(p_store_slug text,p_token text,p_order_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_order public.orders%rowtype;v_item public.order_items%rowtype;v_count integer:=0;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and is_published and table_service_enabled;
 if not found then raise exception 'Loja não disponível.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom inválido ou revogado.';end if;
 select * into v_order from public.orders where id=p_order_id and store_id=v_store.id and service_session_id is not null for update;
 if not found or v_order.assigned_waiter_guest_id is distinct from v_guest.id then raise exception 'Este pedido não está atribuído a você.';end if;
 if v_order.status='delivered' then return jsonb_build_object('delivered',true,'already_delivered',true);end if;
 if v_order.status<>'ready' or v_order.payment_status<>'paid' or v_order.waiter_picked_up_at is null then raise exception 'Confirme a retirada de um pedido pago e pronto antes de marcar a entrega.';end if;
 for v_item in select * from public.order_items where order_id=p_order_id and store_id=v_store.id and service_status<>'delivered' for update loop
  update public.order_items set service_status='delivered',delivered_by_display_name=v_guest.display_name,delivered_at=now() where id=v_item.id;
  insert into public.order_item_delivery_audit(store_id,order_id,order_item_id,action,actor_user_id,guest_waiter_id,actor_display_name) values(v_store.id,p_order_id,v_item.id,'delivered',null,v_guest.id,v_guest.display_name);
  v_count:=v_count+1;
 end loop;
 update public.orders set status='delivered',waiter_handed_off_at=now(),waiter_handed_off_by_guest_id=v_guest.id,waiter_handed_off_by_name=v_guest.display_name,updated_at=now() where id=p_order_id;
 return jsonb_build_object('delivered',true,'already_delivered',false,'items_marked',v_count);
end;$$;
create or replace function public.waiter_service_pickup_ready_order(p_store_id uuid,p_order_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_profile public.store_waiter_profiles%rowtype;v_order public.orders%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.';end if;
 select p.* into v_profile from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if not found then raise exception 'Garçom não autorizado nesta loja.';end if;
 select * into v_order from public.orders where id=p_order_id and store_id=p_store_id and service_session_id is not null for update;
 if not found or v_order.assigned_waiter_user_id is distinct from auth.uid() then raise exception 'Este pedido não está atribuído a você.';end if;
 if v_order.status<>'ready' or v_order.payment_status<>'paid' then raise exception 'O pedido precisa estar pago e pronto antes da retirada.';end if;
 if v_order.waiter_picked_up_at is not null then return jsonb_build_object('picked_up',true,'already_picked_up',true);end if;
 update public.orders set waiter_picked_up_at=now(),waiter_picked_up_by_user_id=auth.uid(),waiter_picked_up_by_name=v_profile.display_name,updated_at=now() where id=p_order_id;
 return jsonb_build_object('picked_up',true,'already_picked_up',false,'waiter_name',v_profile.display_name);
end;$$;
create or replace function public.waiter_service_handoff_ready_order(p_store_id uuid,p_order_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_profile public.store_waiter_profiles%rowtype;v_order public.orders%rowtype;v_item public.order_items%rowtype;v_count integer:=0;
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.';end if;
 select p.* into v_profile from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if not found then raise exception 'Garçom não autorizado nesta loja.';end if;
 select * into v_order from public.orders where id=p_order_id and store_id=p_store_id and service_session_id is not null for update;
 if not found or v_order.assigned_waiter_user_id is distinct from auth.uid() then raise exception 'Este pedido não está atribuído a você.';end if;
 if v_order.status='delivered' then return jsonb_build_object('delivered',true,'already_delivered',true);end if;
 if v_order.status<>'ready' or v_order.payment_status<>'paid' or v_order.waiter_picked_up_at is null then raise exception 'Confirme a retirada de um pedido pago e pronto antes de marcar a entrega.';end if;
 for v_item in select * from public.order_items where order_id=p_order_id and store_id=p_store_id and service_status<>'delivered' for update loop
  update public.order_items set service_status='delivered',delivered_by=auth.uid(),delivered_by_display_name=v_profile.display_name,delivered_at=now() where id=v_item.id;
  insert into public.order_item_delivery_audit(store_id,order_id,order_item_id,action,actor_user_id,actor_display_name) values(p_store_id,p_order_id,v_item.id,'delivered',auth.uid(),v_profile.display_name);
  v_count:=v_count+1;
 end loop;
 update public.orders set status='delivered',waiter_handed_off_at=now(),waiter_handed_off_by_user_id=auth.uid(),waiter_handed_off_by_name=v_profile.display_name,updated_at=now() where id=p_order_id;
 return jsonb_build_object('delivered',true,'already_delivered',false,'items_marked',v_count);
end;$$;
revoke all on function public.waiter_guest_service_pickup_ready_order(text,text,uuid) from public;
grant execute on function public.waiter_guest_service_pickup_ready_order(text,text,uuid) to anon,authenticated,service_role;
revoke all on function public.waiter_guest_service_handoff_ready_order(text,text,uuid) from public;
grant execute on function public.waiter_guest_service_handoff_ready_order(text,text,uuid) to anon,authenticated,service_role;
revoke all on function public.waiter_service_pickup_ready_order(uuid,uuid) from public,anon;
grant execute on function public.waiter_service_pickup_ready_order(uuid,uuid) to authenticated,service_role;
revoke all on function public.waiter_service_handoff_ready_order(uuid,uuid) from public,anon;
grant execute on function public.waiter_service_handoff_ready_order(uuid,uuid) to authenticated,service_role;
