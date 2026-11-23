begin;
select set_config('request.jwt.claim.role','service_role',true);
update public.stores set pickup_enabled=true where slug='preview-reservas-teste';
select set_config('qa.store_id',(select id::text from public.stores where slug='preview-reservas-teste'),true);
select set_config('qa.user_id','95412672-918e-455d-a5f1-0829cf16c56f',true);
select set_config('qa.waiter_id',gen_random_uuid()::text,true);
select set_config('qa.other_waiter_id',gen_random_uuid()::text,true);
select set_config('qa.order_number',(100000+floor(random()*800000))::int::text,true);
insert into public.store_guest_waiters(id,store_id,display_name,token_hash,created_by) values(current_setting('qa.waiter_id')::uuid,current_setting('qa.store_id')::uuid,'History QA waiter',extensions.digest('history-qa-token','sha256'),current_setting('qa.user_id')::uuid),(current_setting('qa.other_waiter_id')::uuid,current_setting('qa.store_id')::uuid,'Other History QA waiter',extensions.digest('history-qa-other','sha256'),current_setting('qa.user_id')::uuid);
insert into public.orders(id,store_id,order_number,customer_name,customer_phone,status,payment_method,payment_status,fulfillment,subtotal,total,assigned_waiter_guest_id,waiter_handed_off_by_guest_id,waiter_handed_off_by_name,waiter_handed_off_at)
values('c2000000-0000-4000-8000-000000000001',current_setting('qa.store_id')::uuid,current_setting('qa.order_number')::int,'History QA Customer','00000000','delivered','cash','paid','pickup',5,5,current_setting('qa.waiter_id')::uuid,current_setting('qa.waiter_id')::uuid,'History QA waiter',now()),
('c2000000-0000-4000-8000-000000000002',current_setting('qa.store_id')::uuid,current_setting('qa.order_number')::int+1,'Other History QA Customer','00000000','delivered','cash','paid','pickup',6,6,current_setting('qa.other_waiter_id')::uuid,current_setting('qa.other_waiter_id')::uuid,'Other History QA waiter',now());
reset role;set local role anon;select set_config('request.jwt.claim.role','anon',true);
do $$declare j jsonb;begin
 j:=public.waiter_guest_delivered_order_history('preview-reservas-teste','history-qa-token');
 if jsonb_array_length(j)<>1 then raise exception 'FAIL history should only return delivered orders assigned to this QR waiter: %',j;end if;
 if j->0->>'customer_name'<>'History QA Customer' or j->0->>'waiter_handed_off_by_name'<>'History QA waiter' then raise exception 'FAIL expected historical order identity missing: %',j->0;end if;
 if (j->0->>'order_number')::integer<>current_setting('qa.order_number')::integer then raise exception 'FAIL wrong order escaped history scope';end if;
end$$;
select 'PASS guest waiter history is correctly scoped, displays delivery actor, and isolated fixtures roll back' result;
rollback;
