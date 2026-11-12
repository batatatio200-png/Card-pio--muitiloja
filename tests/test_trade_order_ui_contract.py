from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[1]
PORTAL=(ROOT/'trade-portal.html').read_text()
ADMIN=(ROOT/'trade-admin.html').read_text()
class TradeOrderUiContract(unittest.TestCase):
 def test_order_ui_is_separately_gated_and_calls_private_rpc_only(self):
  self.assertIn('ENABLE_TRADE_ORDER_UI===true',PORTAL)
  self.assertIn("t?.enabled===true",PORTAL)
  self.assertIn("client.rpc('trade_order_reserve'",PORTAL)
  self.assertIn("Pedidos a prazo ainda não estão habilitados",PORTAL)
  self.assertNotIn('create_public_order',PORTAL)
  self.assertIn('unit_order_enabled',PORTAL)
  self.assertIn("select('product_id,price_mode,fixed_price,discount_percent,unit_order_enabled')",PORTAL)
  self.assertIn('store_trade_orders',PORTAL)
  self.assertIn('store_trade_payments',PORTAL)
  self.assertIn('Meu extrato e cobranças',PORTAL)
  self.assertIn('Saldo em aberto',PORTAL)
  self.assertIn('Documento informativo — não é nota fiscal',PORTAL)
  self.assertIn('printTradeStatement',PORTAL)
  self.assertIn("receipt?.status==='open'?Math.max(0,Number(receipt.amount)-paid):0",PORTAL)
  self.assertIn("receipt?.status==='cancelled'?'<span class=\"pill\">Cancelada</span>':''",PORTAL)
 def test_admin_payment_cancel_controls_are_gated_and_confirmed(self):
  self.assertIn('ENABLE_TRADE_CREDIT_ADMIN===true',ADMIN)
  self.assertIn("trade_record_payment",ADMIN)
  self.assertIn('p_confirmed_external_receipt:true',ADMIN)
  self.assertIn('Confirma que recebeu e conferiu',ADMIN)
  self.assertIn('trade_cancel_reserved_order',ADMIN)
  self.assertIn('Isso não devolve o limite semanal utilizado',ADMIN)
  self.assertIn("p.trade_sale_type==='unit'",ADMIN)
  self.assertIn('unit_order_enabled',ADMIN)
  self.assertNotIn('create_public_order',ADMIN)
if __name__=='__main__':unittest.main()
