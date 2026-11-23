begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values ('60000000-0000-0000-0000-000000000001','authenticated','authenticated','lodging-test@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values ('60000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','60000000-0000-0000-0000-000000000001',true);
insert into public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published) values ('60000000-0000-0000-0000-000000000011','Lodging test','lodging-test-stage1','60000000-0000-0000-0000-000000000001','approved','hospitality',false),('60000000-0000-0000-0000-000000000012','Other model','lodging-catalog-test','60000000-0000-0000-0000-000000000001','approved','catalog',false);
delete from public.platform_admins where user_id='60000000-0000-0000-0000-000000000001';
set local role authenticated;
do $$
declare v uuid; r jsonb;
begin
 v:=public.lodging_admin_save_unit('60000000-0000-0000-0000-000000000011',null,'Quarto teste',null,2,10000,5000,true);
 r:=public.lodging_admin_list_units('60000000-0000-0000-0000-000000000011');
 if jsonb_array_length(r)<>1 or r->0->>'id'<>v::text then raise exception 'FAIL unit save/read'; end if;
 begin perform public.lodging_admin_list_units('60000000-0000-0000-0000-000000000012'); raise exception 'FAIL catalog model access'; exception when others then if sqlerrm not like 'Acesso restrito ao administrador de uma hospedagem aprovada.%' then raise; end if; end;
 begin perform public.lodging_admin_save_unit('60000000-0000-0000-0000-000000000011',null,'Negativo',null,2,-100,0,true); raise exception 'FAIL negative price'; exception when others then if sqlerrm not like 'Dados da unidade inválidos.%' then raise; end if; end;
end $$;
reset role;
select 'PASS: unit create/list for lodging owner, catalog denied, negative price rejected; rollback.' result;
rollback;
