from pathlib import Path
import re
from tree_sitter import Language, Parser
import tree_sitter_javascript as javascript
r=Path(__file__).resolve().parent.parent
ui=(r/'admin.html').read_text()
sql=(r/'supabase/migrations/20261123203000_order_item_prep_stations.sql').read_text().lower()
assert 'id="productstation"' in ui.lower()
assert 'value="kitchen"' in ui.lower() and 'value="bar"' in ui.lower() and 'value="general"' in ui.lower()
assert "prep_station:document.getelementbyid('productstation').value" in ui.lower()
assert "document.getelementbyid('productstation').value=p.prep_station||'general'" in ui.lower()
assert "select('id,name,description,price,weight_label,sale_type,prep_station,is_available,category_id,image_path')" in ui.lower()
assert "order_item_delivery_audit" not in ui.lower() or 'mark_table_order_item_delivered' in ui.lower()
assert 'before insert on public.order_items' in sql
assert "select coalesce(p.prep_station,'general')" in sql
assert "prep_station in ('kitchen','bar','general')" in sql
assert 'revoke all on function public.set_order_item_prep_station()' in sql
assert "items||[]).filter(x=>(x.prep_station||'general')===station" in ui
assert "stationbtn.onclick=()=>printorderreceipt(o,stationitems,station)" in ui.lower()
assert "setor '+escapeReceipt".lower() in ui.lower()
# kitchen tickets omit phone/address; these stay on the full receipt only.
assert "const customerdetails=sector?" in ui.lower()
p=Parser(Language(javascript.language()))
bad=[i for i,script in enumerate(re.findall(r'<script>(.*?)</script>',ui,re.S)) if p.parse(script.encode()).root_node.has_error]
assert not bad,bad
print('PASS product sector settings, order-time snapshot, separate per-sector tickets, privacy, JS syntax')
