-- LAB ONLY. Synthetic invite/store/admin. Entire transaction rolls back.
begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('f1300000-0000-4000-8000-000000000001','authenticated','authenticated','lab-revoke-owner@example.invalid','',now(),'{}','{}',now(),now()),
 ('f1300000-0000-4000-8000-000000000002','authenticated','authenticated','lab-revoke-outsider@example.invalid','',now(),'{}','{}',now(),now());
insert into public.stores(id,name,slug,owner_user_id,is_published,approval_status) values
 ('f2300000-0000-4000-8000-000000000001','Revoke Lab','revoke-lab-synthetic','f1300000-0000-4000-8000-000000000001',false,'approved');
insert into public.store_trade_invites(id,store_id,recipient_email,customer_type,display_name,token_hash,status,expires_at,invited_by) values ('f3300000-0000-4000-8000-000000000001','f2300000-0000-4000-8000-000000000001','recipient@example.invalid','pf','Revoke Target',repeat('d',64),'approved',now()+interval '7 days','f1300000-0000-4000-8000-000000000001');
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"f1300000-0000-4000-8000-000000000002","role":"authenticated"}',true);
do $$ begin
 begin
  perform * from public.trade_invite_list('f2300000-0000-4000-8000-000000000001');
  raise exception 'non-admin listed invitations';
 exception when sqlstate '42501' then if sqlerrm<>'not authorized' then raise;end if;
 end;
end $$;
do $$ begin
 begin
  perform public.trade_invite_revoke('f3300000-0000-4000-8000-000000000001');
  raise exception 'non-admin revoked invite';
 exception when sqlstate '42501' then
  if sqlerrm<>'not authorized' then raise;end if;
 end;
end $$;
select set_config('request.jwt.claims','{"sub":"f1300000-0000-4000-8000-000000000001","role":"authenticated"}',true);
do $$ declare n integer; begin select count(*) into n from public.trade_invite_list('f2300000-0000-4000-8000-000000000001');if n<>1 then raise exception 'admin invite list did not include its pending invite';end if;end $$;
do $$ begin if not public.trade_invite_revoke('f3300000-0000-4000-8000-000000000001') then raise exception 'admin revoke returned false';end if;if not public.trade_invite_revoke('f3300000-0000-4000-8000-000000000001') then raise exception 'revoke replay not idempotent';end if;end $$;
reset role;
do $$ begin if (select status from public.store_trade_invites where id='f3300000-0000-4000-8000-000000000001')<>'revoked' then raise exception 'invite not revoked';end if;end $$;
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"f1300000-0000-4000-8000-000000000002","role":"authenticated"}',true);
do $$ begin begin perform public.trade_invite_claim(repeat('d',64));raise exception 'revoked invite claim succeeded';exception when sqlstate '22023' then if sqlerrm<>'invalid or expired invitation' then raise;end if;end;end $$;
rollback;
