create table if not exists public.table_bill_payments (
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id) on delete cascade,
 table_id uuid not null,
 order_ids uuid[] not null,
 amount numeric(10,2) not null check(amount>0),
 payment_method text not null check(payment_method in ('pix','cash','card_machine')),
 status text not null default 'pending' check(status in ('pending','paid','failed','cancelled','refunded')),
 payer_email text,
 payment_source text not null default 'manual' check(payment_source in ('manual','mercado_pago')),
 provider_payment_id text unique,
 idempotency_key uuid not null unique default gen_random_uuid(),
 pix_status text,
 qr_code text,
 qr_code_base64 text,
 ticket_url text,
 expires_at timestamptz,
 created_by_guest_waiter_id uuid references public.store_guest_waiters(id) on delete set null,
 created_by_user_id uuid references auth.users(id) on delete set null,
 created_by_name text not null,
 paid_by_user_id uuid references auth.users(id) on delete set null,
 paid_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 foreign key(store_id,table_id) references public.store_tables(store_id,id) on delete restrict,
 check ((created_by_guest_waiter_id is null)::integer+(created_by_user_id is null)::integer=1)
);
alter table public.table_bill_payments enable row level security;
revoke all on public.table_bill_payments from public,anon,authenticated;
grant select,insert,update on public.table_bill_payments to service_role;
grant select on public.table_bill_payments to anon,authenticated;
create unique index if not exists table_bill_payments_one_pending_per_table on public.table_bill_payments(store_id,table_id) where status='pending';

create or replace function public._create_waiter_table_bill(p_store_id uuid,p_table_id uuid,p_method text,p_email text,p_guest_id uuid,p_user_id uuid,p_waiter_name text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_table public.store_tables%rowtype;v_ids uuid[];v_amount numeric;v_count integer;v_bill public.table_bill_payments%rowtype;v_mp boolean;
begin
 if p_method not in ('pix','cash','card_machine') then raise exception 'Escolha Pix, dinheiro ou cartão na maquininha.';end if;
 if (p_guest_id is null)=(p_user_id is null) then raise exception 'Acesso de garçom inválido.';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_store_id::text||':'||p_table_id::text,731));
 select * into v_table from public.store_tables where id=p_table_id and store_id=p_store_id and is_active and status='occupied' for update;
 if not found then raise exception 'A mesa não está aberta.';end if;
 if exists(select 1 from public.table_bill_payments b where b.store_id=p_store_id and b.table_id=p_table_id and b.status='pending') then raise exception 'Já existe uma comanda aguardando pagamento nesta mesa. Aguarde a confirmação do ADM.';end if;
 select coalesce(array_agg(o.id order by o.created_at,o.id),'{}'::uuid[]),coalesce(sum(o.total),0),count(*)
 into v_ids,v_amount,v_count from public.orders o where o.store_id=p_store_id and o.table_id=p_table_id and o.status<>'cancelled' and o.payment_status<>'paid';
 if v_count=0 or v_amount<=0 then raise exception 'Não há pedidos pendentes para fechar nesta mesa.';end if;
 select exists(select 1 from public.store_payment_credentials c where c.store_id=p_store_id and c.provider='mercado_pago' and c.verified_at is not null and c.access_token is not null) into v_mp;
 if p_method='pix' and v_mp and (p_email is null or length(trim(p_email))<5 or position('@' in trim(p_email))<2 or position('.' in split_part(trim(p_email),'@',2))=0 or length(trim(p_email))>254) then raise exception 'Informe um e-mail válido do pagador para gerar o QR Pix.';end if;
 insert into public.table_bill_payments(store_id,table_id,order_ids,amount,payment_method,status,payer_email,payment_source,created_by_guest_waiter_id,created_by_user_id,created_by_name,pix_status)
 values(p_store_id,p_table_id,v_ids,v_amount,p_method,'pending',case when p_method='pix' and v_mp then lower(trim(p_email)) else null end,case when p_method='pix' and v_mp then 'mercado_pago' else 'manual' end,p_guest_id,p_user_id,left(trim(p_waiter_name),80),case when p_method='pix' and v_mp then 'creating' else null end)
 returning * into v_bill;
 return jsonb_build_object('bill_id',v_bill.id,'amount',v_bill.amount,'order_count',v_count,'payment_method',v_bill.payment_method,'payment_source',v_bill.payment_source,'pix_qr_enabled',v_mp and p_method='pix','created_by_name',v_bill.created_by_name);
end;$$;
revoke all on function public._create_waiter_table_bill(uuid,uuid,text,text,uuid,uuid,text) from public,anon,authenticated;
grant execute on function public._create_waiter_table_bill(uuid,uuid,text,text,uuid,uuid,text) to service_role;

create or replace function public.waiter_guest_create_table_bill(p_store_slug text,p_token text,p_table_id uuid,p_payment_method text,p_payer_email text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja sem atendimento por mesa.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Este link do garçom foi removido ou é inválido.';end if;
 return public._create_waiter_table_bill(v_store.id,p_table_id,p_payment_method,p_payer_email,v_guest.id,null,v_guest.display_name);
end;$$;
revoke all on function public.waiter_guest_create_table_bill(text,text,uuid,text,text) from public;
grant execute on function public.waiter_guest_create_table_bill(text,text,uuid,text,text) to anon,authenticated,service_role;

create or replace function public.waiter_create_table_bill(p_store_id uuid,p_table_id uuid,p_payment_method text,p_payer_email text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_profile public.store_waiter_profiles%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre para fechar a comanda.';end if;
 select p.* into v_profile from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if not found then raise exception 'Acesso de garçom não autorizado.';end if;
 return public._create_waiter_table_bill(p_store_id,p_table_id,p_payment_method,p_payer_email,null,auth.uid(),v_profile.display_name);
end;$$;
revoke all on function public.waiter_create_table_bill(uuid,uuid,text,text) from public,anon;
grant execute on function public.waiter_create_table_bill(uuid,uuid,text,text) to authenticated,service_role;

create or replace function public.get_pending_table_bills(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Somente o responsável da loja pode conferir comandas.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'table_id',b.table_id,'table_number',t.table_number,'amount',b.amount,'payment_method',b.payment_method,'status',b.status,'payment_source',b.payment_source,'pix_status',b.pix_status,'created_by_name',b.created_by_name,'created_at',b.created_at,'order_count',cardinality(b.order_ids),'order_ids',to_jsonb(b.order_ids),'order_numbers',(select jsonb_agg(o.order_number order by o.created_at) from public.orders o where o.id=any(b.order_ids) and o.store_id=b.store_id),'qr_code',b.qr_code,'qr_code_base64',b.qr_code_base64,'ticket_url',b.ticket_url,'expires_at',b.expires_at) order by b.created_at) from public.table_bill_payments b join public.store_tables t on t.id=b.table_id and t.store_id=b.store_id where b.store_id=p_store_id and b.status='pending'),'[]'::jsonb);
end;$$;
revoke all on function public.get_pending_table_bills(uuid) from public,anon;
grant execute on function public.get_pending_table_bills(uuid) to authenticated,service_role;

create or replace function public.confirm_table_bill_manual_payment(p_bill_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_bill public.table_bill_payments%rowtype;v_changed integer;
begin
 select * into v_bill from public.table_bill_payments where id=p_bill_id for update;
 if not found or auth.uid() is null or not public.is_store_admin(v_bill.store_id) then raise exception 'Comanda não encontrada ou sem permissão.';end if;
 if v_bill.status='paid' then return jsonb_build_object('paid',true,'already_paid',true);end if;
 if v_bill.status<>'pending' then raise exception 'Esta comanda não está aguardando confirmação.';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_bill.store_id::text||':'||v_bill.table_id::text,731));
 update public.orders set payment_status='paid',payment_method=v_bill.payment_method,updated_at=now() where store_id=v_bill.store_id and id=any(v_bill.order_ids) and status<>'cancelled' and payment_status<>'paid';
 get diagnostics v_changed=row_count;
 if v_changed<>cardinality(v_bill.order_ids) then raise exception 'Os pedidos da comanda mudaram. Atualize antes de confirmar o pagamento.';end if;
 update public.table_bill_payments set status='paid',payment_source='manual',paid_by_user_id=auth.uid(),paid_at=now(),updated_at=now() where id=p_bill_id;
 return jsonb_build_object('paid',true,'already_paid',false,'amount',v_bill.amount,'order_count',v_changed);
end;$$;
revoke all on function public.confirm_table_bill_manual_payment(uuid) from public,anon;
grant execute on function public.confirm_table_bill_manual_payment(uuid) to authenticated,service_role;

create or replace function public.apply_table_bill_pix_webhook(p_bill_id uuid,p_store_id uuid,p_provider_payment_id text,p_provider_status text,p_amount numeric,p_qr_code text default null,p_qr_code_base64 text default null,p_ticket_url text default null,p_expires_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_bill public.table_bill_payments%rowtype;v_payment_status text;v_bill_status text;
begin
 if auth.role()<>'service_role' then raise exception 'Acesso restrito ao serviço de pagamento.';end if;
 select * into v_bill from public.table_bill_payments where id=p_bill_id and store_id=p_store_id for update;
 if not found or v_bill.payment_method<>'pix' or v_bill.payment_source<>'mercado_pago' then return jsonb_build_object('accepted',false);end if;
 if v_bill.status='paid' and p_provider_status not in ('refunded','charged_back') then return jsonb_build_object('accepted',true,'status','paid');end if;
 if v_bill.status='refunded' and p_provider_status not in ('approved','refunded','charged_back') then return jsonb_build_object('accepted',true,'status','refunded');end if;
 if abs(v_bill.amount-coalesce(p_amount,0))>0.001 then return jsonb_build_object('accepted',false);end if;
 if v_bill.provider_payment_id is not null and v_bill.provider_payment_id<>p_provider_payment_id then return jsonb_build_object('accepted',false);end if;
 v_payment_status:=case when p_provider_status='approved' then 'paid' when p_provider_status in ('refunded','charged_back') then 'refunded' when p_provider_status in ('rejected','cancelled') then 'failed' else 'pending' end;
 v_bill_status:=case when v_payment_status in ('paid','refunded','failed') then v_payment_status else 'pending' end;
 update public.table_bill_payments set provider_payment_id=p_provider_payment_id,pix_status=left(p_provider_status,100),status=v_bill_status,qr_code=coalesce(p_qr_code,qr_code),qr_code_base64=coalesce(p_qr_code_base64,qr_code_base64),ticket_url=coalesce(p_ticket_url,ticket_url),expires_at=coalesce(p_expires_at,expires_at),paid_at=case when v_payment_status='paid' then coalesce(paid_at,now()) else paid_at end,updated_at=now() where id=p_bill_id;
 if v_payment_status in ('paid','refunded') then
  update public.orders set payment_status=v_payment_status,payment_method='pix',updated_at=now() where store_id=p_store_id and id=any(v_bill.order_ids) and status<>'cancelled';
 end if;
 return jsonb_build_object('accepted',true,'status',v_bill_status);
end;$$;
revoke all on function public.apply_table_bill_pix_webhook(uuid,uuid,text,text,numeric,text,text,text,timestamptz) from public,anon,authenticated;
grant execute on function public.apply_table_bill_pix_webhook(uuid,uuid,text,text,numeric,text,text,text,timestamptz) to service_role;

create or replace function public.reject_order_during_open_table_bill()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.fulfillment='table' and new.table_id is not null then
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.store_id::text||':'||new.table_id::text,731));
  if exists(select 1 from public.table_bill_payments b where b.store_id=new.store_id and b.table_id=new.table_id and b.status='pending') then raise exception 'A comanda desta mesa está aguardando pagamento. Peça ao garçom ou ADM para atualizar.';end if;
 end if;
 return new;
end;$$;
drop trigger if exists orders_reject_during_open_table_bill on public.orders;
create trigger orders_reject_during_open_table_bill before insert or update of table_id on public.orders for each row execute function public.reject_order_during_open_table_bill();

create or replace function public.waiter_guest_table_bill_status(p_store_slug text,p_token text,p_table_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_table public.store_tables%rowtype;v_bill public.table_bill_payments%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Este link do garçom foi removido ou é inválido.';end if;
 select * into v_table from public.store_tables where id=p_table_id and store_id=v_store.id and is_active;
 if not found then raise exception 'Mesa não encontrada.';end if;
 select * into v_bill from public.table_bill_payments where store_id=v_store.id and table_id=p_table_id and status='pending';
 if not found then return jsonb_build_object('pending',false);end if;
 return jsonb_build_object('pending',true,'bill_id',v_bill.id,'amount',v_bill.amount,'payment_method',v_bill.payment_method,'payment_source',v_bill.payment_source,'created_by_name',v_bill.created_by_name,'created_at',v_bill.created_at);
end;$$;
revoke all on function public.waiter_guest_table_bill_status(text,text,uuid) from public;
grant execute on function public.waiter_guest_table_bill_status(text,text,uuid) to anon,authenticated,service_role;

create or replace function public.waiter_table_bill_status(p_store_id uuid,p_table_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_bill public.table_bill_payments%rowtype;
begin
 if auth.uid() is null or not exists(select 1 from public.store_members m where m.store_id=p_store_id and m.user_id=auth.uid() and m.role='waiter' and public.is_store_waiter(p_store_id)) then raise exception 'Acesso de garçom não autorizado.';end if;
 select * into v_bill from public.table_bill_payments where store_id=p_store_id and table_id=p_table_id and status='pending';
 if not found then return jsonb_build_object('pending',false);end if;
 return jsonb_build_object('pending',true,'bill_id',v_bill.id,'amount',v_bill.amount,'payment_method',v_bill.payment_method,'payment_source',v_bill.payment_source,'created_by_name',v_bill.created_by_name,'created_at',v_bill.created_at);
end;$$;
revoke all on function public.waiter_table_bill_status(uuid,uuid) from public,anon;
grant execute on function public.waiter_table_bill_status(uuid,uuid) to authenticated,service_role;
