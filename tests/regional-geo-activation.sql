begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('41000000-0000-0000-0000-000000000001','authenticated','authenticated','geo-owner2-test@example.invalid','',now(),'{}','{}',now(),now()),
       ('41000000-0000-0000-0000-000000000002','authenticated','authenticated','geo-regional2-test@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values ('41000000-0000-0000-0000-000000000001');
set local role authenticated;
select set_config('request.jwt.claim.sub','41000000-0000-0000-0000-000000000001',true);
select set_config('test.grant_id',(public.owner_create_regional_grant('geo-regional2-test@example.invalid',array['catalog_store'],2,'TEST')->>'grant_id'),true);
do $$ begin
 begin perform public.owner_activate_regional_grant(current_setting('test.grant_id')::uuid); raise exception 'FAIL activation without region';
 exception when others then if sqlerrm='FAIL activation without region' then raise; end if; end;
end $$;
select public.owner_set_regional_region(current_setting('test.grant_id')::uuid,'circle',0,0,5000,null);
select public.owner_activate_regional_grant(current_setting('test.grant_id')::uuid);
select set_config('request.jwt.claim.sub','41000000-0000-0000-0000-000000000002',true);
do $$ declare x jsonb; begin
 x:=public.get_regional_master_scope();
 if jsonb_array_length(x)<>1 or x->0->'region'->>'boundary_type'<>'circle' then raise exception 'FAIL regional scope missing own region'; end if;
 begin perform public.owner_set_regional_region(current_setting('test.grant_id')::uuid,'circle',0,0,100,null); raise exception 'FAIL regional edited owner region';
 exception when others then if sqlerrm='FAIL regional edited owner region' then raise; end if; end;
end $$;
reset role;
select 'PASS: activation blocked until region exists; owner can assign region; regional sees its region and cannot change it' as result;
rollback;
