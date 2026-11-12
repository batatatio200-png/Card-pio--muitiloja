from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SQL = (ROOT / "supabase/drafts/064_trade_order_reserve_rpc.draft.sql").read_text().lower()

class TradeOrderRpcContract(unittest.TestCase):
    def test_atomic_auth_bound_rpc_and_no_direct_table_writes(self):
        self.assertIn("create or replace function public.trade_order_reserve", SQL)
        self.assertIn("security definer", SQL)
        self.assertIn("auth.uid()", SQL)
        self.assertIn("for update", SQL)
        self.assertIn("grant execute on function public.trade_order_reserve(uuid,text,jsonb) to authenticated", SQL)
        self.assertIn("from public, anon", SQL)
        self.assertNotRegex(SQL, r"grant\s+(?:insert|all).*store_trade_(?:orders|receivables|order_items|credit_ledger)")
        for forbidden in ("alter table public.orders", "public.create_public_order", "mercadopago", "payment rpc"):
            self.assertNotIn(forbidden, SQL)

    def test_customer_eligibility_and_server_pricing(self):
        self.assertIn("c.user_id = v_user_id", SQL)
        self.assertIn("c.approval_status = 'approved'", SQL)
        self.assertIn("v_terms.enabled", SQL)
        self.assertIn("v_item.is_visible", SQL)
        self.assertIn("v_item.is_available", SQL)
        self.assertIn("v_item.trade_sale_type is distinct from 'unit'", SQL)
        self.assertIn("not v_item.unit_order_enabled", SQL)
        self.assertIn("v_item.base_price", SQL)
        self.assertIn("v_item.fixed_price", SQL)
        self.assertIn("v_item.discount_percent", SQL)
        self.assertIn("only product_id and integer quantity 1..99", SQL)
        self.assertIn("v_fingerprint := v_canonical::text", SQL)
        self.assertIn("idempotency key reused with different payload", SQL)

    def test_limits_ledger_and_atomic_output(self):
        self.assertIn("v_outstanding + v_subtotal > v_terms.overall_limit", SQL)
        self.assertIn("v_weekly_spend + v_subtotal > v_terms.weekly_limit", SQL)
        self.assertIn("l.week_start = v_week_start", SQL)
        self.assertIn("america/sao_paulo", SQL)
        self.assertIn("'reservation', v_subtotal", SQL)
        for table in ("store_trade_orders", "store_trade_order_items", "store_trade_receivables", "store_trade_credit_ledger"):
            self.assertRegex(SQL, rf"insert into public\.{table}")
        self.assertIn("payments/releases never reduce this week's positive usage", SQL)
        self.assertIn("payment/release/cancel must be separately designed/tested", SQL)

    def test_due_dates_and_rounding_are_explicit(self):
        self.assertIn("v_terms.payment_term_days", SQL)
        self.assertIn("v_terms.due_frequency = 'daily'", SQL)
        self.assertIn("v_terms.due_frequency = 'weekly'", SQL)
        self.assertIn("v_terms.due_frequency = 'monthly'", SQL)
        self.assertIn("interval '1 month') - interval '1 day'", SQL)
        self.assertIn("round(v_item.base_price * (1 - v_item.discount_percent / 100), 2)", SQL)

if __name__ == "__main__":
    unittest.main()
