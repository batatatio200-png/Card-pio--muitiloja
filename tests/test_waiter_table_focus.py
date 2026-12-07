from pathlib import Path
import re
from tree_sitter import Language, Parser
import tree_sitter_javascript as js

root = Path(__file__).resolve().parents[1]
html = (root / 'waiter.html').read_text()
assert 'id="waiterDashboardHeader"' in html
assert 'id="tableOrderPanel"' in html
assert 'function setTableFocusMode(enabled)' in html
assert "$('app').classList.toggle('waiter-table-focus',enabled)" in html
assert "document.body.classList.toggle('waiter-table-focus',enabled)" in html
assert 'body.waiter-table-focus main>header#waiterDashboardHeader{display:none!important}' in html
assert '#app.waiter-table-focus>:not(#tableWork):not(#tableOrderPanel){display:none!important}' in html
assert "$('tableWork').classList.remove('hidden');setTableFocusMode(true);$('waiterOrdersHeading').textContent='Comanda da mesa';$('tableTitle').textContent='Mesa '+t.table_number" in html
assert "$('backToTables').onclick=()=>{$('tableWork').classList.add('hidden');setTableFocusMode(false);table=null;" in html
assert "$('release').onclick=async()=>" in html and "setTableFocusMode(false);table=null;await loadTables()" in html
assert 'a comanda continua aberta para novos pedidos.' in html
# Keep order entry incremental: successful submit clears only the selection and refreshes orders.
assert "quantities={};renderMenu();$('notes').value='';$('orderMsg').textContent=activeServiceSession?'Pedido enviado." in html
parser = Parser(Language(js.language()))
for i, script in enumerate(re.findall(r'<script>(.*?)</script>', html, re.S)):
    assert not parser.parse(script.encode()).root_node.has_error, i
print('PASS waiter table focus screen, return paths, incremental ordering, and inline JavaScript syntax')
from bs4 import BeautifulSoup
soup=BeautifulSoup(html,'html.parser')
assert soup.select_one('#tableWork #waiterMenuContent #menu')
assert soup.select_one('#tableWork #tableOrderPanel #orders')
assert soup.select_one('details#waiterQrDetails #tableQrCard #tableMenuQr')
assert soup.select_one('details#waiterQrDetails #serviceSessionQrCard #serviceSessionQr')
assert 'showWaiterView(\'orders\')' in html
assert "$('showWaiterMenu').onclick=()=>showWaiterView('menu')" in html
assert "$('tableWork').classList.remove('hidden');setTableFocusMode(true);$('waiterOrdersHeading').textContent='Pedidos da comanda';$('tableTitle').textContent='Comanda avulsa — '" in html
print('PASS order/menu view controls, existing QR and both table/session paths')
