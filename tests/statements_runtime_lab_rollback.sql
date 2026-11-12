-- LAB ONLY. Synthetic store/customer/order; all records are rolled back.
begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('f1400000-0000-4000-8000-000000000001','authenticated','authenticated','lab-statement-owner@example.invalid','',now(),'{}','{}',now(),now()),
 ('f1400000-0000-4000-8000-000000000002','authenticated','authenticated','lab-statement-customer@example.invalid','',now(),'{}','{}',now(),now()),
 ('f1400000-0000-4000-8000-000000000003','authenticated','authenticated','lab-statement-outsider@example.invalid','',now(),'{}','{}',now(),now());
insert into public.stores(id,name,slug,owner_user_id,is_published,approval_status) values
 ('f2400000-0000-4000-8000-000000000001','Statement Lab','statement-lab-synthetic','f1400000-0000-4000-8000-000000000001',false,'approved'),
 ('f2400000-0000-4000-8000-000000000002','Statement Other','statement-other-synthetic','f1400000-0000-4000-8000-000000000003',false,'approved');
insert into public.categories(id,store_id,name) values ('f3400000-0000-4000-8000-000000000001','f2400000-0000-4000-8000-000000000001','Test');
insert into public.products(id,store_id,category_id,name,price,trade_sale_type,is_available) values ('f4400000-0000-4000-8000-000000000001','f2400000-0000-4000-8000-000000000001','f3400000-0000-4000-8000-000000000001','Statement Item',12.50,'unit',true);
insert into public.store_trade_customers(id,store_id,user_id,customer_type,display_name,approval_status) values ('f5400000-0000-4000-8000-000000000001','f2400000-0000-4000-8000-000000000001','f1400000-0000-4000-8000-000000000002','pf','Statement Customer','approved');
insert into public.store_trade_credit_terms(store_id,customer_id,enabled,overall_limit,weekly_limit,due_frequency,payment_term_days,timezone) values ('f2400000-0000-4000-8000-000000000001','f5400000-0000-4000-8000-000000000001',true,300,100,'daily',0,'America/Sao_Paulo');
insert into public.store_trade_catalog_items(store_id,customer_id,product_id,is_visible,price_mode,unit_order_enabled) values ('f2400000-0000-4000-8000-000000000001','f5400000-0000-4000-8000-000000000001','f4400000-0000-4000-8000-000000000001',true,'standard',true);
select set_config('request.jwt.claims','{"sub":"f1400000-0000-4000-8000-000000000002","role":"authenticated"}',true);
do $$ declare o uuid; n integer; s jsonb; begin
 o:=public.trade_order_reserve('f2400000-0000-4000-8000-000000000001','statement-runtime-order','[{"product_id":"f4400000-0000-4000-8000-000000000001","quantity":2}]'::jsonb);
 select count(*),min(snapshot::text)::jsonb into n,s from public.store_trade_statements where trade_order_id=o;
 if n<>1 then raise exception 'expected one statement per receivable';end if;
 if s->>'document_type'<>'informational_private_charge_statement' or s->>'not_a_fiscal_invoice'<>'true' then raise exception 'statement classification incorrect';end if;
 if s->>'amount'<>'25.00' or jsonb_array_length(s->'items')<>1 then raise exception 'statement amount/items snapshot incorrect';end if;
 if s->>'statement_ref' not like 'COB-%' then raise exception 'statement reference missing';end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"f1400000-0000-4000-8000-000000000002","role":"authenticated"}',true);
do $$ declare n integer; v_balance numeric; begin
 select count(*) into n from public.store_trade_statements;
 if n<>1 then raise exception 'customer cannot read own statement';end if;
 select open_balance into v_balance from public.trade_account_summary('f2400000-0000-4000-8000-000000000001','f5400000-0000-4000-8000-000000000001');if v_balance<>25 then raise exception 'server customer account summary incorrect';end if;
 begin insert into public.store_trade_statements(store_id,customer_id,trade_order_id,receivable_id,statement_ref,snapshot) values ('f2400000-0000-4000-8000-000000000001','f5400000-0000-4000-8000-000000000001',gen_random_uuid(),gen_random_uuid(),'FORGED','{}');raise exception 'customer wrote statement';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claims','{"sub":"f1400000-0000-4000-8000-000000000003","role":"authenticated"}',true);
do $$ declare n integer; begin select count(*) into n from public.store_trade_statements;if n<>0 then raise exception 'unrelated user read statement';end if;begin perform * from public.trade_account_summary('f2400000-0000-4000-8000-000000000001','f5400000-0000-4000-8000-000000000001');raise exception 'unrelated user read account summary';exception when sqlstate '42501' then if sqlerrm<>'not authorized' then raise;end if;end;end $$;
reset role;
do $$ declare v_id uuid;begin select st.id into v_id from public.store_trade_statements st where st.statement_ref like 'COB-%';begin update public.store_trade_statements st set snapshot='{}' where st.id=v_id;raise exception 'statement update succeeded';exception when sqlstate '55000' then null;end;end $$;
select set_config('request.jwt.claims','{"sub":"f1400000-0000-4000-8000-000000000001","role":"authenticated"}',true);
do $$ declare r_id uuid; o_id uuid; begin select id,trade_order_id into r_id,o_id from public.store_trade_receivables where store_id='f2400000-0000-4000-8000-000000000001';perform public.trade_record_payment('f2400000-0000-4000-8000-000000000001',r_id,10,'statement-runtime-payment',true);if (select snapshot->>'amount' from public.store_trade_statements where trade_order_id=o_id)<>'25.00' then raise exception 'statement snapshot changed after payment';end if;if (select sum(amount) from public.store_trade_payments where trade_order_id=o_id)<>10 then raise exception 'payment not separately tracked';end if;end $$;
select set_config('request.jwt.claims','{"sub":"f1400000-0000-4000-8000-000000000001","role":"authenticated"}',true);
do $$ declare v_balance numeric; begin select open_balance into v_balance from public.trade_account_summary('f2400000-0000-4000-8000-000000000001','f5400000-0000-4000-8000-000000000001');if v_balance<>15 then raise exception 'admin account summary after partial payment incorrect';end if;end $$;
rollback;
