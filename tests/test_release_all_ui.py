from pathlib import Path
import re
from tree_sitter import Language, Parser
import tree_sitter_javascript as js
root=Path(__file__).resolve().parents[1]
html=(root/'admin.html').read_text()
sql=(root/'supabase/migrations/20261124040000_admin_release_all_tables.sql').read_text().lower()
for marker in ['id="releaseAllTables"','release_all_store_tables','Liberar todas as mesas sem pendências','window.confirm']:
    assert marker.lower() in html.lower(), marker
for marker in ["public.is_store_admin(p_store_id)","table_bill_payments b","b.status='pending'","o.payment_status<>'paid'","status='available'",'advisory_xact_lock']:
    assert marker in sql,marker
parser=Parser(Language(js.language()))
for script in re.findall(r'<script>(.*?)</script>',html,re.S):
    assert not parser.parse(script.encode()).root_node.has_error
print('PASS: release-all UI syntax and backend admin/lock/pending-payment guards')
