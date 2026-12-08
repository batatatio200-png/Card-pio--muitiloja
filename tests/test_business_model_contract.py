from pathlib import Path
from html.parser import HTMLParser
root = Path(__file__).resolve().parent.parent
sql = (root / 'supabase/migrations/065_business_model_selection.sql').read_text().lower()
gates = (root / 'supabase/migrations/066_business_model_server_gates.sql').read_text().lower()
booking_draft = (root / 'supabase/drafts/097_appointments_only_business_model.draft.sql').read_text().lower()
html = (root / 'admin.html').read_text().lower()
assert "add column if not exists business_model text not null default 'catalog'" in sql
assert "('catalog','catalog_appointments','salon','hospitality')" in sql
assert 'drop function if exists public.request_store(text,text,text)' not in sql
assert 'p_business_model text' in sql and 'business_model)' in sql
assert 'stores_guard_business_model' in sql
assert 'id="storebusinessmodelnew"' in html
assert 'value="catalog_appointments"' in html and 'value="salon"' in html and 'value="appointments"' in html and 'value="hospitality"' in html
assert 'p_business_model:document.getelementbyid' in html
assert 'window.allowedadminpages' in html and 'showadminpage(page)' in html
assert "!iscatalog" in html
assert 'hospedagem ainda em implantação' in html
assert "new.business_model in ('salon','hospitality')" in gates
assert "business_model in ('catalog','catalog_appointments','salon','appointments','hospitality')" in booking_draft
assert "p_business_model not in" in booking_draft and "'appointments'" in booking_draft
assert "new.business_model in ('salon','appointments','hospitality')" in booking_draft
assert "s.business_model='appointments' and s.approval_status='approved'" in booking_draft
assert "not public.booking_store_module_enabled(p_store_id,p_booking_kind)" in booking_draft
assert 'value="appointments">agendamentos (sem cardápio)' in html
assert "business_model==='appointments'" in html
assert 'create policy categories_admin_manage' in gates and 'create policy products_admin_manage' in gates
assert "s.business_model in ('catalog','catalog_appointments')" in gates
class Parser(HTMLParser): pass
Parser().feed(html)
print('PASS: business-model registration, panel gating, server policies, and HTML parse')
