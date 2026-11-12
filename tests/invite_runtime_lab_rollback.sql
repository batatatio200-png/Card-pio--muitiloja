-- LAB ONLY. One transaction, synthetic identities, final ROLLBACK.
-- No real email, invitation link, or production data.
begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('f1200000-0000-4000-8000-000000000001','authenticated','authenticated','lab-invite-owner@example.invalid','',now(),'{}','{}',now(),now()),
 ('f1200000-0000-4000-8000-000000000002','authenticated','authenticated','recipient@example.invalid','',now(),'{}','{}',now(),now()),
 ('f1200000-0000-4000-8000-000000000003','authenticated','authenticated','wrong-person@example.invalid','',now(),'{}','{}',now(),now()),
 ('f1200000-0000-4000-8000-000000000004','authenticated','authenticated','unconfirmed@example.invalid','',null,'{}','{}',now(),now());
insert into public.stores(id,name,slug,owner_user_id,is_published,approval_status) values
 ('f2200000-0000-4000-8000-000000000001','Invite Lab','invite-lab-synthetic','f1200000-0000-4000-8000-000000000001',false,'approved'),
 ('f2200000-0000-4000-8000-000000000002','Invite Other Lab','invite-other-synthetic','f1200000-0000-4000-8000-000000000003',false,'approved');

set local role authenticated;
select set_config('request.jwt.claims','{"sub":"f1200000-0000-4000-8000-000000000001","role":"authenticated"}',true);
do $$ declare id uuid; begin
 id:=public.trade_invite_create('f2200000-0000-4000-8000-000000000001','Recipient@Example.Invalid','pf','Synthetic Recipient',repeat('a',64),now()+interval '7 days');
 if id is null then raise exception 'admin invite not created';end if;
 perform public.trade_invite_create('f2200000-0000-4000-8000-000000000001','recipient@example.invalid','pf','Expired Invite',repeat('b',64),now()+interval '7 days');
 perform public.trade_invite_create('f2200000-0000-4000-8000-000000000001','recipient@example.invalid','pf','Revoked Invite',repeat('c',64),now()+interval '7 days');
end $$;
select set_config('request.jwt.claims','{"sub":"f1200000-0000-4000-8000-000000000003","role":"authenticated"}',true);
do $$ begin
 begin perform public.trade_invite_create('f2200000-0000-4000-8000-000000000001','other@example.invalid','pf','Unauthorized',repeat('b',64),now()+interval '7 days');raise exception 'non-admin created invite';exception when sqlstate '42501' then if sqlerrm<>'not authorized' then raise;end if;end;
end $$;
reset role;
update public.store_trade_invites set expires_at=now()-interval '1 second' where token_hash=repeat('b',64);
update public.store_trade_invites set status='revoked' where token_hash=repeat('c',64);
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"f1200000-0000-4000-8000-000000000003","role":"authenticated"}',true);
do $$ begin
 begin perform public.trade_invite_claim(repeat('a',64));raise exception 'wrong-email claim unexpectedly succeeded';exception when sqlstate '22023' then if sqlerrm<>'invalid or expired invitation' then raise;end if;end;
end $$;
select set_config('request.jwt.claims','{"sub":"f1200000-0000-4000-8000-000000000004","role":"authenticated"}',true);
do $$ begin
 begin perform public.trade_invite_claim(repeat('a',64));raise exception 'unverified email claim unexpectedly succeeded';exception when sqlstate '42501' then if sqlerrm<>'verified email required' then raise;end if;end;
end $$;
select set_config('request.jwt.claims','{"sub":"f1200000-0000-4000-8000-000000000002","role":"authenticated"}',true);
do $$ begin
 begin perform public.trade_invite_claim(repeat('b',64));raise exception 'expired invite claim unexpectedly succeeded';exception when sqlstate '22023' then if sqlerrm<>'invalid or expired invitation' then raise;end if;end;
 begin perform public.trade_invite_claim(repeat('c',64));raise exception 'revoked invite claim unexpectedly succeeded';exception when sqlstate '22023' then if sqlerrm<>'invalid or expired invitation' then raise;end if;end;
end $$;
do $$ declare customer uuid; begin
 customer:=public.trade_invite_claim(repeat('a',64));
 if customer is null then raise exception 'claim returned null customer';end if;
end $$;
select set_config('request.jwt.claims','{"sub":"f1200000-0000-4000-8000-000000000002","role":"authenticated"}',true);
do $$ begin
 begin perform public.trade_invite_claim(repeat('a',64));raise exception 'invite replay unexpectedly succeeded';exception when sqlstate '22023' then if sqlerrm<>'invalid or expired invitation' then raise;end if;end;
end $$;
reset role;
do $$ declare n integer; t boolean; s text; begin
 select count(*) into n from public.store_trade_customers where store_id='f2200000-0000-4000-8000-000000000001' and user_id='f1200000-0000-4000-8000-000000000002' and email='recipient@example.invalid' and approval_status='approved';
 if n<>1 then raise exception 'verified recipient customer not provisioned exactly once';end if;
 select enabled into t from public.store_trade_credit_terms ct join public.store_trade_customers c on c.id=ct.customer_id where c.store_id='f2200000-0000-4000-8000-000000000001' and c.user_id='f1200000-0000-4000-8000-000000000002';
 if t is distinct from false then raise exception 'claim enabled credit terms unexpectedly';end if;
 select status into s from public.store_trade_invites where token_hash=repeat('a',64);
 if s<>'claimed' then raise exception 'invite was not marked claimed';end if;
end $$;
rollback;
