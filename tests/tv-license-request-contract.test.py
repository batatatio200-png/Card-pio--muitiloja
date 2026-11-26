from pathlib import Path
r=Path(__file__).resolve().parents[1]
sql=(r/"supabase/migrations/20261126203000_tv_license_requests.sql").read_text()
master=(r/"platform-admin.html").read_text();store=(r/"store-upgrades.html").read_text();admin=(r/"admin.html").read_text()
assert "CREATE TABLE IF NOT EXISTS public.store_tv_license_requests" in sql
assert "ON public.store_tv_license_requests(store_id) WHERE status='pending'" in sql
assert "m.role IN ('owner','admin')" in sql
assert "public.is_platform_admin()" in sql
assert "public.grant_store_tv_addon_license" in sql and "VALUES(p_store_id,'addon','active')" in sql
assert "public.review_store_tv_license_request" in sql and "VALUES(v_request.store_id,'addon','active')" in sql
assert 'data-master-section="tvlicenses"' in master and 'masterTvLicenses' in master
assert 'grant_store_tv_addon_license' in master and 'review_store_tv_license_request' in master
assert 'request_store_tv_license' in store and 'Solicitar mais uma licença' in store
assert 'store_tv_license_requests' in store and 'Licenças para TV / Totem' in store
assert 'Solicitar outra licença para uma TV nova' in admin
print('TV additional license request/grant workflow contract: PASS')
