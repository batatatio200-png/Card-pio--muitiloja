from pathlib import Path
import re
from tree_sitter import Language,Parser
import tree_sitter_javascript as js
root=Path(__file__).resolve().parents[1]
w=(root/"waiter.html").read_text();a=(root/"admin.html").read_text();sql=(root/"supabase/migrations/20261124030000_delivery_after_kitchen_ready_and_bill_attendants.sql").read_text().lower()
for s in ["Aguardando a cozinha liberar o pedido","o.status!=='ready'","waiter_guest_mark_item_delivered"]: assert s.lower() in w.lower(),s
for s in ["included_orders","Atendido por:","order.items","Ver conta completa do cliente","get_pending_table_bills","adminCloseTableBillDialog').close()","addAdminCustomerBillShare(row,pendingBill)","wrap.classList.toggle('hidden',!mpEnabled)"]: assert s.lower() in a.lower(),s
for s in ["v_order.status<>'ready'","a cozinha ainda não marcou","included_orders","served_by","product_name_snapshot"]: assert s in sql,s
parser=Parser(Language(js.language()))
for file,text in [("waiter",w),("admin",a)]:
 for script in re.findall(r"<script>(.*?)</script>",text,re.S): assert not parser.parse(script.encode()).root_node.has_error,file
print("PASS kitchen-ready delivery guard; ADM bill shows each order, attendant and items; JavaScript syntax")
