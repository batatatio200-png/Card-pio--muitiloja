-- DRAFT / isolated-lab only. Add after server gate 076.
-- Keep the credit-only eligibility marker aligned with products.sale_type where
-- that column exists. Unknown/null values remain ineligible; public checkout is
-- not changed by this migration.
alter table public.products
  add column if not exists trade_sale_type text
    check (trade_sale_type is null or trade_sale_type in ('unit','weight'));

do $$
begin
  if exists (select 1 from information_schema.columns where table_schema='public' and table_name='products' and column_name='sale_type') then
    execute $q$update public.products set trade_sale_type = case when sale_type in ('unit','weight') then sale_type else null end$q$;
  end if;
end;
$$;

create or replace function public.trade_sync_sale_type_marker()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_row jsonb;
  v_sale_type text;
begin
  v_row := to_jsonb(new);
  if v_row ? 'sale_type' then
    v_sale_type := v_row->>'sale_type';
    new.trade_sale_type := case
      when v_sale_type in ('unit','weight') then v_sale_type
      else null
    end;
  else
    -- Legacy lab schema without canonical sale_type must fail closed.
    new.trade_sale_type := null;
  end if;
  return new;
end;
$$;
revoke all on function public.trade_sync_sale_type_marker() from public, anon, authenticated;
drop trigger if exists trade_sync_sale_type_marker on public.products;
create trigger trade_sync_sale_type_marker
before insert or update on public.products
for each row execute function public.trade_sync_sale_type_marker();
