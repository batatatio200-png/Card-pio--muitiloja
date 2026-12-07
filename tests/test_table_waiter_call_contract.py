from pathlib import Path
import re
from tree_sitter import Language, Parser
import tree_sitter_javascript as js

root = Path(__file__).resolve().parent.parent
migration = (root / 'supabase/drafts/table_waiter_calls.draft.sql').read_text().lower()
web = (root / 'web.html').read_text()
admin = (root / 'admin.html').read_text()
waiter = (root / 'waiter.html').read_text()

assert 'create table if not exists public.store_table_waiter_calls' in migration
assert 'enable row level security' in migration
assert 'revoke all on public.store_table_waiter_calls from public, anon, authenticated' in migration
assert 'where resolved_at is null' in migration and 'one_pending_per_table' in migration
assert "interval '30 seconds'" in migration
assert 'request_table_waiter_call(text,integer) to anon,authenticated' in migration
assert 'get_public_table_waiter_call_status(text,integer) to anon,authenticated' in migration
assert 'list_store_table_waiter_calls(uuid) to authenticated' in migration
assert 'waiter_guest_list_table_waiter_calls(text,text) to anon,authenticated' in migration
assert 'waiter_guest_resolve_table_waiter_call(text,text,uuid) to anon,authenticated' in migration
assert 'resolved_by_display_name' in migration
assert 'vault.decrypted_secrets' in migration and 'push-order' in migration

assert 'id="tableWaiterCallButton"' in web
assert "new url('web.html?loja='+encodeuricomponent(currentstore.slug)+'&mesa='+encodeuricomponent(n),location.origin)" in admin.lower()
assert 'request_table_waiter_call' in web and 'get_public_table_waiter_call_status' in web
assert 'hasrequestedtable' in web.lower() and 'tableWaiterCallArea' in web
assert 'waiter_guest_list_table_waiter_calls' in waiter and 'waiter_guest_resolve_table_waiter_call' in waiter
assert 'list_store_table_waiter_calls' in waiter and 'resolve_store_table_waiter_call' in waiter
assert 'setinterval(()=>{if(!document.hidden)loadtablewaitercalls()},5000)' in waiter.lower()
assert 'tableWaiterCallsAlert' in admin and 'refreshAdminTableWaiterCalls' in admin
assert 'setinterval(()=>{if(!document.hidden)refreshadmintablewaitercalls()},5000)' in admin.lower()

parser = Parser(Language(js.language()))
for name, html in [('web.html', web), ('admin.html', admin), ('waiter.html', waiter)]:
    scripts = re.findall(r'<script>(.*?)</script>', html, re.S)
    assert scripts, f'{name}: no inline scripts found'
    for i, script in enumerate(scripts):
        assert not parser.parse(script.encode()).root_node.has_error, f'{name}: JavaScript syntax error in inline script {i}'
print('PASS: table waiter call security/API/UI contract and inline JavaScript syntax')
