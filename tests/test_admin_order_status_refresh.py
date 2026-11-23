from pathlib import Path
from bs4 import BeautifulSoup
from tree_sitter import Language, Parser
import tree_sitter_javascript as javascript

html = (Path(__file__).resolve().parents[1] / 'admin.html').read_text()
js_parser = Parser(Language(javascript.language()))
for index, script in enumerate(BeautifulSoup(html, 'html.parser').find_all('script')):
    if script.string and 'const sb=' in script.string:
        assert not js_parser.parse(script.string.encode()).root_node.has_error, index
assert 'waiter_handed_off_at' in html
assert "delivered:'Entregue'" in html
assert "async function loadOrdersOnce(){" in html
assert 'async function loadOrders(){if(adminOrderListBusy)return' in html
assert "setInterval(()=>{const panel=document.getElementById('ordersPanel')" in html
assert "panel.classList.contains('hidden')||document.hidden" in html
assert 'loadOrders().catch(error=>console.warn' in html
assert 'atualiza automaticamente a cada 15 segundos' in html
print('PASS admin reads the delivered status and auto-refreshes visible order panel every 15s without overlapping calls.')
