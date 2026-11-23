from pathlib import Path
import re
from tree_sitter import Language,Parser
import tree_sitter_javascript as js
root=Path(__file__).parent
w=(root/'waiter.html').read_text();a=(root/'admin.html').read_text();web=(root/'web.html').read_text();sql=(root/'20261124080000_service_session_open_hours_after_close_products.sql').read_text()
checks={
'create failure is shown inside the modal':'serviceSessionCreateMessage' in w and 'feedback.textContent=error.message' in w,
'success immediately shows QR':'showServiceSessionQr(s);await loadOrders()' in w,
'opening is no longer hard-limited to 18h':"v_now>=v_cutoff" not in sql and 'Comandas avulsas podem ser abertas até as 18h' not in sql,
'new session requires store open':"if not v_store.is_open then raise exception 'A loja está fechada" in sql,
'session lasts to local end of day':"(now() at time zone 'America/Sao_Paulo')::date+1" in sql,
'product after-hours flag defaults closed':"available_when_closed boolean not null default false" in sql,
'admin exposes per-product after-close toggle':'Permitir após fechar' in a and 'available_when_closed' in a,
'QR menu removes non-permitted items after close':'items=items.filter(p=>allowed.has(String(p.id))&&p.available_when_closed===true)' in web,
'QR can still open cart after store closes':'store.is_open===false&&!serviceSessionToken' in web,
'server blocks kitchen products after close via both APIs':"A loja fechou a cozinha. Só itens liberados" in sql and sql.count('not p.available_when_closed')>=2,
'order insert trigger only opens for a live session':'current_setting(\'app.waiter_service_session_id\'' in sql and 'A loja está fechada e não está recebendo pedidos.' in sql,
}
for k,v in checks.items():print(('PASS' if v else 'FAIL'),k);assert v,k
parser=Parser(Language(js.language()))
for name,text in [('waiter',w),('admin',a),('web',web)]:
 for i,script in enumerate(re.findall(r'<script>(.*?)</script>',text,re.S)):assert not parser.parse(script.encode()).root_node.has_error,(name,i)
print('PASS JS syntax')
