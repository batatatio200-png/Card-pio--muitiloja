from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SQL = (ROOT / "supabase/drafts/061_store_trade_credit.draft.sql").read_text()
DOC = (ROOT / "docs/customer-credit-invoicing-proposal.md").read_text()


def test_is_draft_and_not_checkout_or_order_mutation():
    assert "DRAFT ONLY" in SQL
    assert "do not apply to production" in SQL
    assert "alter table public.orders" not in SQL.lower()
    assert "alter table public.orders" not in SQL.lower()
    assert "No purchase can use Pix" in DOC
    assert "separate ordering experience" in DOC
    assert "private per-customer invitation link" in DOC
    assert "link is only an onboarding capability" in DOC
    assert "token_hash text not null unique" in SQL
    assert "never persisted here, only its hash" in SQL
    assert "store_trade_invites" in SQL
    assert "No client grants" in SQL
    assert "separate from the normal public menu" in DOC


def test_database_level_nonnegative_limits_and_weekly_bound():
    assert "overall_limit >= 0" in SQL
    assert "weekly_limit >= 0 and weekly_limit <= overall_limit" in SQL
    assert "fixed_price >= 0" in SQL
    assert "discount_percent between 0 and 100" in SQL


def test_customer_is_store_scoped_and_ledger_has_no_client_writes():
    assert "foreign key (store_id, product_id)" in SQL
    assert "foreign key (store_id, customer_id)" in SQL
    assert "revoke insert, update, delete on public.store_trade_credit_ledger from anon, authenticated" in SQL
    assert "create policy trade_ledger_scoped_read" in SQL
    assert "public.is_approved_trade_customer(store_id)" in SQL


def test_week_and_password_design_are_documented():
    assert "America/Sao_Paulo" in SQL
    assert "Monday" in DOC and "Sunday" in DOC
    assert "no shared password is stored" in DOC


import unittest

class TradeOrderSchemaDraftContract(unittest.TestCase):
    def test_schema_is_separate_and_write_disabled(self):
        order_sql = (ROOT / "supabase/drafts/063_trade_orders_reservations.draft.sql").read_text().lower()
        for required in (
            "create table public.store_trade_orders",
            "create table public.store_trade_order_items",
            "create table public.store_trade_receivables",
            "unit_order_enabled boolean not null default false",
            "trade_orders_read_scoped",
            "trade_order_items_read_scoped",
            "trade_receivables_read_scoped",
            "revoke all on public.store_trade_orders",
            "no rpc can create an order",
        ):
            self.assertIn(required, order_sql)
        self.assertNotIn("trade_create_order", order_sql)
        self.assertNotIn("create or replace function", order_sql)
        self.assertNotIn("alter table public.orders", order_sql)
