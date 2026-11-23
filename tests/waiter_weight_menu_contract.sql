-- Run only in TEST after waiter_roles_tables_items_stage1. All fixtures roll back.
begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values ('91000000-0000-0000-0000-000000000001','authenticated','authenticated','weight-owner@example.invalid','',now(),'{}','{}',now(),now()),('91000000-0000-0000-0000-000000000002','authenticated','authenticated','weight-waiter@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values ('91000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000001',true);
insert into public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published,delivery_enabled,pickup_enabled,table_service_enabled) values ('91000000-0000-0000-0000-000000000011','Waiter weight test','waiter-weight-910','91000000-0000-0000-0000-000000000001','approved','catalog',true,false,false,true);
insert into public.store_tables(id,store_id,table_number,status,is_active) values ('91000000-0000-0000-0000-000000000012','91000000-0000-0000-0000-000000000011',1,'available',true);
insert into public.products(id,store_id,name,description,price,is_available,sale_type) values ('91000000-0000-0000-0000-000000000015','91000000-0000-0000-0000-000000000011','Produto de teste por kg','',89,true,'weight');
set local role authenticated;
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000001',true);
select set_config('weight.test.invite',public.create_waiter_invite('91000000-0000-0000-0000-000000000011'),true);
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000002',true);
select public.claim_waiter_invite('waiter-weight-910',current_setting('weight.test.invite'),'Garçom Peso','11999990000');
do $$declare j jsonb;begin j:=public.waiter_claimed_context('waiter-weight-910');if not exists(select 1 from jsonb_array_elements(j->'products') p where p->>'sale_type'='weight' and p->>'id'='91000000-0000-0000-0000-000000000015' and (p->>'price')::numeric=89) then raise exception 'FAIL weight product missing from waiter menu';end if;end$$;
select 'PASS: available weight product returned in restricted waiter context; transaction rolled back.' result;
rollback;
