from pathlib import Path
import re, subprocess

root = Path(__file__).resolve().parents[1]
sql = (root / 'supabase/drafts/093_roadside_tow_pricing.draft.sql').read_text().lower()
admin = (root / 'booking-admin.html').read_text()
public = (root / 'mecanica-do-crioulo.html').read_text().lower()
checks = {
    'settings are scoped to one store, inaccessible to public roles': 'store_id uuid primary key' in sql and 'revoke all on public.roadside_service_settings from public,anon,authenticated' in sql,
    'configuration RPC is shop-specific, owner/admin gated, and cannot activate service': "s.slug='mecanica-do-crioulo'" in sql and 'public.is_store_admin(p_store_id)' in sql and 'if coalesce(p_is_enabled,false) then raise exception' in sql,
    'total uses configured base and both individual route legs': 'p_outbound_distance_km+p_return_distance_km' in sql and 'v_cfg.base_price_cents' in sql and 'v_cfg.price_per_km_cents' in sql,
    'route provenance and explicit leg snapshots are stored': "'real_route','estimated_manual'" in sql and 'outbound_distance_km numeric' in sql and 'return_distance_km numeric' in sql,
    'snapshot, scoped idempotency and atomic serialization are present': 'total_price_cents_snapshot' in sql and 'unique(store_id,idempotency_key)' in sql and 'pg_advisory_xact_lock' in sql,
    'write RPC is service-role-only and public access is revoked': 'revoke all on function public.roadside_server_create_request' in sql and 'to service_role' in sql,
    'admin controls visible only within existing authenticated booking panel': "roadside_admin_get_settings" in admin and "roadside_admin_save_settings" in admin and 'roadsideSetup' in admin,
    'normal public landing has no tow rates or form': 'guincho' not in public and 'roadside' not in public and 'booking-public.html?loja=mecanica-do-crioulo' in public,
    'legacy public booking page remains disabled (no public write endpoint introduced)': 'booking_public_request_appointment' not in sql and 'booking-appointment-request' not in admin,
}
for name, ok in checks.items(): print(('PASS' if ok else 'FAIL'), name)
if not all(checks.values()): raise SystemExit(1)
# Parse the booking-admin inline JS without running any browser/session code.
js = re.findall(r'<script>(.*?)</script>', admin, re.S)[-1]
path = Path('/tmp/roadside-admin-inline.js'); path.write_text(js)
subprocess.run(['node', '--check', str(path)], check=True)
print('PASS inline admin JavaScript syntax')
