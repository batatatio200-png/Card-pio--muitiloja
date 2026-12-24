from pathlib import Path
root=Path(__file__).resolve().parents[1]
sql=(root/'supabase/migrations/20261224100000_service_session_waiter_calls.sql').read_text().lower()
web=(root/'web.html').read_text()
waiter=(root/'waiter.html').read_text()
assert 'store_service_session_waiter_calls' in sql
assert 'ss.public_token=p_session_token' in sql and 'ss.status=\'open\'' in sql
assert 'pg_advisory_xact_lock' in sql and "interval '30 seconds'" in sql
assert 'service_session_waiter_calls_one_pending_idx' in sql
assert 'revoke all on public.store_service_session_waiter_calls from public,anon,authenticated' in sql
assert 'request_service_session_waiter_call' in web and 'get_public_service_session_waiter_call_status' in web
assert 'serviceSessionWaiterCallArea' in web and 'publicServiceSession.active' in web
assert 'list_store_service_session_waiter_calls' in waiter and 'waiter_guest_list_service_session_waiter_calls' in waiter
assert 'resolve_store_service_session_waiter_call' in waiter and 'waiter_guest_resolve_service_session_waiter_call' in waiter
assert "$('waiterQrDetails').open=true" in waiter and 'Mostrar QR ao cliente' in waiter
print('PASS service-session waiter call contract')
