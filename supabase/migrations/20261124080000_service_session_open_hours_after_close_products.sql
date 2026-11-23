alter table public.products add column if not exists available_when_closed boolean not null default false;

create or replace function public._create_waiter_service_session(p_store_id uuid,p_customer_name text,p_reference text,p_guest_id uuid,p_user_id uuid,p_waiter_name text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_session public.waiter_service_sessions%rowtype;v_store public.stores%rowtype;v_expiry timestamptz;
begin
 if (p_guest_id is null)=(p_user_id is null) then raise exception 'Acesso do garçom inválido.';end if;
 if length(trim(coalesce(p_customer_name,'')))<2 or length(trim(coalesce(p_customer_name,'')))>100 then raise exception 'Informe um nome válido para o cliente.';end if;
 select * into v_store from public.stores s where s.id=p_store_id and s.approval_status='approved' and s.is_published and s.table_service_enabled for share;
 if not found then raise exception 'A loja não está habilitada para atendimento por garçom.';end if;
 if not v_store.is_open then raise exception 'A loja está fechada. Não é possível abrir uma nova comanda; abra enquanto estiver atendendo.';end if;
 v_expiry:=(((now() at time zone 'America/Sao_Paulo')::date+1)::timestamp at time zone 'America/Sao_Paulo');
 insert into public.waiter_service_sessions(store_id,customer_name,location_reference,created_by_guest_waiter_id,created_by_user_id,created_by_name,expires_at)
 values(p_store_id,left(trim(p_customer_name),100),nullif(left(trim(coalesce(p_reference,'')),160),''),p_guest_id,p_user_id,left(trim(p_waiter_name),80),v_expiry)
 returning * into v_session;
 return jsonb_build_object('id',v_session.id,'public_token',v_session.public_token,'customer_name',v_session.customer_name,'reference',v_session.location_reference,'status',v_session.status,'expires_at',v_session.expires_at,'created_by_name',v_session.created_by_name);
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
 if not v_store.is_open and exists(select 1 from jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) x join public.products p on p.id=(x->>'product_id')::uuid and p.store_id=v_store.id and not p.available_when_closed) then raise exception 'A loja fechou a cozinha. Só itens liberados para venda após o fechamento podem ser pedidos.';end if;
 perform set_config('app.sales_channel','waiter',true);
 perform set_config('app.waiter_service_session_id',v_session.id::text,true);
 v_result:=public.create_public_order(v_store.slug,v_session.customer_name,'00000000','pickup',null,v_session.location_reference,null,null,p_payment_method,left('Comanda avulsa • '||v_session.customer_name||case when nullif(trim(coalesce(v_session.location_reference,'')),'') is null then '' else ' • '||v_session.location_reference end||case when nullif(trim(coalesce(p_notes,'')),'') is null then '' else ' • '||trim(p_notes) end,500),p_items);
 perform set_config('app.waiter_service_session_id','off',true);
 v_order_id:=(v_result->>'order_id')::uuid;
 update public.orders set service_session_id=v_session.id,created_by_user_id=p_user_id,created_by_display_name=v_session.created_by_name,assigned_waiter_guest_id=p_guest_id,assigned_waiter_user_id=p_user_id,assigned_waiter_name=v_session.created_by_name,table_id=null,table_number=null,customer_name=v_session.customer_name,address_complement=v_session.location_reference,sales_channel='waiter',payment_status='pending',status='new' where id=v_order_id and store_id=p_store_id;
 if not found then raise exception 'Não foi possível vincular o pedido à comanda avulsa.';end if;
 return v_result||jsonb_build_object('service_session_id',v_session.id,'customer_name',v_session.customer_name,'reference',v_session.location_reference,'payment_status','pending');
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
 if not v_store.is_open and exists(select 1 from jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) x join public.products p on p.id=(x->>'product_id')::uuid and p.store_id=v_store.id and not p.available_when_closed) then raise exception 'A loja fechou a cozinha. Só itens liberados para venda após o fechamento podem ser pedidos.';end if;
 perform set_config('app.sales_channel','waiter',true);
 perform set_config('app.waiter_service_session_id',v_session.id::text,true);
 v_result:=public.create_public_order(v_store.slug,v_session.customer_name,'00000000','pickup',null,v_session.location_reference,null,null,p_payment_method,left('Pedido pelo QR da comanda • '||coalesce(v_session.location_reference,'' )||case when nullif(trim(coalesce(p_notes,'')),'') is null then '' else ' • '||trim(p_notes) end,500),p_items);
 perform set_config('app.waiter_service_session_id','off',true);
 v_order_id:=(v_result->>'order_id')::uuid;
 update public.orders set service_session_id=v_session.id,created_by_display_name='Cliente pelo QR da comanda',assigned_waiter_guest_id=v_session.created_by_guest_waiter_id,assigned_waiter_user_id=v_session.created_by_user_id,assigned_waiter_name=v_session.created_by_name,table_id=null,table_number=null,customer_name=v_session.customer_name,address_complement=v_session.location_reference,sales_channel='waiter',payment_status='pending',status='new' where id=v_order_id and store_id=v_store.id;
 if not found then raise exception 'Não foi possível vincular o pedido à comanda.';end if;
 return v_result||jsonb_build_object('service_session_id',v_session.id,'customer_name',v_session.customer_name,'reference',v_session.location_reference,'payment_status','pending');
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
 if v_session.status<>'open' then return jsonb_build_object('active',false,'reason',case when v_session.status='expired' then 'Esta comanda encerrou no fim do dia.' else 'Esta comanda foi encerrada pelo garçom.' end);end if;
 return jsonb_build_object('active',true,'session_id',v_session.id,'customer_name',v_session.customer_name,'reference',v_session.location_reference,'store_name',v_store.name,'store_slug',v_store.slug,'expires_at',v_session.expires_at,'store_open',v_store.is_open,'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'sale_type',p.sale_type,'weight_label',p.weight_label,'prep_station',p.prep_station,'available_when_closed',p.available_when_closed,'category_id',p.category_id,'description',p.description,'image_path',p.image_path) order by p.sort_order,p.name) from public.products p where p.store_id=v_store.id and p.is_available and (v_store.is_open or p.available_when_closed)),'[]'::jsonb));
end;$$;


create or replace function public.reject_orders_when_store_closed()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_open boolean;v_published boolean;v_session_id uuid;
begin
 select is_open,is_published into v_open,v_published from public.stores where id=new.store_id;
 if v_published is distinct from true then raise exception 'A loja está fechada e não está recebendo pedidos.';end if;
 if v_open is distinct from true then
  begin v_session_id:=nullif(current_setting('app.waiter_service_session_id',true),'off')::uuid;exception when others then v_session_id:=null;end;
  if v_session_id is null or not exists(select 1 from public.waiter_service_sessions s where s.id=v_session_id and s.store_id=new.store_id and s.status='open' and s.expires_at>now()) then raise exception 'A loja está fechada e não está recebendo pedidos.';end if;
 end if;
 return new;
end;$$;
