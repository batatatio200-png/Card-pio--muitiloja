from pathlib import Path
import re
from tree_sitter import Language, Parser
import tree_sitter_javascript as js
root=Path(__file__).resolve().parents[1]
w=(root/'waiter.html').read_text();web=(root/'web.html').read_text();admin=(root/'admin.html').read_text()
for marker in ['tableSessionCustomerName','tableSessionReference','waiter_guest_open_table_for_customer','waiter_open_table_for_customer','service_customer_name','service_reference','Abrir comanda da mesa']:
    assert marker in w,marker
# Reopening an occupied table with a saved customer/reference skips the name dialog.
assert "t.status==='occupied'&&String(t.service_customer_name||'').trim()?{customerName:String(t.service_customer_name).trim(),reference:t.service_reference||null}:await askTableSession(t)" in w
for marker in ['get_public_table_service_session','loadTableSessionCustomer','name.readOnly=true','session.reference','Seu pedido será incluído nessa comanda']:
    assert marker in web,marker
assert 'Referência: '+"'+o.address_complement" in admin
parser=Parser(Language(js.language()))
for filename,html in [('waiter',w),('web',web),('admin',admin)]:
    for i,script in enumerate(re.findall(r'<script>(.*?)</script>',html,re.S)):
        assert not parser.parse(script.encode()).root_node.has_error,(filename,i)
print('PASS waiter customer/reference dialog, public QR checkout prefill, admin reference, JavaScript syntax')
