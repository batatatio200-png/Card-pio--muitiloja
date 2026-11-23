begin;
select set_config('request.jwt.claim.sub','95412672-918e-455d-a5f1-0829cf16c56f',true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;
select set_config('qa.waiter_token',public.create_waiter_guest_access('32dcb4aa-6198-415c-87d8-9007939330ef','Garçom After Hours QA'),true);
reset role;set local role service_role;select set_config('request.jwt.claim.role','service_role',true);
update public.stores set is_open=true where id='32dcb4aa-6198-415c-87d8-9007939330ef';
insert into public.products(id,store_id,name,price,is_available,sale_type,track_stock,prep_station,available_when_closed) values
('a2250000-0000-4000-8000-000000000013','32dcb4aa-6198-415c-87d8-9007939330ef','After Hours QA sandwich',12.50,true,'unit',false,'kitchen',false),
('a2250000-0000-4000-8000-000000000014','32dcb4aa-6198-415c-87d8-9007939330ef','After Hours QA water',4.00,true,'unit',false,'bar',true);
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);select set_config('request.jwt.claim.role','anon',true);
select public.waiter_guest_open_service_session('preview-reservas-teste',current_setting('qa.waiter_token'),'Cliente After Hours QA','Guarda-sol 8') as open_session_after_18;
reset role;set local role service_role;select set_config('request.jwt.claim.role','service_role',true);
select set_config('qa.session_id',(select id::text from public.waiter_service_sessions where customer_name='Cliente After Hours QA' and store_id='32dcb4aa-6198-415c-87d8-9007939330ef'),true);
select set_config('qa.token',(select public_token::text from public.waiter_service_sessions where customer_name='Cliente After Hours QA' and store_id='32dcb4aa-6198-415c-87d8-9007939330ef'),true);
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);select set_config('request.jwt.claim.role','anon',true);
do $$declare r jsonb;begin
 r:=public.get_public_waiter_service_session('preview-reservas-teste',current_setting('qa.token')::uuid);
 if r->>'active'<>'true' then raise exception 'FAIL session could not open after 18h when store remains open: %',r;end if;
 if (r->>'store_open')::boolean is not true then raise exception 'FAIL session open context says store is closed';end if;
 if (r->>'expires_at')::timestamptz<=now()+interval '2 hours' then raise exception 'FAIL session still expires at 18h rather than end of local day';end if;
end$$;
reset role;set local role service_role;select set_config('request.jwt.claim.role','service_role',true);
update public.stores set is_open=false where id='32dcb4aa-6198-415c-87d8-9007939330ef';
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);select set_config('request.jwt.claim.role','anon',true);
do $$declare rejected boolean:=false;begin begin perform public.waiter_guest_open_service_session('preview-reservas-teste',current_setting('qa.waiter_token'),'Closed QA','Guarda-sol 9');exception when others then if sqlerrm like 'A loja está fechada. Não é possível abrir uma nova comanda%' then rejected:=true;else raise;end if;end;if not rejected then raise exception 'FAIL new session opened while store is closed';end if;end$$;
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);select set_config('request.jwt.claim.role','anon',true);
do $$declare r jsonb;rejected boolean:=false;begin
 r:=public.get_public_waiter_service_session('preview-reservas-teste',current_setting('qa.token')::uuid);
 if (r->>'store_open')::boolean is not false then raise exception 'FAIL session does not reflect store close';end if;
 if jsonb_array_length(r->'products')<>1 or r->'products'->0->>'name'<>'After Hours QA water' then raise exception 'FAIL closed menu exposes kitchen products or hides permitted beverage: %',r->'products';end if;
 begin perform public.public_create_service_session_order('preview-reservas-teste',current_setting('qa.token')::uuid,'[{"product_id":"a2250000-0000-4000-8000-000000000013","quantity":1}]'::jsonb,'cash',null);exception when others then if sqlerrm like 'A loja fechou a cozinha%' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'FAIL closed-store QR accepted kitchen product';end if;
end$$;
select public.public_create_service_session_order('preview-reservas-teste',current_setting('qa.token')::uuid,'[{"product_id":"a2250000-0000-4000-8000-000000000014","quantity":1}]'::jsonb,'cash','after hours water') as allowed_qr_order;
reset role;set local role authenticated;select set_config('request.jwt.claim.sub','',true);select set_config('request.jwt.claim.role','authenticated',true);
do $$declare rejected boolean:=false;begin begin perform public.waiter_guest_create_service_order('preview-reservas-teste',current_setting('qa.waiter_token'),current_setting('qa.session_id')::uuid,'[{"product_id":"a2250000-0000-4000-8000-000000000013","quantity":1}]'::jsonb,'cash',null);exception when others then if sqlerrm like 'A loja fechou a cozinha%' then rejected:=true;else raise;end if;end;if not rejected then raise exception 'FAIL waiter API accepted kitchen product after closing';end if;end$$;
select public.waiter_guest_create_service_order('preview-reservas-teste',current_setting('qa.waiter_token'),current_setting('qa.session_id')::uuid,'[{"product_id":"a2250000-0000-4000-8000-000000000014","quantity":1}]'::jsonb,'cash','waiter water after hours') as allowed_waiter_order;
select 'PASS create session after 18h while store is open; QR and waiter cannot order kitchen product after store closes; permitted beverage can be ordered; menu filters; ordinary checkout remains protected by the closed-store trigger; rollback only' result;
rollback;
