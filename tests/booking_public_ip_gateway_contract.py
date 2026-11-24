from pathlib import Path

root = Path('.')
appointment_sql = (root / 'supabase/drafts/085_unified_booking_public_appointments.draft.sql').read_text().lower()
stay_sql = (root / 'supabase/drafts/088_unified_booking_public_stays.draft.sql').read_text().lower()
security_sql = (root / 'supabase/drafts/091_unified_booking_public_ip_rate_limit.draft.sql').read_text().lower()
gateway = (root / 'netlify/booking-gateway.mjs').read_text()
appointment_ui = (root / 'booking-public.html').read_text()
stay_ui = (root / 'booking-stay-public.html').read_text()

checks = {
    'appointment write RPC is closed to browser roles': 'to service_role;' in appointment_sql.split('grant execute on function public.booking_public_request_appointment', 1)[1] and 'to anon,authenticated;' not in appointment_sql.split('grant execute on function public.booking_public_request_appointment', 1)[1],
    'stay write RPC is closed to browser roles': 'to service_role;' in stay_sql.split('grant execute on function public.booking_public_request_stay', 1)[1] and 'to anon,authenticated;' not in stay_sql.split('grant execute on function public.booking_public_request_stay', 1)[1],
    'server rate limiter and booking writes are service-role-only': 'grant execute on function public.booking_public_ip_rate_limit(text) to service_role' in security_sql and security_sql.count('to service_role;') >= 3,
    'limiter is atomic, monotonic, and caps the shared 10-minute bucket': 'on conflict (ip_fingerprint) do update' in security_sql and 'greatest(current_bucket.window_started_at, v_window)' in security_sql and 'v_limit constant integer := 12' in security_sql and 'v_window_seconds constant integer := 600' in security_sql,
    'limiter retains HMAC fingerprint and reclaims stale prefixes': "ip_fingerprint text primary key check (ip_fingerprint ~ '^[0-9a-f]{64}$')" in security_sql and "updated_at < v_now - interval '1 day'" in security_sql,
    'gateway uses Netlify context IP and HMAC': 'context?.ip' in gateway and "createhmac('sha256'" in gateway.lower() and 'normalizedipprefix' in gateway.lower(),
    'gateway never reads client forwarded-IP headers': "headers.get('x-forwarded-for')" not in gateway.lower() and "headers.get('x-real-ip')" not in gateway.lower(),
    'gateway fails closed without gateway env or trusted IP': 'return jsonresponse(503' in gateway.lower() and 'SUPABASE_SERVICE_ROLE_KEY' in gateway and 'BOOKING_IP_HMAC_SECRET' in gateway,
    'both browser forms route writes only through Netlify': '/.netlify/functions/booking-appointment-request' in appointment_ui and "db.rpc('booking_public_request_appointment'" not in appointment_ui and '/.netlify/functions/booking-stay-request' in stay_ui and "db.rpc('booking_public_request_stay'" not in stay_ui,
    'service-role and HMAC secrets are not embedded in client HTML': 'SUPABASE_SERVICE_ROLE_KEY' not in appointment_ui + stay_ui and 'BOOKING_IP_HMAC_SECRET' not in appointment_ui + stay_ui,
}
for name, ok in checks.items():
    print(('PASS' if ok else 'FAIL'), name)
if not all(checks.values()):
    raise SystemExit(1)
print('PASS public booking IP-gateway static security contract')
