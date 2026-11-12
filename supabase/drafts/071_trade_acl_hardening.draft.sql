-- DRAFT / isolated-lab-only privilege hardening.
-- Supabase default table ACLs can grant anon/authenticated privileges even when
-- RLS is enabled. Remove broad grants and give only the operations used by UI/RPC.
-- Never apply to production without separate review and authorization.

revoke all on table
  public.store_trade_invites,
  public.store_trade_customers,
  public.store_trade_credit_terms,
  public.store_trade_catalog_items,
  public.store_trade_credit_ledger,
  public.store_trade_orders,
  public.store_trade_order_items,
  public.store_trade_receivables,
  public.store_trade_payments
from public, anon, authenticated;

-- Authenticated customers/admins need scoped reads through the existing RLS.
grant select on table
  public.store_trade_customers,
  public.store_trade_credit_terms,
  public.store_trade_catalog_items,
  public.store_trade_credit_ledger,
  public.store_trade_orders,
  public.store_trade_order_items,
  public.store_trade_receivables,
  public.store_trade_payments
to authenticated;

-- Only admins may update approval state and customer-specific terms/catalog;
-- column grants plus existing RLS keep the write surface minimal.
grant update (approval_status, updated_at)
  on public.store_trade_customers to authenticated;
grant update (enabled, overall_limit, weekly_limit, due_frequency, due_day,
              payment_term_days, timezone, updated_at)
  on public.store_trade_credit_terms to authenticated;
grant update (is_visible, price_mode, fixed_price, discount_percent,
              unit_order_enabled, updated_at)
  on public.store_trade_catalog_items to authenticated;

-- Provisioning, order lifecycle, payments and ledger writes remain RPC-only.
revoke insert, update, delete, truncate, references, trigger
  on public.store_trade_invites, public.store_trade_credit_ledger,
     public.store_trade_orders, public.store_trade_order_items,
     public.store_trade_receivables, public.store_trade_payments
  from public, anon, authenticated;
