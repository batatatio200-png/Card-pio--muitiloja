from pathlib import Path
import re
from tree_sitter import Language,Parser
import tree_sitter_javascript as js
root=Path(__file__).resolve().parent.parent
track=(root/'track.html').read_text();web=(root/'web.html').read_text();sql=(root/'supabase/migrations/20261123224000_order_receipt_identity.sql').read_text().lower();test=(root/'tests/customer_identity_rollback.sql').read_text()
assert 'receiptidentity' in track.lower() and "'cliente: '+receipt.customer_name" in track.lower() and "'pedido lançado por '+receipt.created_by_display_name" in track.lower()
assert 'cliente: Ana' in track or 'Cliente: '+"'+receipt.customer_name" in track
assert 'Seu nome aparece na comanda junto à mesa' in web and 'customerName' in web
assert "'created_by_display_name',o.created_by_display_name" in sql
assert "'customer_name',case" in sql and "'mesa '||coalesce(o.table_number,'')||' — %'" in sql
assert "'customer_phone'" not in sql and "'customer_email'" not in sql and "'tracking_token'," not in sql
assert 'waiter attribution vs customer name' in test.lower() and 'private field' in test.lower()
p=Parser(Language(js.language()))
for name in ['track.html','web.html']:
 content=(root/name).read_text()
 for script in re.findall(r'<script>(.*?)</script>',content,re.S):assert not p.parse(script.encode()).root_node.has_error,name
print('PASS: table plus customer/waiter name labels, no contact exposure, JS syntax')
