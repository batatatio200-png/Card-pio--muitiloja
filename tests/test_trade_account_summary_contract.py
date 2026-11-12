from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[1]
SQL=(ROOT/'supabase/drafts/075_trade_account_summary.draft.sql').read_text().lower()
PORTAL=(ROOT/'trade-portal.html').read_text()
RUNTIME=(ROOT/'tests/statements_runtime_lab_rollback.sql').read_text().lower()
class AccountSummaryContract(unittest.TestCase):
 def test_server_summary_all_open_receivables_scoped_and_read_only(self):
  self.assertIn('create or replace function public.trade_account_summary',SQL)
  self.assertIn("set search_path = ''",SQL)
  self.assertIn("r.status='open'",SQL)
  self.assertIn("c.user_id=(select auth.uid())",SQL)
  self.assertIn('revoke all on function public.trade_account_summary(uuid,uuid) from public, anon',SQL)
  self.assertIn('grant execute on function public.trade_account_summary(uuid,uuid) to authenticated',SQL)
  self.assertIn("client.rpc('trade_account_summary'",PORTAL)
  self.assertIn('Saldo em aberto',PORTAL)
  self.assertIn('Não foi possível calcular o saldo completo',PORTAL)
 def test_runtime_customer_summary_and_outsider_denied(self):
  self.assertIn('server customer account summary incorrect',RUNTIME)
  self.assertIn('unrelated user read account summary',RUNTIME)
  self.assertIn('rollback;',RUNTIME)
if __name__=='__main__':unittest.main()
