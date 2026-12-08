from pathlib import Path

root = Path(__file__).resolve().parents[1]
admin = (root / 'admin.html').read_text()
workspace = (root / 'store-workspace.html').read_text()
owner_nav = (root / 'owner-workspace.js').read_text()
booking_admin = (root / 'booking-admin.html').read_text()
config = (root / 'config.js').read_text()
# All registration/workspace pages in PR 198 must share the isolated TEST backend.
assert '"deploy-preview-198--tio-batata-cardapio.netlify.app"' in config
assert '"https://ejsiymcevzdxeefptvmq.supabase.co"' in config
registration_sql = (root / 'supabase/drafts/097_appointments_only_business_model.draft.sql').read_text().lower()
for name in ('084_unified_booking_admin_rpcs.draft.sql','086_unified_booking_expiry_upgrade.draft.sql','087_unified_booking_module_gates.draft.sql'):
    assert "business_model in ('salon','catalog_appointments','appointments')" in (root/'supabase/drafts'/name).read_text().lower(), name

assert 'value="appointments">Agendamentos (sem cardápio)' in admin
assert "currentStore.business_model==='appointments'&&currentStore.approval_status==='approved'" in admin
assert "appointmentOnly=model==='appointments'" in admin
assert "salon||appointmentOnly||model==='hospitality'" in admin
assert "model==='appointments'" in workspace
assert 'booking-public.html?loja=' in workspace
assert "appointments:'Agendamentos sem cardápio'" in owner_nav
assert "store.business_model==='appointments'?'booking-admin.html':'salon-admin.html'" in owner_nav
assert "'appointments'" in booking_admin
# Avoid a loop: admin.html redirects approved appointments-only stores back to booking-admin.
assert "$('back').href=store.business_model==='appointments'?'store-workspace.html':'admin.html'" in booking_admin

assert "'appointments','hospitality'" in registration_sql
assert "p_business_model not in" in registration_sql
assert "business_model in ('salon','appointments','hospitality')" in registration_sql
assert "s.business_model='appointments' and s.approval_status='approved'" in registration_sql
assert "not public.booking_store_module_enabled(p_store_id,p_booking_kind)" in registration_sql
assert 'UPDATE OF business_model' not in registration_sql
assert "grant execute on function public.request_store(text,text,text,text) to authenticated" in registration_sql
assert 'service_role' not in registration_sql
print('PASS booking-only registration, central store workspace, public booking link, existing tenant auth path, appointment RPC gate, and catalog publication denial')
