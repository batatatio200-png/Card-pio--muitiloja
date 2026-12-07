from pathlib import Path
import re
from tree_sitter import Language, Parser
import tree_sitter_javascript as js

root=Path(__file__).resolve().parents[1]
w=(root/'waiter.html').read_text(); web=(root/'web.html').read_text(); admin=(root/'admin.html').read_text()
# Table opens use the table number as the non-personal session label; no name or
# umbrella/reference dialog is shown. Keep the table QR token flow intact.
for marker in ["customerName:String(t.service_customer_name||('Mesa '+t.table_number)).trim(),reference:null", "waiter_guest_open_table_for_customer", "waiter_open_table_for_customer", "O número da mesa já identifica o atendimento"]:
    assert marker in w,marker
for marker in ['tableSessionCustomerName','tableSessionReference','askTableSession']:
    assert marker not in w,marker
assert "$('tableTitle').textContent='Mesa '+t.table_number" in w
# A fixed table QR locks service mode and mesa, hides customer-name field and
# assigns a neutral Mesa N label without asking for personal name/reference.
for marker in ["id=\"customerNameWrap\"", "id=\"fulfillmentWrap\"", "tableQrNumber&&table", "name.value='Mesa '+tableQrNumber", "name.required=false", "await loadTableSessionCustomer()"]:
    assert marker in web,marker
assert "document.getElementById('tableWrap').classList.toggle('hidden',!table||!!tableQrNumber)" in web
for marker in ['get_public_table_service_session','name.readOnly=true','Seu pedido será incluído nessa comanda']:
    assert marker in web,marker
assert 'Referência: ' + "'+o.address_complement" in admin
parser=Parser(Language(js.language()))
for filename,html in [('waiter',w),('web',web),('admin',admin)]:
    for i,script in enumerate(re.findall(r'<script>(.*?)</script>',html,re.S)):
        assert not parser.parse(script.encode()).root_node.has_error,(filename,i)
print('PASS fixed table QR hides redundant mesa/name fields; waiter opens mesa without customer/reference dialog; JavaScript syntax')
