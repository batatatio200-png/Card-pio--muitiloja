begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('40000000-0000-0000-0000-000000000001','authenticated','authenticated','geo-owner-test@example.invalid','',now(),'{}','{}',now(),now()),
       ('40000000-0000-0000-0000-000000000002','authenticated','authenticated','geo-regional-test@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values ('40000000-0000-0000-0000-000000000001');
insert into public.regional_master_grants(id,regional_user_id,regional_email,capabilities,store_license_quota,status,created_by,payment_confirmed_by,payment_confirmed_at)
values ('40000000-0000-0000-0000-000000000099','40000000-0000-0000-0000-000000000002','geo-regional-test@example.invalid',array['catalog_store'],2,'active','40000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001',now());
do $$ begin
 if not public.regional_point_inside_boundary(0.01,0.01,'circle',0,0,5000,null) then raise exception 'FAIL circle inside'; end if;
 if public.regional_point_inside_boundary(0.1,0.1,'circle',0,0,5000,null) then raise exception 'FAIL circle outside'; end if;
 if not public.regional_point_inside_boundary(1,1,'polygon',null,null,null,'[[-1,-1],[-1,1],[1,1],[1,-1]]'::jsonb) then raise exception 'FAIL polygon inside'; end if;
 if public.regional_point_inside_boundary(2,2,'polygon',null,null,null,'[[-1,-1],[-1,1],[1,1],[1,-1]]'::jsonb) then raise exception 'FAIL polygon outside'; end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000001',true);
select public.owner_set_regional_region('40000000-0000-0000-0000-000000000099','circle',0,0,5000,null);
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000002',true);
select public.regional_master_create_store('40000000-0000-0000-0000-000000000099','Inside test','geo-inside-84',null,0.01,0.01);
do $$ begin
 begin perform public.regional_master_create_store('40000000-0000-0000-0000-000000000099','Outside test','geo-outside-84',null,0.1,0.1); raise exception 'FAIL outside store accepted';
 exception when others then if sqlerrm='FAIL outside store accepted' then raise; end if; end;
end $$;
do $$ begin
 begin update public.store_locations set latitude=0.1,longitude=0.1 where store_id=(select id from public.stores where slug='geo-inside-84'); raise exception 'FAIL outside location move accepted';
 exception when others then if sqlerrm='FAIL outside location move accepted' then raise; end if; end;
end $$;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000001',true);
do $$ begin
 begin perform public.owner_set_regional_region('40000000-0000-0000-0000-000000000099','circle',10,10,1000,null); raise exception 'FAIL boundary excludes store';
 exception when others then if sqlerrm='FAIL boundary excludes store' then raise; end if; end;
end $$;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000003',true);
do $$ begin
 begin perform public.owner_set_regional_region('40000000-0000-0000-0000-000000000099','circle',0,0,1000,null); raise exception 'FAIL unauthorized region edit';
 exception when others then if sqlerrm='FAIL unauthorized region edit' then raise; end if; end;
end $$;
reset role;
select 'PASS: radius/polygon classification; in-zone creation succeeds; out-of-zone create/update and unsafe boundary change rejected' as result;
rollback;
