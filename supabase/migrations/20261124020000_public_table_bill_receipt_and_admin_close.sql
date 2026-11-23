alter table public.table_bill_payments add column if not exists public_token uuid not null default gen_random_uuid();
create unique index if not exists table_bill_payments_public_token_uidx on public.table_bill_payments(public_token);

create or replace function public.get_public_table_bill(p_token uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_bill public.table_bill_payments%rowtype;v_table integer;v_store_name text;
begin
 select b.* into v_bill from public.table_bill_payments b where b.public_token=p_token;
 if not found then raise exception 'Conta não encontrada. Peça ao garçom para mostrar o link novamente.';end if;
 select t.table_number,s.name into v_table,v_store_name from public.store_tables t join public.stores s on s.id=t.store_id where t.id=v_bill.table_id and t.store_id=v_bill.store_id;
 return jsonb_build_object(
  'store_name',v_store_name,'table_number',v_table,'amount',v_bill.amount,'status',v_bill.status,
  'payment_method',v_bill.payment_method,'payment_source',v_bill.payment_source,
  'pix_status',v_bill.pix_status,'created_by_name',v_bill.created_by_name,'created_at',v_bill.created_at,
  'paid_at',v_bill.paid_at,
  'qr_code',case when v_bill.status='pending' and v_bill.payment_source='mercado_pago' and v_bill.pix_status='pending' then v_bill.qr_code else null end,
  'qr_code_base64',case when v_bill.status='pending' and v_bill.payment_source='mercado_pago' and v_bill.pix_status='pending' then v_bill.qr_code_base64 else null end,
  'ticket_url',case when v_bill.status='pending' and v_bill.payment_source='mercado_pago' and v_bill.pix_status='pending' then v_bill.ticket_url else null end,
  'expires_at',v_bill.expires_at,
  'items',coalesce((select jsonb_agg(jsonb_build_object('name',x.product_name_snapshot,'quantity',x.quantity,'unit',x.quantity_unit,'line_total',x.line_total) order by x.id) from public.order_items x where x.store_id=v_bill.store_id and x.order_id=any(v_bill.order_ids)),'[]'::jsonb),
  'order_count',cardinality(v_bill.order_ids)
 );
end;$$;
revoke all on function public.get_public_table_bill(uuid) from public;
grant execute on function public.get_public_table_bill(uuid) to anon,authenticated;

create or replace function public.admin_create_table_bill(p_store_id uuid,p_table_id uuid,p_payment_method text,p_payer_email text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_table public.store_tables%rowtype;v_ids uuid[];v_amount numeric;v_count integer;v_bill public.table_bill_payments%rowtype;v_mp boolean;v_name text;
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Somente o ADM da loja pode fechar a conta.';end if;
 if p_payment_method not in ('pix','cash','card_machine') then raise exception 'Escolha Pix, dinheiro ou cartão na maquininha.';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_store_id::text||':'||p_table_id::text,731));
 select * into v_table from public.store_tables where id=p_table_id and store_id=p_store_id and is_active and status='occupied' for update;
 if not found then raise exception 'A mesa não está aberta.';end if;
 if exists(select 1 from public.table_bill_payments b where b.store_id=p_store_id and b.table_id=p_table_id and b.status='pending') then raise exception 'Esta mesa já tem uma conta aguardando pagamento.';end if;
 select coalesce(array_agg(o.id order by o.created_at,o.id),'{}'::uuid[]),coalesce(sum(o.total),0),count(*) into v_ids,v_amount,v_count from public.orders o where o.store_id=p_store_id and o.table_id=p_table_id and o.status<>'cancelled' and o.payment_status<>'paid';
 if v_count=0 or v_amount<=0 then raise exception 'Não há pedidos pendentes para fechar nesta mesa.';end if;
 select exists(select 1 from public.store_payment_credentials c where c.store_id=p_store_id and c.provider='mercado_pago' and c.verified_at is not null and c.access_token is not null) into v_mp;
 if p_payment_method='pix' and v_mp and (p_payer_email is null or length(trim(p_payer_email))<5 or position('@' in trim(p_payer_email))<2 or position('.' in split_part(trim(p_payer_email),'@',2))=0 or length(trim(p_payer_email))>254) then raise exception 'Informe o e-mail válido do pagador para gerar o QR Pix.';end if;
 select coalesce(nullif(trim(u.raw_user_meta_data->>'full_name'),''),'ADM') into v_name from auth.users u where u.id=auth.uid();
 insert into public.table_bill_payments(store_id,table_id,order_ids,amount,payment_method,status,payer_email,payment_source,created_by_user_id,created_by_name,pix_status)
 values(p_store_id,p_table_id,v_ids,v_amount,p_payment_method,'pending',case when p_payment_method='pix' and v_mp then lower(trim(p_payer_email)) else null end,case when p_payment_method='pix' and v_mp then 'mercado_pago' else 'manual' end,auth.uid(),coalesce(v_name,'ADM'),case when p_payment_method='pix' and v_mp then 'creating' else null end) returning * into v_bill;
 return jsonb_build_object('bill_id',v_bill.id,'public_token',v_bill.public_token,'amount',v_bill.amount,'order_count',v_count,'payment_method',v_bill.payment_method,'payment_source',v_bill.payment_source,'pix_qr_enabled',v_mp and p_payment_method='pix','created_by_name',v_bill.created_by_name);
end;$$;
revoke all on function public.admin_create_table_bill(uuid,uuid,text,text) from public,anon;
grant execute on function public.admin_create_table_bill(uuid,uuid,text,text) to authenticated,service_role;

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
 return jsonb_build_object('pending',true,'bill_id',v_bill.id,'public_token',v_bill.public_token,'amount',v_bill.amount,'payment_method',v_bill.payment_method,'payment_source',v_bill.payment_source,'created_by_name',v_bill.created_by_name,'created_at',v_bill.created_at,'pix_status',v_bill.pix_status,'qr_code',case when v_bill.payment_source='mercado_pago' and v_bill.pix_status='pending' then v_bill.qr_code else null end,'qr_code_base64',case when v_bill.payment_source='mercado_pago' and v_bill.pix_status='pending' then v_bill.qr_code_base64 else null end);
end;$$;
revoke all on function public.waiter_guest_table_bill_status(text,text,uuid) from public;
grant execute on function public.waiter_guest_table_bill_status(text,text,uuid) to anon,authenticated,service_role;

create or replace function public.waiter_table_bill_status(p_store_id uuid,p_table_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_bill public.table_bill_payments%rowtype;
begin
 if auth.uid() is null or not exists(select 1 from public.store_members m where m.store_id=p_store_id and m.user_id=auth.uid() and m.role='waiter') then raise exception 'Acesso de garçom não autorizado.';end if;
 select * into v_bill from public.table_bill_payments where store_id=p_store_id and table_id=p_table_id and status='pending';
 if not found then return jsonb_build_object('pending',false);end if;
 return jsonb_build_object('pending',true,'bill_id',v_bill.id,'public_token',v_bill.public_token,'amount',v_bill.amount,'payment_method',v_bill.payment_method,'payment_source',v_bill.payment_source,'created_by_name',v_bill.created_by_name,'created_at',v_bill.created_at,'pix_status',v_bill.pix_status,'qr_code',case when v_bill.payment_source='mercado_pago' and v_bill.pix_status='pending' then v_bill.qr_code else null end,'qr_code_base64',case when v_bill.payment_source='mercado_pago' and v_bill.pix_status='pending' then v_bill.qr_code_base64 else null end);
end;$$;
revoke all on function public.waiter_table_bill_status(uuid,uuid) from public,anon;
grant execute on function public.waiter_table_bill_status(uuid,uuid) to authenticated,service_role;

create or replace function public.get_pending_table_bills(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Somente o responsável da loja pode conferir comandas.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'public_token',b.public_token,'table_id',b.table_id,'table_number',t.table_number,'amount',b.amount,'payment_method',b.payment_method,'status',b.status,'payment_source',b.payment_source,'pix_status',b.pix_status,'created_by_name',b.created_by_name,'created_at',b.created_at,'order_count',cardinality(b.order_ids),'order_ids',to_jsonb(b.order_ids),'order_numbers',(select jsonb_agg(o.order_number order by o.created_at) from public.orders o where o.id=any(b.order_ids) and o.store_id=b.store_id),'qr_code',b.qr_code,'qr_code_base64',b.qr_code_base64,'ticket_url',b.ticket_url,'expires_at',b.expires_at) order by b.created_at) from public.table_bill_payments b join public.store_tables t on t.id=b.table_id and t.store_id=b.store_id where b.store_id=p_store_id and b.status='pending'),'[]'::jsonb);
end;$$;
revoke all on function public.get_pending_table_bills(uuid) from public,anon;
grant execute on function public.get_pending_table_bills(uuid) to authenticated,service_role;

create or replace function public.apply_table_bill_pix_webhook(p_bill_id uuid,p_store_id uuid,p_provider_payment_id text,p_provider_status text,p_amount numeric,p_qr_code text default null,p_qr_code_base64 text default null,p_ticket_url text default null,p_expires_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_bill public.table_bill_payments%rowtype;
begin
 if auth.role()<>'service_role' then raise exception 'Acesso restrito ao serviço de pagamento.';end if;
 select * into v_bill from public.table_bill_payments where id=p_bill_id and store_id=p_store_id for update;
 if not found or v_bill.payment_method<>'pix' or v_bill.payment_source<>'mercado_pago' then return jsonb_build_object('accepted',false);end if;
 if abs(v_bill.amount-coalesce(p_amount,0))>0.001 then return jsonb_build_object('accepted',false);end if;
 if v_bill.provider_payment_id is not null and v_bill.provider_payment_id<>p_provider_payment_id then return jsonb_build_object('accepted',false);end if;
 update public.table_bill_payments set provider_payment_id=p_provider_payment_id,pix_status=left(p_provider_status,100),status=case when status='paid' then 'paid' else 'pending' end,qr_code=coalesce(p_qr_code,qr_code),qr_code_base64=coalesce(p_qr_code_base64,qr_code_base64),ticket_url=coalesce(p_ticket_url,ticket_url),expires_at=coalesce(p_expires_at,expires_at),updated_at=now() where id=p_bill_id;
 return jsonb_build_object('accepted',true,'status',case when p_provider_status='approved' then 'awaiting_admin_confirmation' else 'pending' end);
end;$$;
revoke all on function public.apply_table_bill_pix_webhook(uuid,uuid,text,text,numeric,text,text,text,timestamptz) from public,anon,authenticated;
grant execute on function public.apply_table_bill_pix_webhook(uuid,uuid,text,text,numeric,text,text,text,timestamptz) to service_role;
