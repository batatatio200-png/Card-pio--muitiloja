-- DRAFT ONLY — prerequisite: 061_store_trade_credit.draft.sql.
-- Read policies/grants needed by the isolated private read-only portal and admin
-- terms/catalog editor. Do not apply until reviewed and tested in local Supabase.

-- Let approved store admins create the child records they manage; RLS remains the
-- store authorization boundary. Customers never receive direct write grants.
grant insert on public.store_trade_credit_terms, public.store_trade_catalog_items to authenticated;

-- Admins can see and edit private account data via the preceding policies. A
-- customer may resolve a store only after explicit approval, and never through a
-- guessed slug alone.
create policy stores_trade_customer_read on public.stores
for select to authenticated using (
  exists (select 1 from public.store_trade_customers c
          where c.store_id = stores.id and c.user_id = auth.uid()
            and c.approval_status = 'approved')
);

-- Customer may query product details for assigned, visible products only. The
-- catalog items policy independently checks same customer and approval.
create policy products_trade_customer_read on public.products
for select to authenticated using (
  public.is_approved_trade_customer(store_id)
  and exists (
    select 1 from public.store_trade_catalog_items ci
    join public.store_trade_customers c
      on c.store_id = ci.store_id and c.id = ci.customer_id
    where ci.store_id = products.store_id and ci.product_id = products.id
      and ci.is_visible = true and c.user_id = auth.uid()
      and c.approval_status = 'approved'
  )
);

-- Explicit privileges review: no direct invite or customer provisioning, and no
-- client ledger writes. Existing policies on 061 still scope each write to admins.
revoke all on public.store_trade_invites from public, anon, authenticated;
revoke insert, update, delete on public.store_trade_credit_ledger from public, anon, authenticated;
