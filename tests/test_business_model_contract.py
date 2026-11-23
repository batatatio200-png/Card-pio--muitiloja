from pathlib import Path
from html.parser import HTMLParser

root = Path(__file__).resolve().parent.parent
sql = (root / 'supabase/migrations/065_business_model_selection.sql').read_text().lower()
html = (root / 'admin.html').read_text().lower()
assert "add column if not exists business_model text not null default 'catalog'" in sql
assert "('catalog','catalog_appointments','salon','hospitality')" in sql
assert 'drop function if exists public.request_store(text,text,text)' not in sql
assert 'p_business_model text' in sql and 'business_model)' in sql
assert 'stores_guard_business_model' in sql
assert 'id="storebusinessmodelnew"' in html
assert 'value="catalog_appointments"' in html and 'value="salon"' in html and 'value="hospitality"' in html
assert 'p_business_model:document.getelementbyid' in html
assert 'business_model' in html
class Parser(HTMLParser):
    pass
Parser().feed(html)
print('PASS: business-model registration contract and HTML parse')
