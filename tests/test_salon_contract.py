from pathlib import Path
from html.parser import HTMLParser
root = Path(__file__).resolve().parent.parent
sql=(root/'supabase/migrations/20261123164000_salon_appointments_stage1.sql').read_text().lower()
ui=(root/'salon-admin.html').read_text().lower()
admin=(root/'admin.html').read_text().lower()
assert 'create table if not exists public.store_salon_services' in sql
assert 'enable row level security' in sql
assert 'revoke all on public.store_salon_settings' in sql
assert sql.count("business_model in ('salon','catalog_appointments')") == 5
assert all(f'salon_admin_{x}' in sql for x in ('get_setup','save_settings','save_hours','save_service','set_service_active'))
assert 'p_deposit_cents > p_price_cents' in sql and 'closes_at > opens_at' in sql
assert "business_model in ('salon','catalog_appointments')" in sql
assert 'nem cria ou confirma reservas' in ui
assert 'salon_admin_save_hours' in ui and 'salon_admin_save_service' in ui
assert 'salonadminlink' in admin and 'salonmenuGroup'.lower() in admin
assert 'classlist.toggle(\'hidden\',!salon)' in admin
class P(HTMLParser): pass
P().feed(admin);P().feed(ui)
print('PASS: salon admin stage contract and HTML parse')
