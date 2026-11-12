from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[1]
SQL=(ROOT/'supabase/drafts/074_trade_statements.draft.sql').read_text().lower()
PORTAL=(ROOT/'trade-portal.html').read_text()
ADMIN=(ROOT/'trade-admin.html').read_text()
RUNTIME=(ROOT/'tests/statements_runtime_lab_rollback.sql').read_text().lower()
class TradeStatementsContract(unittest.TestCase):
 def test_immutable_private_statement_and_snapshot(self):
  self.assertIn('create table public.store_trade_statements',SQL)
  self.assertIn('unique (store_id, customer_id, receivable_id)',SQL)
  self.assertIn('trade_statements_immutable',SQL)
  self.assertIn('before update or delete',SQL)
  self.assertIn("'not_a_fiscal_invoice', true",SQL)
  self.assertIn('revoke all on public.store_trade_statements from public, anon, authenticated',SQL)
  self.assertIn('grant select on public.store_trade_statements to authenticated',SQL)
  self.assertIn('public.is_store_admin(store_id)',SQL)
 def test_statement_runtime_is_scoped_and_survives_payment(self):
  for marker in ['statement amount/items snapshot incorrect','customer cannot read own statement','unrelated user read statement','statement update succeeded','statement snapshot changed after payment','rollback;']:
   self.assertIn(marker,RUNTIME)
 def test_client_exposes_only_informational_statement_and_due_alert(self):
  self.assertIn("store_trade_statements",PORTAL)
  self.assertIn('Documento informativo — não é nota fiscal',PORTAL)
  self.assertIn('vencida(s)',PORTAL)
  self.assertIn('vencem nos próximos 3 dias',PORTAL)
  self.assertIn('Ver / imprimir resumo',PORTAL)
  self.assertIn('const snap=statement.snapshot',PORTAL)
  self.assertIn('(snap.items||[]).map',PORTAL)
  self.assertIn('Valor original emitido',PORTAL)
  self.assertIn('Resumos são informativos, não fiscais.',ADMIN)
  self.assertNotIn('emit_nf',SQL+PORTAL.lower())
  self.assertNotIn('fiscal_invoice_provider',SQL+PORTAL.lower())
  self.assertNotIn('cobranca_real',SQL+PORTAL.lower())
if __name__=='__main__':unittest.main()
