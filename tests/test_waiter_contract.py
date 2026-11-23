from pathlib import Path
from html.parser import HTMLParser
r=Path(__file__).resolve().parent.parent
sql=(r/'supabase/migrations/20261123193000_waiter_table_service_stage1.sql').read_text().lower()
a=(r/'admin.html').read_text().lower();w=(r/'waiter.html').read_text().lower();m=(r/'waiter-admin.html').read_text().lower()
for fn in ('create_waiter_invite','claim_waiter_invite','waiter_claimed_context','waiter_open_table','waiter_create_table_order','waiter_table_orders','waiter_mark_item_delivered','waiter_admin_list','waiter_admin_deactivate'): assert f'function public.{fn}' in sql
assert "role='waiter'" in sql and 'token_hash' in sql and 'claimed_at' in sql
assert 'created_by_user_id' in sql and 'delivered_by' in sql and 'delivered_at' in sql
assert 'pg_advisory_xact_lock' in sql and 'ainda há pedido sem pagamento confirmado' in sql
assert 'log_store_table_audit' in sql and 'last_released_by' in sql
assert "orders.fulfillment='table'" in sql and 'is_store_waiter' in sql
assert 'waiter_mark_item_delivered' in w and 'close_store_table' in w and 'confirmar entrega' in w
assert 'waiteradminlink' in a and "membership_role==='waiter'" in a
assert 'garçons ativos' in m and 'create_waiter_invite' in m
for x in (a,w,m): HTMLParser().feed(x)
print('PASS waiter contract and HTML parse')
