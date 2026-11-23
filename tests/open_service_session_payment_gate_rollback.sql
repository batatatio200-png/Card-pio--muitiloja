begin;
-- Use the existing TEST preview store, owner and a synthetic item; all changes roll back.
select set_config('request.jwt.claim.sub','95412672-918e-455d-a5f1-0829cf16c56f',true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;
select set_config('qa.waiter_token',public.create_waiter_guest_access('32dcb4aa-6198-415c-87d8-9007939330ef','Garçom Comanda QA'),true);
select set_config('qa.kitchen_id','a2250000-0000-4000-8000-000000000021',true);
reset role;set local role service_role;select set_config('request.jwt.claim.role','service_role',true);
insert into public.products(id,store_id,name,price,is_available,sale_type,track_stock) values('a2250000-0000-4000-8000-000000000013','32dcb4aa-6198-415c-87d8-9007939330ef','Open tab QA cola',12.50,true,'unit',false);
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);
reset role;set local role service_role;select set_config('request.jwt.claim.role','service_role',true);
select set_config('qa.guest_id',(select id::text from public.store_guest_waiters where store_id='32dcb4aa-6198-415c-87d8-9007939330ef' and token_hash=extensions.digest(current_setting('qa.waiter_token'),'sha256') and revoked_at is null limit 1),true);
insert into public.waiter_service_sessions(id,store_id,customer_name,location_reference,created_by_guest_waiter_id,created_by_name,status,expires_at) values('a2250000-0000-4000-8000-000000000031','32dcb4aa-6198-415c-87d8-9007939330ef','Cliente Avulso QA','Guarda-sol 12',current_setting('qa.guest_id')::uuid,'Garçom Comanda QA','open',now()+interval '1 day');
select set_config('qa.session','a2250000-0000-4000-8000-000000000031',true);
select set_config('qa.session_token',(select public_token::text from public.waiter_service_sessions where id=current_setting('qa.session')::uuid),true);
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);select set_config('request.jwt.claim.role','anon',true);
do $$declare j jsonb;begin
 j:=public.get_public_waiter_service_session('preview-reservas-teste',current_setting('qa.session_token')::uuid);
 if j->>'active'<>'true' or j->>'customer_name'<>'Cliente Avulso QA' or j->>'reference'<>'Guarda-sol 12' then raise exception 'FAIL public QR session context: %',j;end if;
end$$;
select set_config('qa.order',(public.waiter_guest_create_service_order('preview-reservas-teste',current_setting('qa.waiter_token'),current_setting('qa.session')::uuid,'[{"product_id":"a2250000-0000-4000-8000-000000000013","quantity":1}]'::jsonb,'pix','pedido do garçom')::text),true);
select set_config('qa.order_id',(current_setting('qa.order')::jsonb->>'order_id'),true);
-- One customer-side additional order is accepted through the optional QR, remains unpaid.
select set_config('qa.qr_order',(public.public_create_service_session_order('preview-reservas-teste',current_setting('qa.session_token')::uuid,'[{"product_id":"a2250000-0000-4000-8000-000000000013","quantity":2}]'::jsonb,'card_machine','pedido adicional do cliente')::text),true);
select set_config('qa.qr_order_id',(current_setting('qa.qr_order')::jsonb->>'order_id'),true);
reset role;set local role service_role;select set_config('request.jwt.claim.role','service_role',true);
do $$declare g uuid;w uuid;sid uuid;begin select id into g from public.store_guest_waiters where store_id='32dcb4aa-6198-415c-87d8-9007939330ef' and token_hash=extensions.digest(current_setting('qa.waiter_token'),'sha256');select assigned_waiter_guest_id,assigned_waiter_user_id,service_session_id into g,w,sid from public.orders where id=current_setting('qa.qr_order_id')::uuid;if g is null or w is not null or sid<>current_setting('qa.session')::uuid then raise exception 'FAIL client QR order was not routed to originating waiter and session';end if;end$$;
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);select set_config('request.jwt.claim.role','anon',true);
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);select set_config('request.jwt.claim.role','anon',true);
select public.waiter_guest_report_service_order_payment('preview-reservas-teste',current_setting('qa.waiter_token'),current_setting('qa.order_id')::uuid,'William QA',12.50,'Pix recebido no comprovante') as payment_report;
reset role;set local role service_role;select set_config('request.jwt.claim.role','service_role',true);
update public.orders set service_payment_reported_amount=12.49 where id=current_setting('qa.order_id')::uuid;
reset role;set local role authenticated;select set_config('request.jwt.claim.sub','95412672-918e-455d-a5f1-0829cf16c56f',true);select set_config('request.jwt.claim.role','authenticated',true);
do $$declare rejected boolean:=false;begin
 begin perform public.confirm_service_session_order_payment(current_setting('qa.order_id')::uuid);exception when others then if sqlerrm like 'Valor informado%' then rejected:=true;else raise;end if;end;if not rejected then raise exception 'FAIL ADM confirmed an amount different from order total';end if;
end$$;
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);select set_config('request.jwt.claim.role','anon',true);
select public.waiter_guest_report_service_order_payment('preview-reservas-teste',current_setting('qa.waiter_token'),current_setting('qa.order_id')::uuid,'William QA',12.50,'Pix recebido no comprovante') as payment_report_corrected;
reset role;set local role service_role;select set_config('request.jwt.claim.role','service_role',true);
update public.store_members set role='kitchen' where store_id='32dcb4aa-6198-415c-87d8-9007939330ef' and user_id='95412672-918e-455d-a5f1-0829cf16c56f';
reset role;set local role authenticated;select set_config('request.jwt.claim.sub','95412672-918e-455d-a5f1-0829cf16c56f',true);select set_config('request.jwt.claim.role','authenticated',true);
do $$declare rejected boolean:=false;begin
 begin perform public.update_order_status(current_setting('qa.order_id')::uuid,'preparing',null);
 exception when others then if sqlerrm like 'Aguarde o ADM confirmar o pagamento%' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'FAIL unpaid standalone order reached kitchen';end if;
end$$;
reset role;set local role service_role;select set_config('request.jwt.claim.role','service_role',true);
update public.store_members set role='owner' where store_id='32dcb4aa-6198-415c-87d8-9007939330ef' and user_id='95412672-918e-455d-a5f1-0829cf16c56f';
reset role;set local role authenticated;select set_config('request.jwt.claim.sub','95412672-918e-455d-a5f1-0829cf16c56f',true);select set_config('request.jwt.claim.role','authenticated',true);
do $$declare rejected boolean:=false;begin begin perform public.update_order_payment_status(current_setting('qa.order_id')::uuid,'paid');exception when others then if sqlerrm like 'Para liberar comanda avulsa%' then rejected:=true;else raise;end if;end;if not rejected then raise exception 'FAIL generic pay function bypassed session payment confirmation';end if;end$$;
select public.confirm_service_session_order_payment(current_setting('qa.order_id')::uuid) as adm_confirm;
do $$declare s text;p text;n text;a numeric;begin select status,payment_status,service_payment_payer_name,service_payment_reported_amount into s,p,n,a from public.orders where id=current_setting('qa.order_id')::uuid;if s<>'confirmed' or p<>'paid' or n<>'William QA' or a<>12.50 then raise exception 'FAIL payment confirm data/status: %,%,%,%',s,p,n,a;end if;end$$;
select public.update_order_status(current_setting('qa.order_id')::uuid,'preparing',null) as prep_after_pay;
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);
select public.waiter_guest_close_service_session('preview-reservas-teste',current_setting('qa.waiter_token'),current_setting('qa.session')::uuid);
do $$declare j jsonb;rejected boolean:=false;begin
 j:=public.get_public_waiter_service_session('preview-reservas-teste',current_setting('qa.session_token')::uuid);
 if j->>'active'<>'false' then raise exception 'FAIL closed QR still accepts orders: %',j;end if;
 begin perform public.public_create_service_session_order('preview-reservas-teste',current_setting('qa.session_token')::uuid,'[{"product_id":"a2250000-0000-4000-8000-000000000013","quantity":1}]'::jsonb,'cash',null);exception when others then if sqlerrm like 'Esta comanda encerrou%' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'FAIL closed QR accepted a new order';end if;
end$$;
-- Expiration at 18:00 closes the QR lazily and prevents any late order.
reset role;set local role service_role;select set_config('request.jwt.claim.role','service_role',true);
insert into public.waiter_service_sessions(id,store_id,customer_name,location_reference,created_by_guest_waiter_id,created_by_name,status,expires_at) values('a2250000-0000-4000-8000-000000000032','32dcb4aa-6198-415c-87d8-9007939330ef','Expired QA','Guarda-sol 13',current_setting('qa.guest_id')::uuid,'Garçom Comanda QA','open',now()-interval '1 minute');
select set_config('qa.expired_token',(select public_token::text from public.waiter_service_sessions where id='a2250000-0000-4000-8000-000000000032'),true);
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);select set_config('request.jwt.claim.role','anon',true);
do $$declare j jsonb;rejected boolean:=false;begin
 j:=public.get_public_waiter_service_session('preview-reservas-teste',current_setting('qa.expired_token')::uuid);
 if j->>'active'<>'false' or j->>'reason' not ilike '%18h%' then raise exception 'FAIL expired session remained available: %',j;end if;
 begin perform public.public_create_service_session_order('preview-reservas-teste',current_setting('qa.expired_token')::uuid,'[{"product_id":"a2250000-0000-4000-8000-000000000013","quantity":1}]'::jsonb,'cash',null);exception when others then if sqlerrm like 'Esta comanda encerrou%' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'FAIL expired QR accepted new order';end if;
end$$;
-- When this suite runs after the local cutoff, the public opener must reject creation.
do $$declare rejected boolean:=false;begin
 if (now() at time zone 'America/Sao_Paulo')::time>=time '18:00' then
  begin perform public.waiter_guest_open_service_session('preview-reservas-teste',current_setting('qa.waiter_token'),'After 18 QA','Guarda-sol 14');exception when others then if sqlerrm like 'Comandas avulsas podem ser abertas até as 18h%' then rejected:=true;else raise;end if;end;
  if not rejected then raise exception 'FAIL waiter could open a new session after 18h';end if;
 end if;
end$$;
select 'PASS standalone QR routes customer orders to originating waiter; exact ADM confirmation; mismatch rejected; prep blocked until payment; closed/expired QR denies new orders; after-18h opener rejected; rollback-only' result;
rollback;
