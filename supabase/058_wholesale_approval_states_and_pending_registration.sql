-- Follow-up to 057_wholesale_customer_pricing_stage1.sql.
-- Explicit four-state approval lifecycle; never reads/writes loyalty links.
-- account_id binds to existing customer_accounts.primary_user_id (Supabase Auth).
-- Credentials remain in Supabase Auth. Do not store passwords, CPF/CNPJ, or sensitive IDs here.
-- Admin registers an existing Auth-backed customer by adding a pending store association.

alter table public.store_billing_customers
  drop constraint store_billing_customers_approval_status_check;
alter table public.store_billing_customers
  add constraint store_billing_customers_approval_status_check
  check (approval_status in ('pending', 'approved', 'rejected', 'suspended'));

create or replace function public.admin_set_billing_customer_status(
  p_store_id uuid, p_account_id uuid, p_status text
) returns text
language plpgsql security definer set search_path = ''
as $function$
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if p_status not in ('pending', 'approved', 'rejected', 'suspended') then
    raise exception 'invalid approval status' using errcode = '22023';
  end if;
  -- Existing Auth-bound account only; customer_accounts.primary_user_id owns login identity.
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

revoke all on function public.admin_set_billing_customer_status(uuid, uuid, text) from public, anon;
grant execute on function public.admin_set_billing_customer_status(uuid, uuid, text) to authenticated;

-- The catalog RPC in migration 057 rechecks for exactly 'approved' on every request.
-- Pending, rejected, or suspended customers get no special catalog rows immediately.
