from pathlib import Path
import re
from tree_sitter import Language, Parser
import tree_sitter_javascript as js
root=Path(__file__).resolve().parents[1]
admin=(root/"admin.html").read_text()
sql=(root/"supabase/migrations/20261124001000_product_inventory_opening_restock_sales.sql").read_text().lower()
history=(root/"supabase/migrations/20261124001100_product_inventory_history_zero_opening.sql").read_text().lower()
for value in ["productTrackStock","productOpeningStock","enable_product_stock","restock_product","get_product_inventory","get_product_inventory_history","Repor estoque","Histórico"]: assert value.lower() in admin.lower(),value
for value in ["alter table public.products add column if not exists track_stock","create table if not exists public.product_inventory","create table if not exists public.product_inventory_movements","restock_product","quantity_on_hand=quantity_on_hand-v_item.quantity","estoque insuficiente","alter function public.create_public_order(","restore_stock_for_cancelled_order","guard_product_stock_tracking"]: assert value in sql,value
assert "movement_type='opening'" in history and "product_inventory_movement_delta_check" in history
parser=Parser(Language(js.language()))
for script in re.findall(r"<script>(.*?)</script>",admin,re.S): assert not parser.parse(script.encode()).root_node.has_error
print("PASS admin stock opening/restock/history, server-side atomic sales and refund movement contracts; JavaScript syntax")
