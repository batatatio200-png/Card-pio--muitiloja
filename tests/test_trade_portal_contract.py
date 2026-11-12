from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
PORTAL = (ROOT / "trade-portal.html").read_text()
ADMIN = (ROOT / "trade-admin.html").read_text()
SQL = (ROOT / "supabase/drafts/061_store_trade_credit.draft.sql").read_text()
ADDON = (ROOT / "supabase/drafts/061_trade_portal_access.draft.sql").read_text()

class TradePortalContract(unittest.TestCase):
    def test_separate_read_only_portal(self):
        self.assertIn('signInWithPassword', PORTAL)
        self.assertIn('store_trade_catalog_items', PORTAL)
        self.assertIn('store_trade_credit_ledger', PORTAL)
        self.assertIn('Pedidos a prazo ainda não estão habilitados', PORTAL)
        self.assertNotIn('create_public_order', PORTAL)
        self.assertNotIn('create_credit_order', PORTAL)

    def test_admin_management_is_bounded_and_no_invite_or_provision_bypass(self):
        self.assertIn('store_trade_customers', ADMIN)
        self.assertIn('store_trade_credit_terms', ADMIN)
        self.assertIn('store_trade_catalog_items', ADMIN)
        self.assertIn('w>o', ADMIN)
        self.assertIn('dp>100', ADMIN)
        self.assertIn('fp<0', ADMIN)
        self.assertNotIn('.insert(', ADMIN)
        self.assertNotIn('create_invite', ADMIN)

    def test_database_contract_security(self):
        self.assertIn('revoke all on public.store_trade_invites from public, anon, authenticated', SQL)
        self.assertIn('revoke insert, update, delete on public.store_trade_credit_ledger from anon, authenticated', SQL)
        self.assertIn('is_visible = true', SQL)
        self.assertNotIn('trade_customers_self_register_pending', SQL)
        self.assertIn('revoke insert on public.store_trade_customers from public, anon, authenticated', SQL)
        self.assertIn('weekly_limit >= 0 and weekly_limit <= overall_limit', SQL)
        self.assertIn('discount_percent between 0 and 100', SQL)
        self.assertIn('public.is_store_admin(store_id)', SQL)
        self.assertIn('products_trade_customer_read', ADDON)
        self.assertIn('stores_trade_customer_read', ADDON)
        self.assertNotIn('create_credit_order', SQL + ADDON)

if __name__ == '__main__':
    unittest.main()
