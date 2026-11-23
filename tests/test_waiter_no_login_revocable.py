from pathlib import Path
import re
from tree_sitter import Language,Parser
import tree_sitter_javascript as js
r=Path(__file__).resolve().parent.parent
m=(r/'waiter-admin.html').read_text().lower();w=(r/'waiter.html').read_text().lower();a=(r/'admin.html').read_text().lower();sql=(r/'supabase/migrations/20261123210000_waiter_direct_revocable_links.sql').read_text().lower()
assert 'create_waiter_guest_access' in m and 'waiter_guest_admin_list' in m
assert 'revoke_waiter_guest_access' in m and 'remover acesso' in m and 'history' not in m
assert "get('acesso')" in w and "if(accesstoken){guestmode=true" in w
for rpc in ['waiter_guest_context','waiter_guest_open_table','waiter_guest_create_table_order','waiter_guest_table_orders','waiter_guest_mark_item_delivered','waiter_guest_close_table']: assert rpc in w
assert "db.auth.getsession()" in w # only legacy no-token fallback
assert "where id=p_waiter_id and store_id=p_store_id and revoked_at is null" in sql
assert "set revoked_at=now(),revoked_by=auth.uid()" in sql
assert 'on delete' not in sql.lower().split('create or replace function public.revoke_waiter_guest_access',1)[1].split('create or replace function public.waiter_guest_admin_list',1)[0]
assert 'store_table_audit' in sql and 'actor_name' in sql and 'actor_user_id,guest_waiter_id,actor_display_name' in sql
assert 'created_by_display_name=v_guest.display_name' in sql and 'delivered_by_display_name=v_guest.display_name' in sql
assert "created_by_display_name?'lançado por '+o.created_by_display_name:o.customer_phone" in a
assert "const customerdetails=sector?" in a and "garçom: '+escapereceipt(o.created_by_display_name)" in a
assert 'meta name="referrer" content="no-referrer"' in w
assert 'table-qr-card' in w and 'showtableqr(t)' in w and 'tablemenuqr' in w
assert 'table_origin' in (r/'supabase/migrations/20261123211500_waiter_qr_context_origin.sql').read_text().lower()
p=Parser(Language(js.language()))
for file in (m,w,a):
 for script in re.findall(r'<script>(.*?)</script>',file,re.S): assert not p.parse(script.encode()).root_node.has_error
print('PASS no-login link flows, revoke keeps rows/history, guest actor audit, hides placeholder phone, JS parses')
