from pathlib import Path
from html.parser import HTMLParser
import re
root=Path(__file__).resolve().parent.parent
ui=(root/'waiter.html').read_text().lower()
sql=(root/'supabase/migrations/20261123201500_waiter_weight_products.sql').read_text().lower()
assert "p.sale_type='unit'" not in sql
assert "'sale_type',p.sale_type" in sql and "'weight_label',p.weight_label" in sql
assert "p.sale_type==='weight'" in ui and "(q+.1)*10)/10" in ui and "(q-.1)*10)/10" in ui
assert "math.round(q*1000)+' g'" in ui and "weighted?'/kg':' cada'" in ui
assert "quantity:p.id" not in ui and "quantity:quantities[p.id]" in ui
assert "mark_table_order_item_delivered" in ui and "entregue por" in ui
for script in re.findall(r'<script>(.*?)</script>',ui,re.S):
    assert script.strip()
print('PASS waiter lists weight products, selects 100 g steps, quotes proportional estimate, sends kg quantity, preserves item delivery')
