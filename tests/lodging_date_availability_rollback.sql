begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values ('80000000-0000-0000-0000-000000000001','authenticated','authenticated','lodging-res-test@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values ('80000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','80000000-0000-0000-0000-000000000001',true);
insert into public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published) values ('80000000-0000-0000-0000-000000000011','Lodging dates test','lodging-date-test','80000000-0000-0000-0000-000000000001','approved','hospitality',false);
delete from public.platform_admins where user_id='80000000-0000-0000-0000-000000000001';
insert into public.store_lodging_units(id,store_id,name,capacity,nightly_price_cents,deposit_cents) values ('80000000-0000-0000-0000-000000000099','80000000-0000-0000-0000-000000000011','Chalé teste',4,20000,5000);
select public.lodging_admin_set_public_listing('80000000-0000-0000-0000-000000000011',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','80000000-0000-0000-0000-000000000001',true);
do $$
declare d date:=current_date+5; z uuid; n integer; j jsonb;
begin
 j:=public.lodging_public_search('lodging-date-test',d,d+2,2);
 if jsonb_array_length(j->'units')<>1 then raise exception 'FAIL initially free unit missing'; end if;
 z:=public.lodging_admin_record_paid_reservation('80000000-0000-0000-0000-000000000011','80000000-0000-0000-0000-000000000099',d,d+2,2,'Cliente teste','11999999999',null,'Sinal verificado teste');
 j:=public.lodging_public_search('lodging-date-test',d,d+2,2);
 if jsonb_array_length(j->'units')<>0 then raise exception 'FAIL reserved unit still public'; end if;
 begin perform public.lodging_admin_record_paid_reservation('80000000-0000-0000-0000-000000000011','80000000-0000-0000-0000-000000000099',d+1,d+3,2,'Outro cliente','11999999998',null,'Outro sinal'); raise exception 'FAIL overlapping stay accepted'; exception when others then if sqlerrm not like 'A unidade já está reservada em parte desse período.%' then raise; end if; end;
 perform public.lodging_admin_cancel_reservation('80000000-0000-0000-0000-000000000011',z);
 j:=public.lodging_public_search('lodging-date-test',d,d+2,2);
 if jsonb_array_length(j->'units')<>1 then raise exception 'FAIL cancelled unit not available'; end if;
end $$;
reset role;
select 'PASS: free unit returned, overlapping date stay rejected, cancelled stay freed; rollback.' result;
rollback;
