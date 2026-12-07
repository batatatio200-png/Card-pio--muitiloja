-- Run only in TEST after applying both draft SQL files in this same rolled-back transaction.
-- Fixtures use synthetic users/stores/tables; all DDL and data are rolled back at the end.
begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values
 ('92000000-0000-0000-0000-000000000001','authenticated','authenticated','call-owner@example.invalid','',now(),'{}','{}',now(),now()),
 ('92000000-0000-0000-0000-000000000002','authenticated','authenticated','call-outsider@example.invalid','',now(),'{}','{}',now(),now()),
 ('92000000-0000-0000-0000-000000000003','authenticated','authenticated','call-kitchen@example.invalid','',now(),'{}','{}',now(),now()),
 ('92000000-0000-0000-0000-000000000004','authenticated','authenticated','call-account-waiter@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values('92000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
insert into public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published,delivery_enabled,pickup_enabled,table_service_enabled)
values
 ('92000000-0000-0000-0000-000000000011','Waiter call test','waiter-call-920','92000000-0000-0000-0000-000000000001','approved','catalog',true,true,false,true),
 ('92000000-0000-0000-0000-000000000021','Other call test','other-call-920','92000000-0000-0000-0000-000000000002','approved','catalog',true,true,false,true);
insert into public.store_tables(id,store_id,table_number,status,is_active)
values
 ('92000000-0000-0000-0000-000000000012','92000000-0000-0000-0000-000000000011',1,'available',true),
 ('92000000-0000-0000-0000-000000000013','92000000-0000-0000-0000-000000000011',2,'available',true),
 ('92000000-0000-0000-0000-000000000022','92000000-0000-0000-0000-000000000021',1,'available',true);
insert into public.store_members(store_id,user_id,role) values
 ('92000000-0000-0000-0000-000000000011','92000000-0000-0000-0000-000000000003','kitchen'),
 ('92000000-0000-0000-0000-000000000011','92000000-0000-0000-0000-000000000004','waiter');
insert into public.store_waiter_profiles(store_id,user_id,display_name,phone,active)
values('92000000-0000-0000-0000-000000000011','92000000-0000-0000-0000-000000000004','Garçom conta QA','11999998888',true);
select set_config('waiter.call.test.token',public.create_waiter_guest_access('92000000-0000-0000-0000-000000000011','Garçom QA'),true);
select set_config('table.qr.token.one',(public.get_store_table_call_qr_tokens('92000000-0000-0000-0000-000000000011')->0->>'token'),true);
select set_config('table.qr.token.two',(public.get_store_table_call_qr_tokens('92000000-0000-0000-0000-000000000011')->1->>'token'),true);
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000002',true);
select set_config('table.qr.token.other',(public.get_store_table_call_qr_tokens('92000000-0000-0000-0000-000000000021')->0->>'token'),true);
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
delete from public.platform_admins where user_id='92000000-0000-0000-0000-000000000001';

do $$begin
 if current_setting('table.qr.token.one')=current_setting('table.qr.token.two') then raise exception 'FAIL table tokens are not unique'; end if;
 if current_setting('table.qr.token.one')!~'^[0-9a-f]{64}$' then raise exception 'FAIL QR token entropy/format'; end if;
end$$;

-- Public customer must possess the exact token minted for this table.
set local role anon;
do $$declare a jsonb;b jsonb;s jsonb;begin
 a:=public.request_table_waiter_call('waiter-call-920',1,current_setting('table.qr.token.one'));
 b:=public.request_table_waiter_call('waiter-call-920',1,current_setting('table.qr.token.one'));
 s:=public.get_public_table_waiter_call_status('waiter-call-920',1,current_setting('table.qr.token.one'));
 if a->>'accepted'<>'true' or b->>'already_pending'<>'true' or s->>'pending'<>'true' or s->>'valid'<>'true' then
   raise exception 'FAIL valid per-table QR call or deduplication';
 end if;
 if (public.get_public_table_waiter_call_status('waiter-call-920',1,current_setting('table.qr.token.other'))->>'valid')<>'false' then
   raise exception 'FAIL another store QR token accepted';
 end if;
 if pg_catalog.has_table_privilege('anon','public.store_table_waiter_calls','SELECT')
    or pg_catalog.has_table_privilege('anon','public.store_table_call_qr_tokens','SELECT')
    or pg_catalog.has_table_privilege('authenticated','public.store_table_call_qr_tokens','SELECT') then
   raise exception 'FAIL anonymous direct table/token read grant';
 end if;
 if pg_catalog.has_function_privilege('anon','public.request_table_waiter_call(text,integer)','EXECUTE') then
   raise exception 'FAIL legacy number-only request overload is still executable';
 end if;
 begin perform public.request_table_waiter_call('waiter-call-920',1,current_setting('table.qr.token.two')); raise exception 'FAIL token for another table accepted';
 exception when others then if sqlerrm not like 'QR da mesa inválido.%' then raise; end if; end;
 begin perform public.request_table_waiter_call('waiter-call-920',1,current_setting('table.qr.token.other')); raise exception 'FAIL token for another store accepted';
 exception when others then if sqlerrm not like 'QR da mesa inválido.%' then raise; end if; end;
 begin perform public.request_table_waiter_call('waiter-call-920',1,''); raise exception 'FAIL missing QR token accepted';
 exception when others then if sqlerrm not like 'QR da mesa inválido.%' then raise; end if; end;
 begin perform public.request_table_waiter_call('waiter-call-920',20,current_setting('table.qr.token.one')); raise exception 'FAIL inactive table accepted';
 exception when others then if sqlerrm not like 'QR da mesa inválido.%' then raise; end if; end;
end$$;
reset role;

-- Call list and QR token retrieval are tenant/role scoped.
set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 begin j:=public.list_store_table_waiter_calls('92000000-0000-0000-0000-000000000011'); raise exception 'FAIL outsider listed calls';
 exception when others then if sqlerrm not like 'Acesso restrito à equipe autorizada%' then raise; end if; end;
 begin j:=public.get_store_table_call_qr_tokens('92000000-0000-0000-0000-000000000011'); raise exception 'FAIL outsider read QR tokens';
 exception when others then if sqlerrm not like 'Acesso restrito ao responsável/caixa%' then raise; end if; end;
end$$;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000003',true);
do $$begin
 begin perform public.list_store_table_waiter_calls('92000000-0000-0000-0000-000000000011'); raise exception 'FAIL kitchen listed calls';
 exception when others then if sqlerrm not like 'Acesso restrito à equipe autorizada%' then raise; end if; end;
 begin perform public.get_store_table_call_qr_tokens('92000000-0000-0000-0000-000000000011'); raise exception 'FAIL kitchen read QR tokens';
 exception when others then if sqlerrm not like 'Acesso restrito ao responsável/caixa%' then raise; end if; end;
end$$;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
do $$declare j jsonb;call_id uuid;begin
 j:=public.list_store_table_waiter_calls('92000000-0000-0000-0000-000000000011');
 if jsonb_array_length(j)<>1 or j->0->>'table_number'<>'1' then raise exception 'FAIL staff list'; end if;
 call_id:=(j->0->>'id')::uuid;
 begin perform public.list_store_table_waiter_calls('92000000-0000-0000-0000-000000000021'); raise exception 'FAIL owner listed another store';
 exception when others then if sqlerrm not like 'Acesso restrito à equipe autorizada%' then raise; end if; end;
 perform public.resolve_store_table_waiter_call('92000000-0000-0000-0000-000000000011',call_id);
 if jsonb_array_length(public.list_store_table_waiter_calls('92000000-0000-0000-0000-000000000011'))<>0 then raise exception 'FAIL call resolve'; end if;
 if (public.get_public_table_waiter_call_status('waiter-call-920',1,current_setting('table.qr.token.one'))->>'pending')<>'false' then raise exception 'FAIL public status after resolution'; end if;
end$$;
reset role;

-- The waiter link is allowed to construct the same stable QR, but no other store/table token.
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
select pg_sleep(0.05);
set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000004',true);
do $$declare waiter_qr text;begin
 waiter_qr:=public.waiter_account_table_call_qr_token('waiter-call-920','92000000-0000-0000-0000-000000000012');
 if waiter_qr<>current_setting('table.qr.token.one') then raise exception 'FAIL authenticated waiter QR token differs from owner QR'; end if;
 begin perform public.waiter_account_table_call_qr_token('other-call-920','92000000-0000-0000-0000-000000000022'); raise exception 'FAIL authenticated waiter obtained another store token';
 exception when others then if sqlerrm not like 'Acesso de garçom inválido%' then raise; end if; end;
end$$;
reset role;
set local role anon;
do $$declare waiter_qr text;begin
 waiter_qr:=public.waiter_guest_table_call_qr_token('waiter-call-920',current_setting('waiter.call.test.token'),'92000000-0000-0000-0000-000000000013');
 if waiter_qr<>current_setting('table.qr.token.two') then raise exception 'FAIL waiter QR token differs from owner QR'; end if;
 begin perform public.waiter_guest_table_call_qr_token('waiter-call-920','invalid-token','92000000-0000-0000-0000-000000000013'); raise exception 'FAIL invalid waiter link returned table token';
 exception when others then if sqlerrm not like 'Link do garçom removido ou inválido.%' then raise; end if; end;
end$$;
select public.request_table_waiter_call('waiter-call-920',2,current_setting('table.qr.token.two'));
do $$declare j jsonb;call_id uuid;begin
 j:=public.waiter_guest_list_table_waiter_calls('waiter-call-920',current_setting('waiter.call.test.token'));
 if jsonb_array_length(j)<>1 then raise exception 'FAIL guest waiter cannot see pending call'; end if;
 call_id:=(j->0->>'id')::uuid;
 perform public.waiter_guest_resolve_table_waiter_call('waiter-call-920',current_setting('waiter.call.test.token'),call_id);
 if jsonb_array_length(public.waiter_guest_list_table_waiter_calls('waiter-call-920',current_setting('waiter.call.test.token')))<>0 then raise exception 'FAIL guest resolve'; end if;
 begin perform public.waiter_guest_list_table_waiter_calls('waiter-call-920','invalid-token'); raise exception 'FAIL invalid guest token accepted';
 exception when others then if sqlerrm not like 'Link do garçom removido ou inválido.%' then raise; end if; end;
end$$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
do $$declare j jsonb;waiter_id uuid;begin
 j:=public.waiter_guest_admin_list('92000000-0000-0000-0000-000000000011');
 select (w->>'waiter_id')::uuid into waiter_id from jsonb_array_elements(j->'waiters') w where w->>'display_name'='Garçom QA';
 if waiter_id is null then raise exception 'FAIL cannot locate fixture waiter'; end if;
 perform public.revoke_waiter_guest_access('92000000-0000-0000-0000-000000000011',waiter_id);
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.waiter_guest_list_table_waiter_calls('waiter-call-920',current_setting('waiter.call.test.token')); raise exception 'FAIL revoked guest token accepted';
 exception when others then if sqlerrm not like 'Link do garçom removido ou inválido.%' then raise; end if; end;
end$$;
reset role;
-- Fixture clock adjustment: simulate passage beyond the server-side cooldown.
update public.store_table_waiter_calls set requested_at=now()-interval '31 seconds'
 where store_id='92000000-0000-0000-0000-000000000011' and table_id='92000000-0000-0000-0000-000000000013';
set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
select public.open_store_table('92000000-0000-0000-0000-000000000013');
do $$declare j jsonb;begin
 j:=public.request_table_waiter_call('waiter-call-920',2,current_setting('table.qr.token.two'));
 if j->>'accepted'<>'true' or (public.get_public_table_waiter_call_status('waiter-call-920',2,current_setting('table.qr.token.two'))->>'pending')<>'true' then
   raise exception 'FAIL call must be pending before table release';
 end if;
end$$;
select public.close_store_table('92000000-0000-0000-0000-000000000013');
do $$begin
 if (public.get_public_table_waiter_call_status('waiter-call-920',2,current_setting('table.qr.token.two'))->>'pending')<>'false' then raise exception 'FAIL pending call not retired on release'; end if;
end$$;
reset role;
select 'PASS: per-table QR token validation, cross-table/store and missing-token denial, private token table, owner/cashier access boundary, guest waiter QR access, call roles, dedupe/revocation, and table-release cleanup; rollback.' AS result;
rollback;
