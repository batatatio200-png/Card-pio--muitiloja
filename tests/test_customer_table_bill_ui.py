from pathlib import Path
import re
from tree_sitter import Language,Parser
import tree_sitter_javascript as js
root=Path(__file__).resolve().parents[1]
w=(root/"waiter.html").read_text();a=(root/"admin.html").read_text();c=(root/"table-bill.html").read_text();sql=(root/"supabase/migrations/20261124020000_public_table_bill_receipt_and_admin_close.sql").read_text().lower();edge=(root/"supabase/functions/create-table-bill-pix/index.ts").read_text()
for x in ["appendCustomerBillShare","TOTAL PARA O CLIENTE PAGAR","table-bill.html","Abrir conta do cliente","Copiar link da conta","Somente o ADM pode confirmar"]: assert x.lower() in w.lower(),x
for x in ["Fechar conta e mostrar ao cliente","TOTAL A COBRAR DO CLIENTE","admin_create_table_bill","Mostrar conta ao cliente","confirm_table_bill_manual_payment"]: assert x.lower() in a.lower(),x
for x in ["get_public_table_bill","total a pagar","Itens da conta","payment_source","qr_code_base64","Somente o ADM"]: assert x.lower() in c.lower(),x
for x in ["add column if not exists public_token","get_public_table_bill","admin_create_table_bill","confirm_table_bill_manual_payment","status=case when status='paid' then 'paid' else 'pending' end"]: assert x in sql,x
assert 'awaiting_admin_confirmation' in edge and 'payment_status: status === "paid" ? "pending"' in edge
parser=Parser(Language(js.language()))
for name,text in [("waiter",w),("admin",a),("customer receipt",c)]:
 for script in re.findall(r"<script>(.*?)</script>",text,re.S): assert not parser.parse(script.encode()).root_node.has_error,name
print("PASS receipt share + total, admin-only settlement UI and SQL/webhook contracts; JavaScript syntax")
