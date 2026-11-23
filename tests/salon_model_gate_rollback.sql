begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('40000000-0000-0000-0000-000000000001','authenticated','authenticated','salon-gate-test@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values ('40000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000001',true);
insert into public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published)
values ('40000000-0000-0000-0000-000000000011','Salon gate test','salon-gate-test','40000000-0000-0000-0000-000000000001','approved','salon',false),
('40000000-0000-0000-0000-000000000012','Catalog gate test','catalog-gate-test','40000000-0000-0000-0000-000000000001','approved','catalog',false);
set local role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000001',true);
do $$
declare r jsonb;
begin
 r:=public.salon_admin_get_setup('40000000-0000-0000-0000-000000000011');
 if r is null then raise exception 'FAIL salon manager cannot read setup'; end if;
 begin perform public.salon_admin_get_setup('40000000-0000-0000-0000-000000000012'); raise exception 'FAIL catalog read gate'; exception when others then if sqlerrm not like 'Acesso restrito ao administrador de uma loja com serviços e agenda.%' then raise; end if; end;
 begin perform public.salon_admin_save_settings('40000000-0000-0000-0000-000000000012','America/Sao_Paulo',120,30,15); raise exception 'FAIL catalog settings gate'; exception when others then if sqlerrm not like 'Acesso restrito ao administrador de uma loja com serviços e agenda.%' then raise; end if; end;
 begin perform public.salon_admin_save_hours('40000000-0000-0000-0000-000000000012'::uuid,1::smallint,true,'09:00'::time,'18:00'::time); raise exception 'FAIL catalog hours gate'; exception when others then if sqlerrm not like 'Acesso restrito ao administrador de uma loja com serviços e agenda.%' then raise; end if; end;
 begin perform public.salon_admin_save_service('40000000-0000-0000-0000-000000000012'::uuid,null::uuid,'Blocked',null::text,30::integer,null::integer,null::integer,true); raise exception 'FAIL catalog service gate'; exception when others then if sqlerrm not like 'Acesso restrito ao administrador de uma loja com serviços e agenda.%' then raise; end if; end;
 begin perform public.salon_admin_set_service_active('40000000-0000-0000-0000-000000000012'::uuid,'40000000-0000-0000-0000-000000000099'::uuid,false); raise exception 'FAIL catalog toggle gate'; exception when others then if sqlerrm not like 'Acesso restrito ao administrador de uma loja com serviços e agenda.%' then raise; end if; end;
end $$;
reset role;
select 'PASS: salon access for salon model; catalog denied for all admin RPCs. Rolled back.' as result;
rollback;
