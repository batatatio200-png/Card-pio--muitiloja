-- Run only in TEST after applying supabase/drafts/table_waiter_calls.draft.sql in the same rolled-back transaction.
-- Every fixture and call is rolled back at the end.
begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values
 ('92000000-0000-0000-0000-000000000001','authenticated','authenticated','call-owner@example.invalid','',now(),'{}','{}',now(),now()),
 ('92000000-0000-0000-0000-000000000002','authenticated','authenticated','call-outsider@example.invalid','',now(),'{}','{}',now(),now()),
 ('92000000-0000-0000-0000-000000000003','authenticated','authenticated','call-kitchen@example.invalid','',now(),'{}','{}',now(),now());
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
insert into public.store_members(store_id,user_id,role) values('92000000-0000-0000-0000-000000000011','92000000-0000-0000-0000-000000000003','kitchen');
select set_config('waiter.call.test.token',public.create_waiter_guest_access('92000000-0000-0000-0000-000000000011','Garçom QA'),true);
delete from public.platform_admins where user_id='92000000-0000-0000-0000-000000000001';

-- Public customer can create only an active table call. Repeat request is idempotent.
set local role anon;
do $$declare a jsonb;b jsonb;s jsonb;begin
 a:=public.request_table_waiter_call('waiter-call-920',1);
 b:=public.request_table_waiter_call('waiter-call-920',1);
 s:=public.get_public_table_waiter_call_status('waiter-call-920',1);
 if a->>'accepted'<>'true' or b->>'already_pending'<>'true' or s->>'pending'<>'true' then
   raise exception 'FAIL public table call or deduplication';
 end if;
 if pg_catalog.has_table_privilege('anon','public.store_table_waiter_calls','SELECT') then
   raise exception 'FAIL anonymous direct read grant';
 end if;
 begin perform public.request_table_waiter_call('waiter-call-920',20); raise exception 'FAIL inactive table accepted';
 exception when others then if sqlerrm not like 'Mesa ativa não encontrada.%' then raise; end if; end;
end$$;
reset role;

-- A staff member may see and resolve only calls in their own store.
set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 begin j:=public.list_store_table_waiter_calls('92000000-0000-0000-0000-000000000011'); raise exception 'FAIL outsider listed calls';
 exception when others then if sqlerrm not like 'Acesso restrito à equipe autorizada%' then raise; end if; end;
end$$;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000003',true);
do $$begin
 begin perform public.list_store_table_waiter_calls('92000000-0000-0000-0000-000000000011'); raise exception 'FAIL kitchen listed calls';
 exception when others then if sqlerrm not like 'Acesso restrito à equipe autorizada%' then raise; end if; end;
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
 if (public.get_public_table_waiter_call_status('waiter-call-920',1)->>'pending')<>'false' then raise exception 'FAIL public status after resolution'; end if;
end$$;
reset role;

-- Guest-link waiter sees and resolves a call through the bearer-token path.
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
select pg_sleep(0.05);
set local role anon;
select public.request_table_waiter_call('waiter-call-920',2);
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
 j:=public.request_table_waiter_call('waiter-call-920',2);
 if j->>'accepted'<>'true' or (public.get_public_table_waiter_call_status('waiter-call-920',2)->>'pending')<>'true' then
   raise exception 'FAIL call must be pending before table release';
 end if;
end$$;
select public.close_store_table('92000000-0000-0000-0000-000000000013');
do $$begin
 if (public.get_public_table_waiter_call_status('waiter-call-920',2)->>'pending')<>'false' then raise exception 'FAIL pending call not retired when table released'; end if;
end$$;
reset role;
select 'PASS: public table call, dedupe, direct-read denial, store/role isolation, owner and guest waiter resolution, invalid/revoked token rejection, automatic pending-call retirement on release; rollback.' AS result;
rollback;
