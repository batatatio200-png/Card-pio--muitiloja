from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[1]
SQL=(ROOT/'supabase/drafts/071_trade_acl_hardening.draft.sql').read_text().lower()
RUNTIME=(ROOT/'tests/reserve_runtime_lab_rollback.sql').read_text().lower()
class AclHardeningContract(unittest.TestCase):
 def test_privileges_minimized_and_rpc_only_writes(self):
  self.assertIn('revoke all on table',SQL)
  self.assertIn('from public, anon, authenticated',SQL)
  for table in ['store_trade_invites','store_trade_credit_ledger','store_trade_orders','store_trade_order_items','store_trade_receivables','store_trade_payments']:
   self.assertIn(table,SQL)
  self.assertIn('grant update (enabled, overall_limit, weekly_limit',SQL)
  self.assertIn('grant update (is_visible, price_mode, fixed_price',SQL)
  self.assertIn('revoke insert, update, delete, truncate',SQL)
 def test_runtime_rls_customer_and_admin_contexts(self):
  self.assertIn('set local role authenticated',RUNTIME)
  self.assertIn('customer changed own credit limit',RUNTIME)
  self.assertIn('customer ledger write unexpectedly succeeded',RUNTIME)
  self.assertIn('store admin should see only own store customer row',RUNTIME)
if __name__=='__main__':unittest.main()
