begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
('93000000-0000-0000-0000-000000000001','authenticated','authenticated','invite-owner@example.invalid','',now(),'{}','{}',now(),now()),
('93000000-0000-0000-0000-000000000002','authenticated','authenticated','invite-waiter1@example.invalid','',now(),'{}','{}',now(),now()),
('93000000-0000-0000-0000-000000000003','authenticated','authenticated','invite-waiter2@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values ('93000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','93000000-0000-0000-0000-000000000001',true);
insert into public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published,delivery_enabled,pickup_enabled,table_service_enabled) values ('93000000-0000-0000-0000-000000000011','Invite name rollback','invite-name-930','93000000-0000-0000-0000-000000000001','approved','catalog',true,true,false,true);
set local role authenticated;
select set_config('request.jwt.claim.sub','93000000-0000-0000-0000-000000000001',true);
select set_config('invite.test.token1',public.create_waiter_invite('93000000-0000-0000-0000-000000000011','Ana Ribeiro'),true);
select set_config('invite.test.token2',public.create_waiter_invite('93000000-0000-0000-0000-000000000011','João Souza'),true);
do $$begin begin perform public.create_waiter_invite('93000000-0000-0000-0000-000000000011');raise exception 'FAIL unnamed invite accepted';exception when others then if sqlerrm not like 'Informe o nome do garçom%' then raise;end if;end;end$$;
select set_config('request.jwt.claim.sub','93000000-0000-0000-0000-000000000002',true);
select public.claim_waiter_invite('invite-name-930',current_setting('invite.test.token1'),'11999990001');
do $$declare j jsonb;begin j:=public.waiter_claimed_context('invite-name-930');if j->'waiter'->>'name'<>'Ana Ribeiro' then raise exception 'FAIL assigned name not applied from invite';end if;end$$;
select set_config('request.jwt.claim.sub','93000000-0000-0000-0000-000000000003',true);
select public.claim_waiter_invite('invite-name-930',current_setting('invite.test.token2'),'Nome adulterado','11999990002');
do $$declare j jsonb;begin j:=public.waiter_claimed_context('invite-name-930');if j->'waiter'->>'name'<>'João Souza' then raise exception 'FAIL caller overrode assigned invite name';end if;end$$;
select 'PASS: inviter assigns waiter name, 3-arg claim saves assigned name, legacy 4-arg caller cannot change assigned name; no-name invite rejected; rollback.' result;
rollback;
