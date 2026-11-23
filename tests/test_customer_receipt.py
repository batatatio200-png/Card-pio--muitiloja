from pathlib import Path
import re
from tree_sitter import Language,Parser
import tree_sitter_javascript as js
root=Path(__file__).resolve().parent.parent
track=(root/'track.html').read_text(); waiter=(root/'waiter.html').read_text(); web=(root/'web.html').read_text(); sql=(root/'supabase/migrations/20261123223500_customer_order_receipt.sql').read_text().lower()
for x in ['Seu pedido','get_public_order_receipt','receiptItems','receiptTotals','Ainda não entregue','total','partner-proximity-client.js','track-entry-ui.js']:
 assert x in track,x
for x in ['QR e link deste pedido','waiter_guest_order_tracking_token','waiter_order_tracking_token','shareOrderDialog','showOrderTracking','acesso']:
 assert x in waiter,x
assert "tracking.searchParams.set('origem',qrOrigin)" in web and 'window.location.assign(trackingUrl)' in web
assert 'customer_phone' not in sql and 'customer_name' not in sql
assert 'waiter_guest_table_orders' in sql and 'waiter_table_orders' in sql and "p_token uuid" in sql
p=Parser(Language(js.language()))
for name,content in [('track',track),('waiter',waiter),('web',web)]:
 for script in re.findall(r'<script>(.*?)</script>',content,re.S):
  assert not p.parse(script.encode()).root_node.has_error,name
print('PASS customer item receipt, statuses and partner banner preserved; waiter token authorization and QR; JS parse')
