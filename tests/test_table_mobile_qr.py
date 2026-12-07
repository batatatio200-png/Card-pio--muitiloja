from pathlib import Path
import re
from tree_sitter import Language,Parser
import tree_sitter_javascript as js
r=Path(__file__).resolve().parent.parent
admin=(r/'admin.html').read_text();waiter=(r/'waiter.html').read_text();m=(r/'supabase/migrations/20261123211500_waiter_qr_context_origin.sql').read_text().lower()
assert 'table-manager-row' in admin and 'table-manager-actions' in admin and 'table-manager-url' in admin
assert "open.textcontent='abrir mesa'" in admin.lower() and "printone.textcontent='imprimir qr'" in admin.lower()
assert '@media(max-width:580px)' in admin and 'grid-template-columns:repeat(2,minmax(0,1fr))' in admin
assert "new url('web.html',location.origin)" in waiter.lower()
assert "url.searchparams.set('loja',ctx.store.slug)" in waiter.lower() and "url.searchparams.set('mesa',string(t.table_number))" in waiter.lower()
assert "url.searchparams.set('mesa_token',token)" in waiter.lower()
assert "if(ctx.store.table_origin)url.searchparams.set('origem',ctx.store.table_origin)" in waiter.lower()
assert "new qrcode(box,{text:tablemenuurl" in waiter.lower()
assert "showtableqr(t)" in waiter.lower() and 'mostre este qr ao cliente' in waiter.lower()
assert "copytablemenulink" in waiter.lower() and "openTableMenuLink" in waiter
assert "'table_origin',(select o.origin_key from public.store_qr_origins" in m
p=Parser(Language(js.language()))
for f in [admin,waiter]:
 for script in re.findall(r'<script>(.*?)</script>',f,re.S): assert not p.parse(script.encode()).root_node.has_error
print('PASS: mobile table cards wrap; waiter QR preserves mesa/origin and includes per-table token; JS syntax')
