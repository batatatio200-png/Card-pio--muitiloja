-- Lab-only runtime suite. Run ONLY on ejsiymcevzdxeefptvmq via one request.
-- Synthetic users/stores/products/orders; final ROLLBACK must leave no rows.
-- JWT claims are simulated; this does not prove an Auth-issued JWT or concurrency.
begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('f1100000-0000-4000-8000-000000000001','authenticated','authenticated','lab-reserve-owner@example.invalid','',now(),'{}','{}',now(),now()),
 ('f1100000-0000-4000-8000-000000000002','authenticated','authenticated','lab-reserve-customer@example.invalid','',now(),'{}','{}',now(),now()),
 ('f1100000-0000-4000-8000-000000000003','authenticated','authenticated','lab-reserve-outsider@example.invalid','',now(),'{}','{}',now(),now());
insert into public.stores(id,name,slug,owner_user_id,is_published,approval_status) values
 ('f2100000-0000-4000-8000-000000000001','Reserve Lab','reserve-lab-synthetic','f1100000-0000-4000-8000-000000000001',false,'approved'),
 ('f2100000-0000-4000-8000-000000000002','Other Lab','other-reserve-synthetic','f1100000-0000-4000-8000-000000000003',false,'approved');
insert into public.categories(id,store_id,name) values ('f3100000-0000-4000-8000-000000000001','f2100000-0000-4000-8000-000000000001','Test category');
insert into public.products(id,store_id,category_id,name,price,trade_sale_type,is_available) values
 ('f4100000-0000-4000-8000-000000000001','f2100000-0000-4000-8000-000000000001','f3100000-0000-4000-8000-000000000001','Server priced item',10,'unit',true),
 ('f4100000-0000-4000-8000-000000000002','f2100000-0000-4000-8000-000000000001','f3100000-0000-4000-8000-000000000001','Weight item',10,'weight',true),
 ('f4100000-0000-4000-8000-000000000003','f2100000-0000-4000-8000-000000000001','f3100000-0000-4000-8000-000000000001','Unavailable item',10,'unit',false);
insert into public.store_trade_customers(id,store_id,user_id,customer_type,display_name,approval_status) values
 ('f5100000-0000-4000-8000-000000000001','f2100000-0000-4000-8000-000000000001','f1100000-0000-4000-8000-000000000002','pf','Reserve customer','approved');
insert into public.store_trade_credit_terms(store_id,customer_id,enabled,overall_limit,weekly_limit,due_frequency,payment_term_days,timezone) values
 ('f2100000-0000-4000-8000-000000000001','f5100000-0000-4000-8000-000000000001',true,300,100,'daily',0,'America/Sao_Paulo');
insert into public.store_trade_catalog_items(store_id,customer_id,product_id,is_visible,price_mode,unit_order_enabled) values
 ('f2100000-0000-4000-8000-000000000001','f5100000-0000-4000-8000-000000000001','f4100000-0000-4000-8000-000000000001',true,'standard',true),
 ('f2100000-0000-4000-8000-000000000001','f5100000-0000-4000-8000-000000000001','f4100000-0000-4000-8000-000000000002',true,'standard',true),
 ('f2100000-0000-4000-8000-000000000001','f5100000-0000-4000-8000-000000000001','f4100000-0000-4000-8000-000000000003',true,'standard',true);
select set_config('request.jwt.claims','{"sub":"f1100000-0000-4000-8000-000000000002","role":"authenticated"}',true);
do $$
declare
 v_order uuid; v_retry uuid; v_n integer;
begin
 v_order:=public.trade_order_reserve('f2100000-0000-4000-8000-000000000001','reserve-test-replay','[{"product_id":"f4100000-0000-4000-8000-000000000001","quantity":2}]'::jsonb);
 if (select subtotal from public.store_trade_orders where id=v_order)<>20 then raise exception 'server-side price/subtotal incorrect';end if;
 v_retry:=public.trade_order_reserve('f2100000-0000-4000-8000-000000000001','reserve-test-replay','[{"quantity":2,"product_id":"f4100000-0000-4000-8000-000000000001"}]'::jsonb);
 if v_order<>v_retry then raise exception 'canonical idempotent replay returned another order';end if;
 select count(*) into v_n from public.store_trade_orders where store_id='f2100000-0000-4000-8000-000000000001';if v_n<>1 then raise exception 'idempotent replay created duplicate';end if;
 begin perform public.trade_order_reserve('f2100000-0000-4000-8000-000000000001','reserve-test-replay','[{"product_id":"f4100000-0000-4000-8000-000000000001","quantity":3}]'::jsonb);raise exception 'expected key payload conflict';exception when sqlstate '23505' then null;end;
 begin perform public.trade_order_reserve('f2100000-0000-4000-8000-000000000001','reserve-test-price','[{"product_id":"f4100000-0000-4000-8000-000000000001","quantity":1,"price":0.01}]'::jsonb);raise exception 'expected client price field rejection';exception when sqlstate '22023' then null;end;
 begin perform public.trade_order_reserve('f2100000-0000-4000-8000-000000000001','reserve-test-weight','[{"product_id":"f4100000-0000-4000-8000-000000000002","quantity":1}]'::jsonb);raise exception 'expected weight product rejection';exception when sqlstate '22023' then if sqlerrm not like 'product is not eligible%' then raise;end if;end;
 begin perform public.trade_order_reserve('f2100000-0000-4000-8000-000000000001','reserve-test-unavailable','[{"product_id":"f4100000-0000-4000-8000-000000000003","quantity":1}]'::jsonb);raise exception 'expected unavailable product rejection';exception when sqlstate '22023' then if sqlerrm not like 'product is not eligible%' then raise;end if;end;
 update public.store_trade_catalog_items set is_visible=false where product_id='f4100000-0000-4000-8000-000000000001';
 begin perform public.trade_order_reserve('f2100000-0000-4000-8000-000000000001','reserve-test-hidden','[{"product_id":"f4100000-0000-4000-8000-000000000001","quantity":1}]'::jsonb);raise exception 'expected hidden product rejection';exception when sqlstate '22023' then if sqlerrm not like 'product is not eligible%' then raise;end if;end;
 update public.store_trade_catalog_items set is_visible=true,unit_order_enabled=false where product_id='f4100000-0000-4000-8000-000000000001';
 begin perform public.trade_order_reserve('f2100000-0000-4000-8000-000000000001','reserve-test-disabled-catalog','[{"product_id":"f4100000-0000-4000-8000-000000000001","quantity":1}]'::jsonb);raise exception 'expected catalog credit opt-in rejection';exception when sqlstate '22023' then if sqlerrm not like 'product is not eligible%' then raise;end if;end;
 update public.store_trade_catalog_items set unit_order_enabled=true where product_id='f4100000-0000-4000-8000-000000000001';
 update public.store_trade_credit_terms set overall_limit=19,weekly_limit=19 where customer_id='f5100000-0000-4000-8000-000000000001';
 begin perform public.trade_order_reserve('f2100000-0000-4000-8000-000000000001','reserve-test-overall','[{"product_id":"f4100000-0000-4000-8000-000000000001","quantity":1}]'::jsonb);raise exception 'expected overall limit rejection';exception when sqlstate '23514' then if sqlerrm<>'overall credit limit exceeded' then raise;end if;end;
 update public.store_trade_credit_terms set overall_limit=300,weekly_limit=19 where customer_id='f5100000-0000-4000-8000-000000000001';
 begin perform public.trade_order_reserve('f2100000-0000-4000-8000-000000000001','reserve-test-weekly','[{"product_id":"f4100000-0000-4000-8000-000000000001","quantity":1}]'::jsonb);raise exception 'expected weekly limit rejection';exception when sqlstate '23514' then if sqlerrm<>'weekly credit limit exceeded' then raise;end if;end;
 begin perform public.trade_order_reserve('f2100000-0000-4000-8000-000000000002','reserve-test-cross-store','[{"product_id":"f4100000-0000-4000-8000-000000000001","quantity":1}]'::jsonb);raise exception 'expected customer cross-store rejection';exception when sqlstate '42501' then if sqlerrm<>'approved customer required' then raise;end if;end;
 begin perform public.trade_order_reserve('f2100000-0000-4000-8000-000000000001','reserve-test-invalid-qty','[{"product_id":"f4100000-0000-4000-8000-000000000001","quantity":0}]'::jsonb);raise exception 'expected invalid quantity rejection';exception when sqlstate '22023' then null;end;
end $$;

-- Exercise RLS/ACL as the actual authenticated database role, not only claims.
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"f1100000-0000-4000-8000-000000000002","role":"authenticated"}',true);
do $$
declare n integer;
begin
 select count(*) into n from public.store_trade_customers;
 if n<>1 then raise exception 'customer RLS should expose only its own linked row, found %',n;end if;
 select count(*) into n from public.store_trade_credit_terms;
 if n<>1 then raise exception 'customer RLS should expose only own terms';end if;
 select count(*) into n from public.store_trade_orders;
 if n<>1 then raise exception 'customer RLS should expose its own reserved order only';end if;
 begin insert into public.store_trade_credit_ledger(store_id,customer_id,entry_type,delta,idempotency_key) values ('f2100000-0000-4000-8000-000000000001','f5100000-0000-4000-8000-000000000001','adjustment',1,'direct-write-probe');raise exception 'customer ledger write unexpectedly succeeded';exception when insufficient_privilege then null;end;
 update public.store_trade_credit_terms set overall_limit=999 where customer_id='f5100000-0000-4000-8000-000000000001';
 if (select overall_limit from public.store_trade_credit_terms where customer_id='f5100000-0000-4000-8000-000000000001')<>300 then raise exception 'customer changed own credit limit';end if;
end $$;
select set_config('request.jwt.claims','{"sub":"f1100000-0000-4000-8000-000000000001","role":"authenticated"}',true);
do $$
declare n integer;
begin
 select count(*) into n from public.store_trade_customers;
 if n<>1 then raise exception 'store admin should see only own store customer row';end if;
 begin update public.store_trade_credit_terms set overall_limit=999 where customer_id='f5100000-0000-4000-8000-000000000001';
 exception when insufficient_privilege then raise exception 'store admin should be granted scoped limit editing';end;
 if (select overall_limit from public.store_trade_credit_terms where customer_id='f5100000-0000-4000-8000-000000000001')<>999 then raise exception 'store admin scoped update did not persist';end if;
end $$;
select set_config('request.jwt.claims','{"sub":"f1100000-0000-4000-8000-000000000003","role":"authenticated"}',true);
do $$
declare n integer;
begin
 select count(*) into n from public.store_trade_customers;
 if n<>0 then raise exception 'unrelated user can read private customer rows';end if;
 select count(*) into n from public.store_trade_orders;
 if n<>0 then raise exception 'unrelated user can read private orders';end if;
 begin perform public.trade_order_reserve('f2100000-0000-4000-8000-000000000001','reserve-test-outsider','[{"product_id":"f4100000-0000-4000-8000-000000000001","quantity":1}]'::jsonb);raise exception 'unrelated user unexpectedly placed private order';exception when sqlstate '42501' then if sqlerrm<>'approved customer required' then raise;end if;end;
end $$;
reset role;
rollback;
