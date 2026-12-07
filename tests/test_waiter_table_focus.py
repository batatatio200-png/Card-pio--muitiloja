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
assert "$('tableWork').classList.remove('hidden');setTableFocusMode(true);$('tableTitle').textContent='Mesa '+t.table_number" in html
assert "$('backToTables').onclick=()=>{$('tableWork').classList.add('hidden');setTableFocusMode(false);table=null;" in html
assert "$('release').onclick=async()=>" in html and "setTableFocusMode(false);table=null;await loadTables()" in html
assert 'a comanda continua aberta para novos pedidos.' in html
# Keep order entry incremental: successful submit clears only the selection and refreshes orders.
assert "quantities={};renderMenu();$('notes').value='';$('orderMsg').textContent=activeServiceSession?'Pedido enviado." in html
parser = Parser(Language(js.language()))
for i, script in enumerate(re.findall(r'<script>(.*?)</script>', html, re.S)):
    assert not parser.parse(script.encode()).root_node.has_error, i
print('PASS waiter table focus screen, return paths, incremental ordering, and inline JavaScript syntax')
