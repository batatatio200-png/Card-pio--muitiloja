from pathlib import Path
import re
from tree_sitter import Language, Parser
import tree_sitter_javascript as js

root = Path(__file__).resolve().parents[1]
html = (root / 'admin.html').read_text()
assert 'id="tableBillPostPaymentActions"' in html
assert 'function showTableBillReleaseActions(bill)' in html
assert "title.textContent='Pagamento da Mesa '+bill.table_number+' confirmado.'" in html
assert "release.textContent='Liberar Mesa '+bill.table_number" in html
assert "keep.textContent='Manter mesa ocupada'" in html
assert "if(!window.confirm('Confirmar que a Mesa '+bill.table_number+' está vazia e pode voltar a aceitar pedidos?'))return" in html
assert "sb.rpc('close_store_table',{p_table_id:bill.table_id})" in html
assert "await loadPendingTableBills();await loadOrders();await loadTables();showTableBillReleaseActions(bill)" in html
# The server-side RPC remains the final authority and must reject any unpaid orders or open bill.
sql = (root / 'supabase/migrations/20261124060000_table_session_customer_name_reference_qr.sql').read_text().lower()
start = sql.find('create or replace function public.close_store_table')
end = sql.find('create or replace function public.waiter_guest_close_table', start)
close_rpc = sql[start:end]
assert 'public.is_store_admin' not in close_rpc  # individual close uses role membership below
assert "m.role in ('owner','admin','cashier','waiter')" in close_rpc
assert "b.status='pending'" in close_rpc
assert "o.payment_status<>'paid'" in close_rpc
# JavaScript syntax, including all inline scripts in this large static HTML page.
parser = Parser(Language(js.language()))
for index, script in enumerate(re.findall(r'<script>(.*?)</script>', html, re.S)):
    assert not parser.parse(script.encode()).root_node.has_error, index
print('PASS ADM post-payment release option, explicit choice, protected RPC, and inline JS syntax')
assert "if(!currentStore||!(['owner','admin'].includes(currentStore.membership_role)))" in html
print('Confirmed payment view is restricted to the store owner/admin; no automatic table release occurs.')
