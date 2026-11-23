begin;
select set_config('request.jwt.claim.role','service_role',true);
select set_config('qa.store_id',(select id::text from public.stores where slug='preview-reservas-teste'),true);
select set_config('qa.user_id','95412672-918e-455d-a5f1-0829cf16c56f',true);
select set_config('qa.waiter_id',gen_random_uuid()::text,true);
select set_config('qa.order_number',(100000+floor(random()*800000))::int::text,true);
update public.store_tables set status='occupied',occupied_since=now() where id='5d2e5487-47f3-4d3e-8796-4260e9ef1621';
insert into public.store_guest_waiters(id,store_id,display_name,token_hash,created_by) values(current_setting('qa.waiter_id')::uuid,current_setting('qa.store_id')::uuid,'Final delivery QA',extensions.digest('final-delivery-token','sha256'),current_setting('qa.user_id')::uuid);
insert into public.orders(id,store_id,order_number,customer_name,customer_phone,status,payment_method,payment_status,fulfillment,table_number,subtotal,total,assigned_waiter_guest_id,assigned_waiter_name)
values('c3000000-0000-4000-8000-000000000001',current_setting('qa.store_id')::uuid,current_setting('qa.order_number')::int,'Final QA Customer','00000000','ready','cash','paid','table','1',12,12,current_setting('qa.waiter_id')::uuid,'Final delivery QA');
insert into public.order_items(id,store_id,order_id,product_name_snapshot,unit_price,quantity,line_total,service_status,prep_station,quantity_unit)
values('c3000000-0000-4000-8000-000000000011',current_setting('qa.store_id')::uuid,'c3000000-0000-4000-8000-000000000001','QA Item A',6,1,6,'pending','general','unit'),
('c3000000-0000-4000-8000-000000000012',current_setting('qa.store_id')::uuid,'c3000000-0000-4000-8000-000000000001','QA Item B',6,1,6,'pending','general','unit');
reset role;set local role service_role;select set_config('request.jwt.claim.role','service_role',true);
do $$declare r jsonb;live jsonb;begin
 r:=public.waiter_guest_mark_item_delivered('preview-reservas-teste','final-delivery-token','c3000000-0000-4000-8000-000000000011');
 if r->>'order_delivered'<>'false' then raise exception 'FAIL order must remain active while one item is pending: %',r;end if;
 if (select status from public.orders where id='c3000000-0000-4000-8000-000000000001')<>'ready' then raise exception 'FAIL order left Ready before all items delivered';end if;
 r:=public.waiter_guest_mark_item_delivered('preview-reservas-teste','final-delivery-token','c3000000-0000-4000-8000-000000000012');
 if r->>'order_delivered'<>'true' then raise exception 'FAIL final item should complete order: %',r;end if;
 if (select status from public.orders where id='c3000000-0000-4000-8000-000000000001')<>'delivered' then raise exception 'FAIL final item did not set delivered status';end if;
 if (select waiter_handed_off_by_name from public.orders where id='c3000000-0000-4000-8000-000000000001')<>'Final delivery QA' then raise exception 'FAIL order delivery actor missing';end if;
 live:=public.waiter_guest_assigned_ready_orders('preview-reservas-teste','final-delivery-token');
 if exists(select 1 from jsonb_array_elements(live) e where e->>'id'='c3000000-0000-4000-8000-000000000001') then raise exception 'FAIL delivered order still present in active queue';end if;
 r:=public.waiter_guest_delivered_order_history('preview-reservas-teste','final-delivery-token');
 if not exists(select 1 from jsonb_array_elements(r) e where e->>'id'='c3000000-0000-4000-8000-000000000001') then raise exception 'FAIL delivered order missing from history';end if;
end$$;
select 'PASS order remains Ready until last item; final waiter item changes order to Delivered, removes it from active queue, and adds it to history; rollback only' result;
rollback;
