-- LAB ONLY. Requires 061-075 plus 076/078 in ejsiymcevzdxeefptvmq.
-- Direct authenticated RPCs must fail closed with default-off gates. All fixtures roll back.
begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('f1160000-0000-4000-8000-000000000001','authenticated','authenticated','gate-owner@example.invalid','',now(),'{}','{}',now(),now()),
 ('f1160000-0000-4000-8000-000000000002','authenticated','authenticated','gate-customer@example.invalid','',now(),'{}','{}',now(),now());
insert into public.stores(id,name,slug,owner_user_id,is_published,approval_status) values ('f2160000-0000-4000-8000-000000000001','Gate Lab','gate-lab-runtime','f1160000-0000-4000-8000-000000000001',false,'approved');
insert into public.categories(id,store_id,name) values ('f3160000-0000-4000-8000-000000000001','f2160000-0000-4000-8000-000000000001','Gate category');
insert into public.products(id,store_id,category_id,name,price,trade_sale_type,is_available) values ('f4160000-0000-4000-8000-000000000001','f2160000-0000-4000-8000-000000000001','f3160000-0000-4000-8000-000000000001','Gate product',10,'unit',true);
insert into public.store_trade_customers(id,store_id,user_id,customer_type,display_name,approval_status) values ('f5160000-0000-4000-8000-000000000001','f2160000-0000-4000-8000-000000000001','f1160000-0000-4000-8000-000000000002','pf','Gate customer','approved');
insert into public.store_trade_credit_terms(store_id,customer_id,enabled,overall_limit,weekly_limit,due_frequency,payment_term_days,timezone) values ('f2160000-0000-4000-8000-000000000001','f5160000-0000-4000-8000-000000000001',true,100,100,'daily',0,'America/Sao_Paulo');
insert into public.store_trade_catalog_items(store_id,customer_id,product_id,is_visible,price_mode,unit_order_enabled) values ('f2160000-0000-4000-8000-000000000001','f5160000-0000-4000-8000-000000000001','f4160000-0000-4000-8000-000000000001',true,'standard',true);
do $$ begin
 if coalesce((select ordering_enabled or invitations_enabled from public.trade_platform_controls where singleton),true) then raise exception 'feature gates are not closed by default'; end if;
end $$;
select set_config('request.jwt.claims','{"sub":"f1160000-0000-4000-8000-000000000002","role":"authenticated"}',true);
do $$ begin
 begin perform public.trade_order_reserve('f2160000-0000-4000-8000-000000000001','gate-runtime-order','[{"product_id":"f4160000-0000-4000-8000-000000000001","quantity":1}]'::jsonb); raise exception 'direct order RPC bypassed gate';
 exception when sqlstate '55000' then if sqlerrm<>'trade feature is disabled' then raise; end if; end;
end $$;
select set_config('request.jwt.claims','{"sub":"f1160000-0000-4000-8000-000000000001","role":"authenticated"}',true);
do $$ begin
 begin perform public.trade_invite_create('f2160000-0000-4000-8000-000000000001','gate-recipient@example.invalid','pf','Gate Recipient',repeat('a',64),now()+interval '1 day'); raise exception 'direct invite RPC bypassed gate';
 exception when sqlstate '55000' then if sqlerrm<>'trade feature is disabled' then raise; end if; end;
 begin perform public.trade_platform_set_feature('ordering',true); raise exception 'store owner changed platform gate';
 exception when sqlstate '42501' then null; end;
end $$;
rollback;
