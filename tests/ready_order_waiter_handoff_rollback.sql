begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values ('95000000-0000-0000-0000-000000000001','authenticated','authenticated','handoff-owner@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values ('95000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','95000000-0000-0000-0000-000000000001',true);
insert into public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published,delivery_enabled,pickup_enabled,table_service_enabled) values ('95000000-0000-0000-0000-000000000011','Handoff rollback','handoff-950','95000000-0000-0000-0000-000000000001','approved','catalog',true,true,false,true);
insert into public.store_tables(id,store_id,table_number,status,is_active) values ('95000000-0000-0000-0000-000000000012','95000000-0000-0000-0000-000000000011',1,'available',true);
insert into public.products(id,store_id,name,description,price,is_available,sale_type) values ('95000000-0000-0000-0000-000000000013','95000000-0000-0000-0000-000000000011','Handoff item','',12,true,'unit');
set local role authenticated;
select set_config('request.jwt.claim.sub','95000000-0000-0000-0000-000000000001',true);
select set_config('handoff.token_one',public.create_waiter_guest_access('95000000-0000-0000-0000-000000000011','Garçom Um'),true);
select set_config('handoff.token_two',public.create_waiter_guest_access('95000000-0000-0000-0000-000000000011','Garçom Dois'),true);
do $$declare j jsonb;begin
 j:=public.waiter_guest_admin_list('95000000-0000-0000-0000-000000000011');
 perform set_config('handoff.waiter_one',(select w->>'waiter_id' from jsonb_array_elements(j->'waiters') w where w->>'display_name'='Garçom Um'),true);
 perform set_config('handoff.waiter_two',(select w->>'waiter_id' from jsonb_array_elements(j->'waiters') w where w->>'display_name'='Garçom Dois'),true);
end$$;
reset role;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
select public.waiter_guest_open_table('handoff-950',current_setting('handoff.token_one'),'95000000-0000-0000-0000-000000000012');
do $$declare j jsonb;begin
 j:=public.waiter_guest_create_table_order('handoff-950',current_setting('handoff.token_one'),'95000000-0000-0000-0000-000000000012','[{"product_id":"95000000-0000-0000-0000-000000000013","quantity":1}]'::jsonb,'cash',null);
 perform set_config('handoff.order',j->>'order_id',true);
end$$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','95000000-0000-0000-0000-000000000001',true);
select public.update_order_status(current_setting('handoff.order')::uuid,'ready',null);
select public.assign_ready_table_order(current_setting('handoff.order')::uuid,current_setting('handoff.waiter_two')::uuid,null);
-- A second assignment to another waiter is visible only to that selected waiter.
set local role anon;
do $$declare j jsonb;begin
 j:=public.waiter_guest_assigned_ready_orders('handoff-950',current_setting('handoff.token_one'));if jsonb_array_length(j)<>0 then raise exception 'FAIL unassigned waiter sees task';end if;
 j:=public.waiter_guest_assigned_ready_orders('handoff-950',current_setting('handoff.token_two'));if jsonb_array_length(j)<>1 or j->0->>'assigned_waiter_name'<>'Garçom Dois' then raise exception 'FAIL assigned queue';end if;
 begin perform public.waiter_guest_pickup_ready_order('handoff-950',current_setting('handoff.token_one'),current_setting('handoff.order')::uuid);raise exception 'FAIL other waiter pickup';exception when others then if sqlerrm not like 'Este pedido não foi liberado para você.%' then raise;end if;end;
 perform public.waiter_guest_pickup_ready_order('handoff-950',current_setting('handoff.token_two'),current_setting('handoff.order')::uuid);
 j:=public.waiter_guest_assigned_ready_orders('handoff-950',current_setting('handoff.token_two'));if j->0->>'picked_up_by_name'<>'Garçom Dois' or j->0->>'picked_up_at' is null then raise exception 'FAIL pickup audit';end if;
 begin perform public.waiter_guest_handoff_ready_order('handoff-950',current_setting('handoff.token_one'),current_setting('handoff.order')::uuid);raise exception 'FAIL wrong waiter handoff';exception when others then if sqlerrm not like 'Este pedido não foi liberado para você.%' then raise;end if;end;
 perform public.waiter_guest_handoff_ready_order('handoff-950',current_setting('handoff.token_two'),current_setting('handoff.order')::uuid);
 j:=public.waiter_guest_table_orders('handoff-950',current_setting('handoff.token_two'),'95000000-0000-0000-0000-000000000012');if j->0->>'status'<>'delivered' or j->0->'items'->0->>'service_status'<>'delivered' or j->0->'items'->0->>'delivered_by_display_name'<>'Garçom Dois' then raise exception 'FAIL handoff status/item audit';end if;
 perform public.waiter_guest_handoff_ready_order('handoff-950',current_setting('handoff.token_two'),current_setting('handoff.order')::uuid);
end$$;
-- Release another ready order to every active waiter; first atomic claim wins.
reset role;
set local role anon;
do $$declare j jsonb;begin
 j:=public.waiter_guest_create_table_order('handoff-950',current_setting('handoff.token_one'),'95000000-0000-0000-0000-000000000012','[{"product_id":"95000000-0000-0000-0000-000000000013","quantity":1}]'::jsonb,'cash',null);
 perform set_config('handoff.pool_order',j->>'order_id',true);
end$$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','95000000-0000-0000-0000-000000000001',true);
select public.update_order_status(current_setting('handoff.pool_order')::uuid,'ready',null);
select public.assign_ready_table_order(current_setting('handoff.pool_order')::uuid,null,null);
set local role anon;
do $$declare a jsonb;b jsonb;begin
 a:=public.waiter_guest_assigned_ready_orders('handoff-950',current_setting('handoff.token_one'));
 b:=public.waiter_guest_assigned_ready_orders('handoff-950',current_setting('handoff.token_two'));
 if not exists(select 1 from jsonb_array_elements(a) x where x->>'id'=current_setting('handoff.pool_order') and x->>'available_to_all'='true') then raise exception 'FAIL first waiter cannot see pool order';end if;
 if not exists(select 1 from jsonb_array_elements(b) x where x->>'id'=current_setting('handoff.pool_order') and x->>'available_to_all'='true') then raise exception 'FAIL second waiter cannot see pool order';end if;
 perform public.waiter_guest_claim_ready_order('handoff-950',current_setting('handoff.token_one'),current_setting('handoff.pool_order')::uuid);
 begin perform public.waiter_guest_claim_ready_order('handoff-950',current_setting('handoff.token_two'),current_setting('handoff.pool_order')::uuid);raise exception 'FAIL two waiters claimed same order';exception when others then if sqlerrm not like 'Outro garçom já pegou este pedido%' then raise;end if;end;
 a:=public.waiter_guest_assigned_ready_orders('handoff-950',current_setting('handoff.token_one'));
 b:=public.waiter_guest_assigned_ready_orders('handoff-950',current_setting('handoff.token_two'));
 if not exists(select 1 from jsonb_array_elements(a) x where x->>'id'=current_setting('handoff.pool_order') and x->>'picked_up_by_name'='Garçom Um' and x->>'available_to_all'='false') then raise exception 'FAIL winning waiter not assigned';end if;
 if exists(select 1 from jsonb_array_elements(b) x where x->>'id'=current_setting('handoff.pool_order')) then raise exception 'FAIL claimed order still visible to other waiter';end if;
end$$;
select 'PASS: selected waiter restriction, broadcast visibility, atomic first claim, pickup and delivery audit; rollback' result;
rollback;
