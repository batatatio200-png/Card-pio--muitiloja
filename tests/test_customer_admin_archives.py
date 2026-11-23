from pathlib import Path
from bs4 import BeautifulSoup
from tree_sitter import Language, Parser
import tree_sitter_javascript as javascript
root=Path(__file__).resolve().parents[1]
web=(root/'web.html').read_text()
admin=(root/'admin.html').read_text()
parser=Parser(Language(javascript.language()))
for filename,s in [('web',web),('admin',admin)]:
    for i,node in enumerate(BeautifulSoup(s,'html.parser').find_all('script')):
        if node.string and ('const db=' in node.string or 'const sb=' in node.string):
            assert not parser.parse(node.string.encode()).root_node.has_error,(filename,i)
assert 'publicSessionRefreshTimer=setInterval(()=>{if(!document.hidden)loadPublicServiceSession()},15000)' in web
assert 'Acompanhar pedido' in web and 'tracking_token' in web
assert "o.status==='cancelled'||o.status==='delivered'" in admin
assert "o.status!=='cancelled'&&o.status!=='delivered'" in admin
assert 'Entregues ainda não pagos continuam identificados lá' in admin
assert 'setInterval(()=>{const panel=document.getElementById(\'ordersPanel\')' in admin
print('PASS customer QR refreshes its session order history; ADM sorts all delivered records into history while retaining payment info.')
