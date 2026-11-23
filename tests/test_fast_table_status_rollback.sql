begin;
select set_config('request.jwt.claim.sub','95412672-918e-455d-a5f1-0829cf16c56f',true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;
select set_config('qa.token',public.create_waiter_guest_access('32dcb4aa-6198-415c-87d8-9007939330ef','Fast status QA'),true);
reset role;set local role anon;select set_config('request.jwt.claim.sub','',true);
do $$declare r jsonb;bad boolean:=false;begin
 r:=public.waiter_guest_table_statuses('preview-reservas-teste',current_setting('qa.token'));
 if jsonb_array_length(r)<>2 or r->0->>'status' is null then raise exception 'FAIL expected two table status rows: %',r;end if;
 if not public.waiter_guest_open_table('preview-reservas-teste',current_setting('qa.token'),'5d2e5487-47f3-4d3e-8796-4260e9ef1621') then raise exception 'FAIL test table did not open';end if;
 r:=public.waiter_guest_table_statuses('preview-reservas-teste',current_setting('qa.token'));
 if (select elem->>'status' from jsonb_array_elements(r) elem where elem->>'table_number'='1')<>'occupied' then raise exception 'FAIL opened table status did not refresh: %',r;end if;
 begin perform public.waiter_guest_table_statuses('preview-reservas-teste','invalid');exception when others then bad:=true;end;
 if not bad then raise exception 'FAIL invalid waiter token was accepted';end if;
end$$;
select 'PASS guest waiter opens test table, immediate status endpoint reflects occupied state, and invalid token is rejected' result;
rollback;
