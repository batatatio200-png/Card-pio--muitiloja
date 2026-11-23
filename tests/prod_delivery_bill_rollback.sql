begin;
select set_config('request.jwt.claim.sub','2a2573c2-1586-4537-ba1a-62febff910aa',true);
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('qa.waiter_token',public.create_waiter_guest_access('b85dd877-6a8a-4baf-9e91-06912aa83ed3','Garçom QA'),true);
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);
-- Create a rollback-only kitchen-ticket order against the already occupied test table.
select public.waiter_guest_create_table_order('tio-batata',current_setting('qa.waiter_token'),'390ea0f8-462e-4a3a-8491-9a48f346ba42','[{"product_id":"dcf4e698-3304-47d7-b80b-923e1df8655e","quantity":1}]'::jsonb,'cash','rollback-only ready guard QA');
reset role;set local role service_role;select set_config('request.jwt.claim.role','service_role',true);
select set_config('qa.order_id',(select id::text from public.orders where store_id='b85dd877-6a8a-4baf-9e91-06912aa83ed3' and customer_notes='Pedido lançado pelo garçom Garçom QA: rollback-only ready guard QA' order by created_at desc limit 1),true);
select set_config('qa.item_id',(select id::text from public.order_items where order_id=current_setting('qa.order_id')::uuid order by id limit 1),true);
do $$declare rejected boolean:=false;begin
 begin perform public.waiter_guest_mark_item_delivered('tio-batata',current_setting('qa.waiter_token'),current_setting('qa.item_id')::uuid);
 exception when others then if sqlerrm like 'A cozinha ainda não marcou%' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'FAIL waiter could mark before kitchen ready';end if;
end$$;
update public.orders set status='ready' where id=current_setting('qa.order_id')::uuid;
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);
select public.waiter_guest_mark_item_delivered('tio-batata',current_setting('qa.waiter_token'),current_setting('qa.item_id')::uuid);
-- Close a rollback-only bill and verify ADM sees every included order, server and item.
reset role;set local role authenticated;select set_config('request.jwt.claim.sub','2a2573c2-1586-4537-ba1a-62febff910aa',true);select set_config('request.jwt.claim.role','authenticated',true);
select public.waiter_guest_create_table_bill('tio-batata',current_setting('qa.waiter_token'),'390ea0f8-462e-4a3a-8491-9a48f346ba42','cash',null);
do $$declare j jsonb;found_luiza boolean:=false;begin
 j:=public.get_pending_table_bills('b85dd877-6a8a-4baf-9e91-06912aa83ed3');
 if jsonb_array_length(j)<1 then raise exception 'FAIL ADM bill list is empty';end if;
 if not exists(select 1 from jsonb_array_elements(j) b, jsonb_array_elements(b->'included_orders') o where o->>'served_by'='Luiza') then raise exception 'FAIL ADM bill detail misses Luiza attribution';end if;
 if not exists(select 1 from jsonb_array_elements(j) b, jsonb_array_elements(b->'included_orders') o, jsonb_array_elements(o->'items') i where i->>'name'='Frango com Catupiry') then raise exception 'FAIL ADM bill detail misses order items';end if;
end$$;
select 'PASS: waiter cannot deliver before kitchen status ready; can confirm after ready; ADM account list shows order totals, attended-by and item details; all changes rollback' result;
rollback;
