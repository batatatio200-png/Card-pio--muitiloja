from pathlib import Path
from bs4 import BeautifulSoup
from tree_sitter import Language, Parser
import tree_sitter_javascript as javascript

s=(Path(__file__).resolve().parents[1]/'waiter.html').read_text()
parser=Parser(Language(javascript.language()))
for i,node in enumerate(BeautifulSoup(s,'html.parser').find_all('script')):
    if node.string and 'const db=' in node.string:
        assert not parser.parse(node.string.encode()).root_node.has_error, i
assert 'id="waiterDeliveredHistory"' in s and 'waiter_guest_delivered_order_history' in s
assert 'waiter_delivered_order_history' in s
assert "status==='delivered'||o.status==='cancelled'" in s
assert "o.status!=='delivered'&&o.status!=='cancelled'" in s
assert "setInterval(()=>{if(!document.hidden){loadAssignedOrders();if($('waiterDeliveredHistory').open)loadWaiterDeliveredHistory()}},15000)" in s
assert "setInterval(()=>{if(!document.hidden)refreshOrderStatus()},15000)" in s
assert "if(!activeOrders.length)box.textContent=archived.length?'Nenhum pedido em andamento nesta mesa.'" in s
print('PASS waiter: delivered/cancelled orders move to collapsed history; ready queue/session/table refresh at 15s.')
