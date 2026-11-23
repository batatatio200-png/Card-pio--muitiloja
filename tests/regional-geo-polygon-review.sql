begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('42000000-0000-0000-0000-000000000001','authenticated','authenticated','geo-owner3-test@example.invalid','',now(),'{}','{}',now(),now()),
       ('42000000-0000-0000-0000-000000000002','authenticated','authenticated','geo-regional3-test@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values ('42000000-0000-0000-0000-000000000001');
insert into public.regional_master_grants(id,regional_user_id,regional_email,capabilities,store_license_quota,status,created_by,payment_confirmed_by,payment_confirmed_at)
values ('42000000-0000-0000-0000-000000000099','42000000-0000-0000-0000-000000000002','geo-regional3-test@example.invalid',array['catalog_store'],2,'active','42000000-0000-0000-0000-000000000001','42000000-0000-0000-0000-000000000001',now());
set local role authenticated;
select set_config('request.jwt.claim.sub','42000000-0000-0000-0000-000000000001',true);
select public.owner_set_regional_region('42000000-0000-0000-0000-000000000099','polygon',null,null,null,'[[0,0],[0,2],[2,2],[2,0]]'::jsonb);
do $$ declare poly jsonb; begin
 foreach poly in array array[
 '[[0,0],[1,1],[0,1],[1,0]]'::jsonb,
 '[[0,0],[0,0],[1,1]]'::jsonb,
 '[[0,0],[1,1],[2,2]]'::jsonb,
 '[[0,0],[null,1],[2,0]]'::jsonb,
 '[[0,179],[0,-179],[2,-179],[2,179]]'::jsonb
 ] loop
 begin
  perform public.owner_set_regional_region('42000000-0000-0000-0000-000000000099','polygon',null,null,null,poly);
  raise exception 'FAIL invalid polygon accepted: %',poly;
 exception when others then if sqlerrm like 'FAIL invalid polygon accepted:%' then raise; end if; end;
 end loop;
end $$;
select set_config('request.jwt.claim.sub','42000000-0000-0000-0000-000000000002',true);
select public.regional_master_create_store('42000000-0000-0000-0000-000000000099','Polygon inside','geopolygon-in-test',null,1,1);
do $$ begin
 begin perform public.regional_master_create_store('42000000-0000-0000-0000-000000000099','Polygon outside','geopolygon-out-test',null,3,3);
 raise exception 'FAIL polygon outside store accepted';
 exception when others then if sqlerrm='FAIL polygon outside store accepted' then raise; end if; end;
end $$;
reset role;
do $$ begin
 if (select count(*) from public.regional_master_region_audit where grant_id='42000000-0000-0000-0000-000000000099' and actor_id='42000000-0000-0000-0000-000000000001')<>1 then raise exception 'FAIL audit missing or invalid write logged'; end if;
 if has_table_privilege('authenticated','public.regional_master_region_audit','SELECT') or has_table_privilege('anon','public.regional_master_region_audit','SELECT') then raise exception 'FAIL audit is readable by clients'; end if;
end $$;
select 'PASS: valid polygon; malformed geometry and outside store rejected; boundary audit and privacy verified' as result;
rollback;
