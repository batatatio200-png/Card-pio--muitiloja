from pathlib import Path
from html.parser import HTMLParser
r=Path(__file__).resolve().parent.parent
sql=(r/'supabase/migrations/20261123200000_admin_waiter_item_delivery.sql').read_text().lower();admin=(r/'admin.html').read_text().lower();waiter=(r/'waiter.html').read_text().lower()
assert 'function public.mark_table_order_item_delivered' in sql
assert "m.role in ('owner','admin','kitchen','waiter')" in sql
assert 'order_item_delivery_audit' in sql and 'delivered_by_display_name' in sql
assert 'mark_table_order_item_delivered' in admin and 'confirmar entrega deste item' in admin
assert 'entregue por ' in admin and 'new date(x.delivered_at)' in admin
assert 'mark_table_order_item_delivered' in waiter and 'delivered_by_display_name' in waiter
for s in (admin,waiter): HTMLParser().feed(s)
print('PASS ADM and waiter can confirm each table item; actor and time shown')
