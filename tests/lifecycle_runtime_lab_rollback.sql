-- Lab-only runtime smoke suite. Run only against ejsiymcevzdxeefptvmq.
-- Every fixture is synthetic and rolled back by the final ROLLBACK. JWT identity
-- is simulated via request.jwt.claims; this is not a live Auth/JWT/RLS test.
begin;

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values
 ('f1000000-0000-4000-8000-000000000001','authenticated','authenticated','lab-owner-one@example.invalid','',now(),'{}','{}',now(),now()),
 ('f1000000-0000-4000-8000-000000000002','authenticated','authenticated','lab-customer-one@example.invalid','',now(),'{}','{}',now(),now()),
 ('f1000000-0000-4000-8000-000000000003','authenticated','authenticated','lab-outsider@example.invalid','',now(),'{}','{}',now(),now());

insert into public.stores (id,name,slug,owner_user_id,is_published,approval_status)
values
 ('f2000000-0000-4000-8000-000000000001','Synthetic Lab One','synthetic-lab-one','f1000000-0000-4000-8000-000000000001',false,'approved'),
 ('f2000000-0000-4000-8000-000000000002','Synthetic Lab Two','synthetic-lab-two','f1000000-0000-4000-8000-000000000003',false,'approved');
-- The lab's store-owner trigger provisions store_members automatically.
insert into public.categories (id,store_id,name) values
 ('f3000000-0000-4000-8000-000000000001','f2000000-0000-4000-8000-000000000001','Synthetic Category');
insert into public.products (id,store_id,category_id,name,price,trade_sale_type,is_available)
values ('f4000000-0000-4000-8000-000000000001','f2000000-0000-4000-8000-000000000001','f3000000-0000-4000-8000-000000000001','Synthetic Item',10,'unit',true);
insert into public.store_trade_customers (id,store_id,user_id,customer_type,display_name,approval_status)
values ('f5000000-0000-4000-8000-000000000001','f2000000-0000-4000-8000-000000000001','f1000000-0000-4000-8000-000000000002','pf','Synthetic Customer','approved');
insert into public.store_trade_credit_terms (store_id,customer_id,enabled,overall_limit,weekly_limit,due_frequency,payment_term_days,timezone)
values ('f2000000-0000-4000-8000-000000000001','f5000000-0000-4000-8000-000000000001',true,500,100,'daily',0,'America/Sao_Paulo');
insert into public.store_trade_catalog_items (store_id,customer_id,product_id,is_visible,price_mode,unit_order_enabled)
values ('f2000000-0000-4000-8000-000000000001','f5000000-0000-4000-8000-000000000001','f4000000-0000-4000-8000-000000000001',true,'standard',true);

select set_config('request.jwt.claims','{"sub":"f1000000-0000-4000-8000-000000000002","role":"authenticated"}',true);
do $$
declare
  v_paid_order uuid;
  v_cancel_partial_order uuid;
  v_cancel_order uuid;
  v_other_store uuid;
  v_recv uuid;
  v_payment_a uuid;
  v_payment_retry uuid;
  v_payment_b uuid;
  v_week date := date_trunc('week', now() at time zone 'America/Sao_Paulo')::date;
  v_usage numeric;
  v_count integer;
begin
  v_paid_order := public.trade_order_reserve('f2000000-0000-4000-8000-000000000001','rt-pay-full','[{"product_id":"f4000000-0000-4000-8000-000000000001","quantity":2}]'::jsonb);
  v_cancel_partial_order := public.trade_order_reserve('f2000000-0000-4000-8000-000000000001','rt-cancel-partial','[{"product_id":"f4000000-0000-4000-8000-000000000001","quantity":1}]'::jsonb);
  v_cancel_order := public.trade_order_reserve('f2000000-0000-4000-8000-000000000001','rt-cancel-unpaid','[{"product_id":"f4000000-0000-4000-8000-000000000001","quantity":1}]'::jsonb);
  select id into v_recv from public.store_trade_receivables where trade_order_id=v_paid_order;
  begin
    perform public.trade_order_reserve('f2000000-0000-4000-8000-000000000002','rt-cross-store','[{"product_id":"f4000000-0000-4000-8000-000000000001","quantity":1}]'::jsonb);
    raise exception 'expected cross-store customer/catalog rejection';
  exception when sqlstate '42501' then
    if sqlerrm <> 'approved customer required' then raise; end if;
  end;
end $$;

-- Switch to the synthetic owner/admin and record a partial payment, verify
-- idempotent retry, conflicting-key rejection, overpayment rejection, then settle.
select set_config('request.jwt.claims','{"sub":"f1000000-0000-4000-8000-000000000001","role":"authenticated"}',true);
do $$
declare
  v_order uuid;
  v_partial_order uuid;
  v_cancel_order uuid;
  v_recv uuid;
  v_partial_recv uuid;
  v_cancel_recv uuid;
  v_paid uuid;
  v_retry uuid;
  v_full uuid;
  v_before numeric;
  v_after numeric;
  v_count integer;
begin
  select id into v_order from public.store_trade_orders where idempotency_key='rt-pay-full';
  select id into v_partial_order from public.store_trade_orders where idempotency_key='rt-cancel-partial';
  select id into v_cancel_order from public.store_trade_orders where idempotency_key='rt-cancel-unpaid';
  select id into v_recv from public.store_trade_receivables where trade_order_id=v_order;
  select id into v_partial_recv from public.store_trade_receivables where trade_order_id=v_partial_order;
  select id into v_cancel_recv from public.store_trade_receivables where trade_order_id=v_cancel_order;

  v_paid := public.trade_record_payment('f2000000-0000-4000-8000-000000000001',v_recv,4,'rt-pay-1',true);
  v_retry := public.trade_record_payment('f2000000-0000-4000-8000-000000000001',v_recv,4,'rt-pay-1',true);
  if v_paid <> v_retry then raise exception 'idempotent retry returned different payment'; end if;
  select count(*) into v_count from public.store_trade_payments where receivable_id=v_recv;
  if v_count <> 1 then raise exception 'duplicate payment inserted on retry'; end if;
  if (select status from public.store_trade_orders where id=v_order) <> 'reserved' then raise exception 'partial payment changed order status'; end if;
  if (select status from public.store_trade_receivables where id=v_recv) <> 'open' then raise exception 'partial payment changed receivable status'; end if;
  if (select sum(delta) from public.store_trade_credit_ledger where source_ref=v_order and entry_type in ('reservation','payment','release')) <> 16 then raise exception 'partial payment outstanding ledger incorrect'; end if;

  begin
    perform public.trade_record_payment('f2000000-0000-4000-8000-000000000001',v_recv,5,'rt-pay-1',true);
    raise exception 'expected payment idempotency conflict';
  exception when sqlstate '23505' then null; end;
  begin
    perform public.trade_record_payment('f2000000-0000-4000-8000-000000000001',v_recv,17,'rt-overpay',true);
    raise exception 'expected overpayment rejection';
  exception when sqlstate '23514' then null; end;
  v_full := public.trade_record_payment('f2000000-0000-4000-8000-000000000001',v_recv,16,'rt-pay-2',true);
  if (select status from public.store_trade_orders where id=v_order) <> 'paid' then raise exception 'fully paid order not marked paid'; end if;
  if (select status from public.store_trade_receivables where id=v_recv) <> 'paid' then raise exception 'fully paid receivable not marked paid'; end if;
  if (select sum(delta) from public.store_trade_credit_ledger where source_ref=v_order and entry_type in ('reservation','payment','release')) <> 0 then raise exception 'fully paid order still has outstanding ledger'; end if;
  begin
    perform public.trade_cancel_reserved_order('f2000000-0000-4000-8000-000000000001',v_order);
    raise exception 'expected fully-paid cancellation refusal';
  exception when sqlstate '55000' then
    if sqlerrm <> 'cannot cancel an order with any recorded payment' then raise; end if;
  end;

  perform public.trade_record_payment('f2000000-0000-4000-8000-000000000001',v_partial_recv,2,'rt-partial-cancel',true);
  begin
    perform public.trade_cancel_reserved_order('f2000000-0000-4000-8000-000000000001',v_partial_order);
    raise exception 'expected cancellation with payment refusal';
  exception when sqlstate '55000' then
    if sqlerrm <> 'cannot cancel an order with any recorded payment' then raise; end if;
  end;

  select coalesce(sum(delta),0) into v_before from public.store_trade_credit_ledger
  where store_id='f2000000-0000-4000-8000-000000000001' and customer_id='f5000000-0000-4000-8000-000000000001'
    and week_start=date_trunc('week', now() at time zone 'America/Sao_Paulo')::date and delta>0 and entry_type in ('reservation','purchase');
  perform public.trade_cancel_reserved_order('f2000000-0000-4000-8000-000000000001',v_cancel_order);
  perform public.trade_cancel_reserved_order('f2000000-0000-4000-8000-000000000001',v_cancel_order);
  select coalesce(sum(delta),0) into v_after from public.store_trade_credit_ledger
  where store_id='f2000000-0000-4000-8000-000000000001' and customer_id='f5000000-0000-4000-8000-000000000001'
    and week_start=date_trunc('week', now() at time zone 'America/Sao_Paulo')::date and delta>0 and entry_type in ('reservation','purchase');
  if v_after <> v_before then raise exception 'cancellation incorrectly restored weekly usage'; end if;
  if (select status from public.store_trade_orders where id=v_cancel_order) <> 'cancelled' then raise exception 'order status not cancelled'; end if;
  if (select status from public.store_trade_receivables where id=v_cancel_recv) <> 'cancelled' then raise exception 'receivable status not cancelled'; end if;
  select count(*) into v_count from public.store_trade_credit_ledger where source_ref=v_cancel_order and entry_type='release';
  if v_count <> 1 then raise exception 'cancel replay duplicated release ledger'; end if;
end $$;

-- Trusted service-role UPDATE/DELETE is blocked by the append-only trigger while test is in-transaction.
do $$
declare v_payment uuid;
begin
  select id into v_payment from public.store_trade_payments where idempotency_key='rt-pay-1';
  begin
    update public.store_trade_payments set amount=3 where id=v_payment;
    raise exception 'expected immutable payment rejection on UPDATE';
  exception when sqlstate '55000' then null; end;
  begin
    delete from public.store_trade_payments where id=v_payment;
    raise exception 'expected immutable payment rejection on DELETE';
  exception when sqlstate '55000' then null; end;
end $$;

-- Customer (non-admin) cannot call payment or cancellation RPCs.
select set_config('request.jwt.claims','{"sub":"f1000000-0000-4000-8000-000000000002","role":"authenticated"}',true);
do $$
declare v_order uuid;
begin
  select id into v_order from public.store_trade_orders where idempotency_key='rt-pay-full';
  begin
    perform public.trade_cancel_reserved_order('f2000000-0000-4000-8000-000000000001',v_order);
    raise exception 'expected non-admin rejection';
  exception when sqlstate '42501' then null; end;
end $$;

rollback;
