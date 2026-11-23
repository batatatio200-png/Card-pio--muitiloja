begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('50000000-0000-0000-0000-000000000001','authenticated','authenticated','salon-public-test@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values ('50000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','50000000-0000-0000-0000-000000000001',true);
insert into public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published)
values ('50000000-0000-0000-0000-000000000011','Salon public test','salon-public-test','50000000-0000-0000-0000-000000000001','approved','salon',false);
insert into public.store_salon_settings(store_id,timezone,minimum_notice_minutes,days_ahead,slot_interval_minutes,public_listing_enabled)
values ('50000000-0000-0000-0000-000000000011','America/Sao_Paulo',0,30,30,true);
insert into public.store_salon_services(id,store_id,name,duration_minutes,price_cents,is_active)
values ('50000000-0000-0000-0000-000000000099','50000000-0000-0000-0000-000000000011','Teste consulta',30,5000,true);
insert into public.store_salon_hours(store_id,weekday_iso,is_open,opens_at,closes_at)
values ('50000000-0000-0000-0000-000000000011',extract(isodow from ((now() at time zone 'America/Sao_Paulo')::date+1))::smallint,true,'09:00','12:00');
set local role anon;
do $$
declare v jsonb; n integer; d date;
begin
 v:=public.salon_public_get_catalog('salon-public-test');
 if v->'store'->>'name' <> 'Salon public test' or jsonb_array_length(v->'services')<>1 then raise exception 'FAIL public catalog response'; end if;
 d:=(now() at time zone 'America/Sao_Paulo')::date+1;
 select count(*) into n from public.salon_public_list_possible_slots('salon-public-test','50000000-0000-0000-0000-000000000099',d);
 if n<>6 then raise exception 'FAIL expected 6 schedule slots, got %',n; end if;
end $$;
reset role;
select 'PASS: opted-in approved salon returns service and six next-day possible slots. Rolled back.' as result;
rollback;
