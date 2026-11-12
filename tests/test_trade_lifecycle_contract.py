from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SQL = (ROOT / "supabase/drafts/067_trade_payment_cancel_lifecycle.draft.sql").read_text().lower()

class TradeLifecycleContract(unittest.TestCase):
    def test_payment_rpc_requires_authenticated_admin_and_attestation(self):
        self.assertIn("create or replace function public.trade_record_payment", SQL)
        self.assertIn("security definer", SQL)
        self.assertIn("set search_path = ''", SQL)
        self.assertIn("auth.uid()", SQL)
        self.assertIn("public.is_store_admin(p_store_id)", SQL)
        self.assertIn("p_confirmed_external_receipt is distinct from true", SQL)
        self.assertIn("manual receipt verification only", SQL)
        self.assertIn("revoke all on function public.trade_record_payment", SQL)
        self.assertIn("to authenticated", SQL)

    def test_partial_payment_idempotency_and_balance_authority(self):
        self.assertIn("create table public.store_trade_payments", SQL)
        immutable = (ROOT / "supabase/drafts/070_trade_payments_immutable.draft.sql").read_text().lower()
        self.assertIn("before update or delete on public.store_trade_payments", immutable)
        scope = (ROOT / "supabase/drafts/068_trade_payment_order_receivable_scope.draft.sql").read_text().lower()
        self.assertIn("store_trade_payments_receivable_order_scope_fkey", scope)
        self.assertIn("unique (store_id, customer_id, idempotency_key)", SQL)
        self.assertIn("payment exceeds remaining receivable balance", SQL)
        self.assertIn("v_paid + p_amount > v_receivable.amount", SQL)
        self.assertIn("v_receivable.status <> 'open'", SQL)
        self.assertIn("set status = 'paid'", SQL)
        self.assertIn("'payment', -p_amount", SQL)
        self.assertIn("v_receivable.amount - v_paid", SQL)
        self.assertNotRegex(SQL, r"grant\\s+(?:insert|all).*store_trade_payments")

    def test_cancel_is_atomic_refuses_paid_and_releases_once(self):
        self.assertIn("create or replace function public.trade_cancel_reserved_order", SQL)
        self.assertIn("'cannot cancel an order with any recorded payment'", SQL)
        self.assertIn("set status = 'cancelled'", SQL)
        self.assertIn("'release', -v_receivable.amount", SQL)
        self.assertIn("'trade-cancel:' || p_order_id::text", SQL)
        self.assertIn("if v_order.status = 'cancelled' and v_receivable.status = 'cancelled'", SQL)
        self.assertIn("payments/releases never reduce this week's positive usage", (ROOT / "supabase/drafts/066_trade_order_weekly_scope_fix.draft.sql").read_text().lower())

    def test_store_customer_scope_no_public_payment_integrations(self):
        self.assertIn("foreign key (store_id, customer_id, receivable_id)", SQL)
        self.assertIn("foreign key (store_id, customer_id, trade_order_id)", SQL)
        for forbidden in ("mercadopago", "stripe", "public.orders", "create_public_order"): 
            self.assertNotIn(forbidden, SQL)

if __name__ == "__main__":
    unittest.main()
