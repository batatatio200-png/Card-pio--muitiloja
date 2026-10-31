-- Wholesale billing / customer-specific catalog: isolated stage 1.
-- Additive draft only. Does not alter orders, checkout, public catalog policies, or production data.
-- Approval is deliberately independent of customer_account_stores (loyalty link).

create table public.store_billing_customers (
  store_id uuid not null references public.stores(id) on delete cascade,
  account_id uuid not null references public.customer_accounts(id) on delete cascade,
  approval_status text not null default 'pending'
    check (approval_status in ('pending', 'approved', 'rejected', 'revoked')),
  approved_by uuid references auth.users(id) on delete set null,
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (store_id, account_id),
  check ((approval_status = 'approved') = (approved_at is not null))
);

create table public.store_billing_product_overrides (
  store_id uuid not null,
  account_id uuid not null,
  product_id uuid not null,
  price_mode text not null check (price_mode in ('fixed', 'percent_off')),
  price_value numeric(12,2) not null check (price_value >= 0),
  description_override text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (store_id, account_id, product_id),
  foreign key (store_id, account_id)
    references public.store_billing_customers(store_id, account_id) on delete cascade,
  foreign key (store_id, product_id)
    references public.products(store_id, id) on delete cascade,
  check (price_mode <> 'percent_off' or price_value <= 100)
);

alter table public.store_billing_customers enable row level security;
alter table public.store_billing_product_overrides enable row level security;

create policy store_billing_customers_admin_read
  on public.store_billing_customers for select to authenticated
  using (public.is_store_admin(store_id));
create policy store_billing_overrides_admin_read
  on public.store_billing_product_overrides for select to authenticated
  using (public.is_store_admin(store_id));

revoke all on public.store_billing_customers from anon, authenticated;
revoke all on public.store_billing_product_overrides from anon, authenticated;
grant select on public.store_billing_customers to authenticated;
grant select on public.store_billing_product_overrides to authenticated;

create or replace function public.admin_set_billing_customer_status(
  p_store_id uuid, p_account_id uuid, p_status text
) returns text
language plpgsql security definer set search_path = ''
as $function$
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if p_status not in ('approved', 'rejected', 'revoked') then
    raise exception 'invalid approval status' using errcode = '22023';
  end if;
  if not exists (select 1 from public.customer_accounts a where a.id = p_account_id) then
    raise exception 'customer account not found' using errcode = '22023';
  end if;
  insert into public.store_billing_customers
    (store_id, account_id, approval_status, approved_by, approved_at, updated_at)
  values (p_store_id, p_account_id, p_status,
    case when p_status = 'approved' then auth.uid() end,
    case when p_status = 'approved' then now() end, now())
  on conflict (store_id, account_id) do update set
    approval_status = excluded.approval_status,
    approved_by = excluded.approved_by,
    approved_at = excluded.approved_at,
    updated_at = now();
  return p_status;
end;
$function$;

create or replace function public.admin_set_billing_product_override(
  p_store_id uuid, p_account_id uuid, p_product_id uuid,
  p_price_mode text, p_price_value numeric, p_description_override text default null
) returns void
language plpgsql security definer set search_path = ''
as $function$
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if p_price_mode not in ('fixed', 'percent_off') or p_price_value is null or p_price_value < 0
     or (p_price_mode = 'percent_off' and p_price_value > 100) then
    raise exception 'invalid price override' using errcode = '22023';
  end if;
  if not exists (select 1 from public.store_billing_customers c
    where c.store_id = p_store_id and c.account_id = p_account_id and c.approval_status = 'approved') then
    raise exception 'customer is not approved for this store' using errcode = '42501';
  end if;
  if not exists (select 1 from public.products p
    where p.store_id = p_store_id and p.id = p_product_id) then
    raise exception 'product does not belong to this store' using errcode = '22023';
  end if;
  insert into public.store_billing_product_overrides
    (store_id, account_id, product_id, price_mode, price_value, description_override, updated_at)
  values (p_store_id, p_account_id, p_product_id, p_price_mode, p_price_value,
    p_description_override, now())
  on conflict (store_id, account_id, product_id) do update set
    price_mode = excluded.price_mode, price_value = excluded.price_value,
    description_override = excluded.description_override, updated_at = now();
end;
$function$;

create or replace function public.admin_delete_billing_product_override(
  p_store_id uuid, p_account_id uuid, p_product_id uuid
) returns void
language plpgsql security definer set search_path = ''
as $function$
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  delete from public.store_billing_product_overrides o
  where o.store_id = p_store_id and o.account_id = p_account_id and o.product_id = p_product_id;
end;
$function$;

-- Approved customers only; authenticated users have no generic product read path.
create or replace function public.get_billing_customer_catalog(p_store_id uuid)
returns table (
  product_id uuid, name text, description text, image_path text, sale_type text,
  base_price numeric, customer_price numeric, price_mode text
)
language plpgsql stable security definer set search_path = ''
as $function$
declare v_account_id uuid;
begin
  if auth.uid() is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  select a.id into v_account_id from public.customer_accounts a
    where a.primary_user_id = auth.uid();
  if v_account_id is null or not exists (
    select 1 from public.store_billing_customers c
    where c.store_id = p_store_id and c.account_id = v_account_id and c.approval_status = 'approved'
  ) or not exists (
    select 1 from public.stores s
    where s.id = p_store_id and s.is_published and s.approval_status = 'approved'
  ) then return; end if;
  return query
  select p.id, p.name, coalesce(o.description_override, p.description), p.image_path,
    p.sale_type, p.price,
    case when o.price_mode = 'fixed' then o.price_value
         when o.price_mode = 'percent_off' then round(p.price * (1 - o.price_value / 100), 2)
         else p.price end,
    o.price_mode
  from public.products p
  left join public.store_billing_product_overrides o
    on o.store_id = p.store_id and o.product_id = p.id and o.account_id = v_account_id
  where p.store_id = p_store_id and p.is_available
  order by p.sort_order, p.name;
end;
$function$;

revoke all on function public.admin_set_billing_customer_status(uuid, uuid, text) from public, anon;
revoke all on function public.admin_set_billing_product_override(uuid, uuid, uuid, text, numeric, text) from public, anon;
revoke all on function public.admin_delete_billing_product_override(uuid, uuid, uuid) from public, anon;
revoke all on function public.get_billing_customer_catalog(uuid) from public, anon;
grant execute on function public.admin_set_billing_customer_status(uuid, uuid, text) to authenticated;
grant execute on function public.admin_set_billing_product_override(uuid, uuid, uuid, text, numeric, text) to authenticated;
grant execute on function public.admin_delete_billing_product_override(uuid, uuid, uuid) to authenticated;
grant execute on function public.get_billing_customer_catalog(uuid) to authenticated;

comment on table public.store_billing_customers is
  'Wholesale approval per store; independent from loyalty links; stores no CPF/CNPJ.';
comment on table public.store_billing_product_overrides is
  'Per-approved-customer price/description overrides; public prices remain unchanged.';
