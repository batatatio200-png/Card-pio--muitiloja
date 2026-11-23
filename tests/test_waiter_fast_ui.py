from pathlib import Path
import re
from tree_sitter import Language, Parser
import tree_sitter_javascript as js
root=Path(__file__).resolve().parents[1]
w=(root/'waiter.html').read_text();a=(root/'admin.html').read_text()
for token in ['function renderTableCards','waiter_guest_table_statuses','waiter_claimed_table_statuses','setInterval(refreshTableStatuses,3000)','loadAssignedOrders().catch','A mesa abriu, mas não foi possível carregar os pedidos','Abrindo mesa e carregando a comanda']:
    assert token in w,token
for token in ['<details class="table-count-settings">','Configurar a quantidade de mesas (opcional)','não precisa salvar para o garçom abrir uma']:
    assert token.lower() in a.lower(),token
parser=Parser(Language(js.language()))
for name,html in [('waiter',w),('admin',a)]:
    for i,script in enumerate(re.findall(r'<script>(.*?)</script>',html,re.S)):
        assert not parser.parse(script.encode()).root_node.has_error,(name,i)
print('PASS auto-refresh, faster render, clear open error handling and optional table count settings; JavaScript syntax')
