from pathlib import Path
import re
from tree_sitter import Language,Parser
import tree_sitter_javascript as js
root=Path(__file__).resolve().parents[1]
admin=(root/"admin.html").read_text();waiter=(root/"waiter.html").read_text();sql=(root/"supabase/migrations/20261124012000_counter_pos_sales_channels.sql").read_text().lower()
for value in ["data-admin-page=\"counter\"","create_counter_sale","get_counter_catalog","channelCounter","channelTable","channelWaiter","channelOnline"]: assert value.lower() in admin.lower(),value
for value in ["sendOrderContinue","sendOrderClose","Enviar e continuar adicionando","Enviar e fechar comanda","if(closeAfter)$('closeTableBill').click()"]: assert value in waiter,value
for value in ["sales_channel","create_counter_sale","get_counter_catalog","app.counter_sale","counter","set_config('app.sales_channel','waiter',true)"]: assert value in sql,value
parser=Parser(Language(js.language()))
for file,text in [("admin",admin),("waiter",waiter)]:
 for script in re.findall(r"<script>(.*?)</script>",text,re.S): assert not parser.parse(script.encode()).root_node.has_error,file
print("PASS POS, four-channel totals, waiter continue/close choices and JS syntax")
