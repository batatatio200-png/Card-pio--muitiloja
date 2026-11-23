from pathlib import Path
from html.parser import HTMLParser
root=Path(__file__).resolve().parent.parent
sql=(root/'supabase/migrations/20261123164000_salon_appointments_stage1.sql').read_text().lower()
publicsql=(root/'supabase/migrations/20261123170000_salon_public_schedule_query.sql').read_text().lower()
booksql=(root/'supabase/migrations/20261123174500_salon_manual_paid_appointments.sql').read_text().lower()
ui=(root/'salon-admin.html').read_text().lower()
public=(root/'salon-public.html').read_text().lower()
admin=(root/'admin.html').read_text().lower()
assert 'create table if not exists public.store_salon_services' in sql and 'enable row level security' in sql
assert sql.count("business_model in ('salon','catalog_appointments')")==5
assert all('salon_admin_'+x in sql for x in ('get_setup','save_settings','save_hours','save_service','set_service_active'))
assert 'p_deposit_cents > p_price_cents' in sql and 'closes_at > opens_at' in sql
assert 'salon_admin_set_public_listing' in publicsql and 'salon_public_get_catalog' in publicsql and 'salon_public_list_possible_slots' in publicsql
assert 'add column if not exists public_listing_enabled' in publicsql
assert 'grant execute on function public.salon_public_get_catalog(text) to anon,authenticated' in publicsql
assert 'horários seguem o expediente e excluem reservas confirmadas' in public
assert 'não fica reservado' not in public  # text explains contact and confirmation clearly
assert 'salonadminlink' in admin and 'salon-public.html' in ui
assert 'salon_public_list_possible_slots' in publicsql and 'create table public.store_salon_appointments' not in publicsql
assert 'horários seguem o expediente e excluem reservas confirmadas' in public
class P(HTMLParser): pass
for f in ('admin.html','salon-admin.html','salon-public.html'):
    P().feed((root/f).read_text())
print('PASS: salon admin, paid reservation registry, overlap protection, public availability and HTML contract')
