from pathlib import Path
from html.parser import HTMLParser
r=Path(__file__).resolve().parent.parent
sql=(r/'supabase/migrations/20261123173000_lodging_units_stage1.sql').read_text().lower(); dates=(r/'supabase/migrations/20261123180000_lodging_date_availability.sql').read_text().lower(); admin=(r/'admin.html').read_text().lower();ui=(r/'lodging-admin.html').read_text().lower();public=(r/'lodging-public.html').read_text().lower()
assert 'enable row level security' in sql and "business_model='hospitality'" in sql
assert 'lodging_admin_save_unit' in sql and 'lodging_admin_list_units' in sql
assert 'store_lodging_reservations' in dates and 'daterange(check_in,check_out' in dates
assert 'pg_advisory_xact_lock' in dates and 'lodging_public_search' in dates
assert 'lodging_admin_record_paid_reservation' in dates and 'lodging_admin_cancel_reservation' in dates
assert 'lodgingadminlink' in admin and 'lodging_public_search' in public
assert 'confirmei o recebimento do sinal' in ui and 'salvar exibição pública' in ui
assert 'consulta inicial, não uma reserva confirmada' in public
for x in (admin,ui,public): HTMLParser().feed(x)
print('PASS: lodging internal/public availability, paid reservation controls, HTML contract')
