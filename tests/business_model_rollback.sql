begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('30000000-0000-0000-0000-000000000001','authenticated','authenticated','model-owner-test@example.invalid','',now(),'{}','{}',now(),now());
update public.platform_settings set registrations_open=true,setup_fee=1,setup_pix_key='test-only',setup_pix_recipient='test-only',setup_pix_city='SAO PAULO' where id=true;
set local role authenticated;
select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000001',true);
do $$
declare x jsonb; sid uuid; model text;
begin
  foreach model in array array['catalog','catalog_appointments','salon','appointments','hospitality'] loop
    x:=public.request_store('TEST '||model,'test-model-'||replace(model,'_','-'),null,model);
    sid:=(x->>'store_id')::uuid;
    if (select business_model from public.stores where id=sid) is distinct from model then
      raise exception 'FAIL model not persisted';
    end if;
    if (select approval_status from public.stores where id=sid) <> 'payment_pending' then
      raise exception 'FAIL approval';
    end if;
    begin
      update public.stores set business_model='hospitality' where id=sid and business_model<>'hospitality';
      if model<>'hospitality' then raise exception 'FAIL owner could change model'; end if;
    exception when others then
      if sqlerrm='FAIL owner could change model' then raise; end if;
    end;
  end loop;
  begin
    perform public.request_store('TEST bad','test-model-invalid',null,'invalid');
    raise exception 'FAIL invalid model accepted';
  exception when others then
    if sqlerrm='FAIL invalid model accepted' then raise; end if;
  end;
end $$;
reset role;
select 'PASS five models saved, pending approval, change denied, invalid model rejected; rollback' result;
rollback;
