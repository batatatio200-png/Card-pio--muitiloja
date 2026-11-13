-- LAB ONLY. Validates isolated canonical marker migration; rolls back all rows.
begin;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values ('f1800000-0000-4000-8000-000000000001','authenticated','authenticated','080-owner@example.invalid','',now(),'{}','{}',now(),now());
insert into public.stores(id,name,slug,owner_user_id,is_published,approval_status) values ('f2800000-0000-4000-8000-000000000001','080 Sale Test','080-sale-only','f1800000-0000-4000-8000-000000000001',false,'approved');
insert into public.categories(id,store_id,name) values ('f3800000-0000-4000-8000-000000000001','f2800000-0000-4000-8000-000000000001','080 category');
insert into public.products(id,store_id,category_id,name,price,sale_type,trade_sale_type,is_available) values
 ('f4800000-0000-4000-8000-000000000001','f2800000-0000-4000-8000-000000000001','f3800000-0000-4000-8000-000000000001','unit',10,'unit','weight',true),
 ('f4800000-0000-4000-8000-000000000002','f2800000-0000-4000-8000-000000000001','f3800000-0000-4000-8000-000000000001','weight',10,'weight','unit',true),
 ('f4800000-0000-4000-8000-000000000003','f2800000-0000-4000-8000-000000000001','f3800000-0000-4000-8000-000000000001','unknown',10,null,'unit',true);
do $$ begin
 if (select trade_sale_type from public.products where id='f4800000-0000-4000-8000-000000000001')<>'unit' then raise exception 'unit marker mismatch';end if;
 if (select trade_sale_type from public.products where id='f4800000-0000-4000-8000-000000000002')<>'weight' then raise exception 'weight marker mismatch';end if;
 if (select trade_sale_type from public.products where id='f4800000-0000-4000-8000-000000000003') is not null then raise exception 'unknown type did not fail closed';end if;
end $$;
-- Regression: clearing canonical sale_type must clear previously eligible marker.
update public.products set sale_type=null where id='f4800000-0000-4000-8000-000000000001';
do $$ begin if (select trade_sale_type from public.products where id='f4800000-0000-4000-8000-000000000001') is not null then raise exception 'NULL sale_type left stale marker';end if;end $$;
update public.products set name='unknown renamed',trade_sale_type='unit' where id='f4800000-0000-4000-8000-000000000003';
do $$ begin if (select trade_sale_type from public.products where id='f4800000-0000-4000-8000-000000000003') is not null then raise exception 'unrelated update allowed marker drift';end if;end $$;
rollback;
