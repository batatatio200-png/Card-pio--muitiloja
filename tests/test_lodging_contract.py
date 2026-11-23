from pathlib import Path
from html.parser import HTMLParser
r=Path(__file__).resolve().parent.parent
s=(r/'supabase/migrations/20261123173000_lodging_units_stage1.sql').read_text().lower();a=(r/'admin.html').read_text().lower();u=(r/'lodging-admin.html').read_text().lower()
assert 'enable row level security' in s and 'revoke all on public.store_lodging_units from public,anon,authenticated' in s
assert s.count("business_model='hospitality' and approval_status='approved'")==2
assert 'lodging_admin_list_units' in s and 'lodging_admin_save_unit' in s
assert 'lodgingadminlink' in a and "model!=='hospitality'" in a and "encodeuricomponent(currentstore.slug)" in a
assert 'disponibilidade por data, reservas e cobrança ainda não estão disponíveis' in u
HTMLParser().feed(u);HTMLParser().feed(a)
print('PASS lodging internal-unit contract; no public booking')
