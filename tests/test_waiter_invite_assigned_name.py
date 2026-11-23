from pathlib import Path
import re
from html.parser import HTMLParser
from tree_sitter import Language,Parser
import tree_sitter_javascript as js
r=Path(__file__).resolve().parent.parent
a=(r/'waiter-admin.html').read_text();w=(r/'waiter.html').read_text();sql=(r/'supabase/migrations/20261123204500_waiter_invite_assigned_name.sql').read_text().lower()
assert 'id="waiterInviteName"' in a and "p_display_name:invitedName" in a
assert "convite para '+invitedname" in a.lower() and 'nome já vinculado ao convite' in a.lower()
assert 'id="displayName"' not in w and "p_phone:$('phone').value.trim()" in w
assert "rpc('claim_waiter_invite'" in w and "data.display_name" in w
assert 'invited_display_name' in sql and "length(v_name) not between 2 and 80" in sql
assert "coalesce(nullif(trim(v_invite.invited_display_name),''),nullif(trim(coalesce(p_display_name,'')),''))" in sql
assert "create_waiter_invite(p_store_id uuid)" in sql and 'informe o nome do garçom' in sql
assert 'claim_waiter_invite(p_store_slug text,p_token text,p_phone text)' in sql
parser=Parser(Language(js.language()))
for f in (a,w):
 for script in re.findall(r'<script>(.*?)</script>',f,re.S):
  assert not parser.parse(script.encode()).root_node.has_error
print('PASS assigned invitation name, UI and server claim ignore user override, JS syntax')
