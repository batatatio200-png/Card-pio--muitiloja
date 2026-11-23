begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values ('70000000-0000-0000-0000-000000000001','authenticated','authenticated','salon-book-test@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values ('70000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','70000000-0000-0000-0000-000000000001',true);
insert into public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published) values ('70000000-0000-0000-0000-000000000011','Salon test','salon-book-test','70000000-0000-0000-0000-000000000001','approved','salon',false);
delete from public.platform_admins where user_id='70000000-0000-0000-0000-000000000001';
insert into public.store_salon_settings(store_id,timezone,minimum_notice_minutes,days_ahead,slot_interval_minutes,public_listing_enabled) values ('70000000-0000-0000-0000-000000000011','America/Sao_Paulo',0,30,30,true);
insert into public.store_salon_services(id,store_id,name,duration_minutes,price_cents,deposit_cents,is_active) values ('70000000-0000-0000-0000-000000000099','70000000-0000-0000-0000-000000000011','Corte teste',60,10000,3000,true);
select set_config('salon_test.date',((now() at time zone 'America/Sao_Paulo')::date+2)::text,true);
insert into public.store_salon_hours(store_id,weekday_iso,is_open,opens_at,closes_at) values ('70000000-0000-0000-0000-000000000011',extract(isodow from (current_setting('salon_test.date')::date))::smallint,true,'08:00','18:00');
set local role authenticated;
select set_config('request.jwt.claim.sub','70000000-0000-0000-0000-000000000001',true);
do $$
declare d date:=current_setting('salon_test.date')::date; a uuid; n integer;
begin
 a:=public.salon_admin_record_paid_appointment('70000000-0000-0000-0000-000000000011','70000000-0000-0000-0000-000000000099',d,'11:00','Cliente teste','11999999999',null,'PIX-test-approval');
 select count(*) into n from public.salon_public_list_possible_slots('salon-book-test','70000000-0000-0000-0000-000000000099',d) where local_label='11:00';
 if n<>0 then raise exception 'FAIL occupied slot still listed'; end if;
 begin perform public.salon_admin_record_paid_appointment('70000000-0000-0000-0000-000000000011','70000000-0000-0000-0000-000000000099',d,'11:30','Outro cliente','11999999998',null,'PIX-overlap'); raise exception 'FAIL overlapping appointment accepted'; exception when others then if sqlerrm not like 'Este horário conflita com outra reserva.%' then raise; end if; end;
 perform public.salon_admin_cancel_appointment('70000000-0000-0000-0000-000000000011',a);
 select count(*) into n from public.salon_public_list_possible_slots('salon-book-test','70000000-0000-0000-0000-000000000099',d) where local_label='11:00';
 if n<>1 then raise exception 'FAIL cancelled slot not returned'; end if;
end $$;
reset role;
select 'PASS: paid registration excludes slot, overlapping interval rejected, cancellation returns slot; rollback.' result;
rollback;
