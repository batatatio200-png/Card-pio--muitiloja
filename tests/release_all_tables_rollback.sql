begin;
select set_config('request.jwt.claim.sub','95412672-918e-455d-a5f1-0829cf16c56f',true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role service_role;
update public.store_tables set status='occupied',occupied_since=now() where store_id='32dcb4aa-6198-415c-87d8-9007939330ef' and table_number in (1,2);
reset role;
set local role authenticated;
do $$declare r jsonb;begin
 r:=public.release_all_store_tables('32dcb4aa-6198-415c-87d8-9007939330ef');
 if (r->>'released_count')::int<>2 or (r->>'available_count')::int<>2 or r->>'all_clear'<>'true' then raise exception 'FAIL unexpected result: %',r;end if;
 if exists(select 1 from public.store_tables where store_id='32dcb4aa-6198-415c-87d8-9007939330ef' and status='occupied') then raise exception 'FAIL some occupied tables remain';end if;
end$$;
reset role;
select 'PASS: ADM bulk release marks all occupied tables available; transaction rolls back' result;
rollback;
