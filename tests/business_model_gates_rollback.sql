begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('30000000-0000-0000-0000-000000000001','authenticated','authenticated','model-gate-test@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values ('30000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000001',true);
insert into public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published)
values
 ('30000000-0000-0000-0000-000000000011','Salon model test','model-salon-066','30000000-0000-0000-0000-000000000001','approved','salon',false),
 ('30000000-0000-0000-0000-000000000012','Hospitality model test','model-hospitality-066','30000000-0000-0000-0000-000000000001','approved','hospitality',false),
 ('30000000-0000-0000-0000-000000000013','Catalog model test','model-catalog-066','30000000-0000-0000-0000-000000000001','approved','catalog',false);
insert into public.store_members(store_id,user_id,role)
select s.id,'30000000-0000-0000-0000-000000000001','owner' from public.stores s where s.id between '30000000-0000-0000-0000-000000000011'::uuid and '30000000-0000-0000-0000-000000000013'::uuid
on conflict do nothing;
delete from public.platform_admins where user_id='30000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000001',true);
do $$
begin
  begin update public.stores set is_published=true where id='30000000-0000-0000-0000-000000000011';
    raise exception 'FAIL salon published';
  exception when others then if sqlerrm not like 'Este modelo de loja ainda não está liberado para publicação pública.%' then raise; end if; end;
  begin update public.stores set is_published=true where id='30000000-0000-0000-0000-000000000012';
    raise exception 'FAIL hospitality published';
  exception when others then if sqlerrm not like 'Este modelo de loja ainda não está liberado para publicação pública.%' then raise; end if; end;
  begin insert into public.categories(store_id,name) values('30000000-0000-0000-0000-000000000011','Blocked');
    raise exception 'FAIL salon category write';
  exception when insufficient_privilege then null; end;
  begin insert into public.products(store_id,name,price) values('30000000-0000-0000-0000-000000000012','Blocked',1);
    raise exception 'FAIL hospitality product write';
  exception when insufficient_privilege then null; end;
  insert into public.categories(store_id,name) values('30000000-0000-0000-0000-000000000013','Allowed');
  insert into public.products(store_id,name,price) values('30000000-0000-0000-0000-000000000013','Allowed',1);
end $$;
reset role;
select 'PASS: service/hospitality cannot publish or edit catalog; catalog remains enabled. Rolled back.' as result;
rollback;
