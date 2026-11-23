from pathlib import Path
import re
root=Path(__file__).resolve().parents[1]
w=(root/'waiter.html').read_text();a=(root/'admin.html').read_text();sql=(root/'supabase/migrations/20261123235500_table_bill_whole_table_payment.sql').read_text().lower();edge=(root/'supabase/functions/create-table-bill-pix/index.ts').read_text();webhook=(root/'supabase/functions/mercadopago-webhook/index.ts').read_text()
for phrase in ['Fechar comanda inteira','tableBillPaymentMethod','waiter_guest_create_table_bill','waiter_create_table_bill','waiter_guest_table_bill_status','functions/v1/create-table-bill-pix','pix_qr_enabled','get_public_store_payment_options','pix pela maquininha']:
 assert phrase.lower() in w.lower(),phrase
for phrase in ['get_pending_table_bills','order_ids','Confirmar recebimento e dar baixa na comanda','confirm_table_bill_manual_payment','pendingBillOrderIds','window.confirm']:
 assert phrase.lower() in a.lower(),phrase
for phrase in ['table_bill_payments','sum(o.total)','array_agg(o.id','waiter_guest_create_table_bill','waiter_create_table_bill','confirm_table_bill_manual_payment','apply_table_bill_pix_webhook','reject_order_during_open_table_bill','waiter_guest_table_bill_status']:
 assert phrase in sql,phrase
assert 'external_reference: `table-bill:${bill.id}`' in edge and 'idempotency_key' in edge
assert 'table-bill:' in webhook and 'apply_table_bill_pix_webhook' in webhook
assert 'customer_phone' not in sql and 'SUPABASE_SERVICE_ROLE_KEY' in edge and 'TEST-ACCESS-TOKEN-FAKE' not in edge
for name,content in [('waiter',w),('admin',a)]:
 assert re.findall(r'<script>(.*?)</script>',content,re.S),name
print('PASS: bill-all sum, payment methods, pix/manual fallback, ADM confirmation, server lock, webhook and privacy contracts')
