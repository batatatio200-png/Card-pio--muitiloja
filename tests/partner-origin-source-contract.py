from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
admin = (ROOT / 'admin.html').read_text()
web = (ROOT / 'web.html').read_text()
track = (ROOT / 'track.html').read_text()
client = (ROOT / 'partner-proximity-client.js').read_text()
migration = (ROOT / 'supabase/drafts/077_partner_location_proximity.draft.sql').read_text()

# Store owner/admin setup remains opt-in and uses only narrow RPCs for private coordinates.
for name in ('set_store_location', 'get_store_location_for_owner', 'save_store_qr_origin', 'get_store_qr_origins_for_owner'):
    assert name in admin, f'ADM is missing {name}'
assert 'id="qrStoreLat"' in admin and 'id="qrOriginLat"' in admin and 'id="qrOriginActive"' in admin
assert "['owner','admin'].includes(membership?.role)" in admin
assert "tableUrl=function(n)" in admin and "url.searchParams.set('origem',qrTableOriginKey)" in admin
assert 'tableUrl(n)' in admin and 'mesa=' in admin
assert "function tableUrl(n){return new URL('web.html?loja='+encodeURIComponent(currentStore.slug)+'&mesa='+encodeURIComponent(n),location.origin).href}" in admin
pilot = (ROOT / 'web-pilot.html').read_text()
assert "new URLSearchParams(location.search).get('loja')" in pilot
assert "new URLSearchParams(location.search).get('mesa')" in pilot
assert "p_origin_key" in client and "get_qr_nearby_partners" in client
assert 'navigator.geolocation' not in admin[admin.find('// Store/QR origin editor'):]

# Catalog and tracking load a separate nearby list, preserve the existing carousel, and use no visitor GPS.
assert 'partner-proximity-client.js' in web and 'PartnerProximityClient.loadNearby(db,location.search)' in web
assert 'await loadQrNearbyPartners()' in web and 'PartnerProximityClient.renderNearbySection(anchor,result.partners)' in web
assert 'renderPartnerCarousel' in web and 'partnerFeatureArea' in web
assert 'PartnerProximityClient.renderNearbySection(anchor,result.partners,{tracking:true})' in track
harness = ROOT / 'tests/partner-proximity-integration-preview.html'
assert harness.exists() and 'PartnerProximityClient.renderNearbySection' in harness.read_text()
assert 'partner-proximity-client.js' in track and 'loadNearbyForStore(sb,storeSlug,originKey)' in track
assert 'loadQrNearbyPartners(order.store_slug)' in track
assert 'PartnerProximityClient.trackingPath(location.search,result.tracking_token)' in web
assert 'function trackingPath(search, token)' in client
assert "tracking link preserves the QR store, table, and explicit origin" in harness.read_text()
assert 'renderPartners()' in track
nearby_web = web[web.find('async function loadQrNearbyPartners'):web.find('async function start')]
nearby_track = track[track.find('async function loadQrNearbyPartners'):track.find('async function refresh')]
assert 'navigator.geolocation' not in nearby_web and 'navigator.geolocation' not in nearby_track
assert 'p_latitude' not in client and 'p_longitude' not in client
assert "const rawTable = String(params.get('mesa') || '').trim()" in client
assert "return { context, partners: result.partners }" in client
assert "const table = /^[0-9]{1,3}$/.test(rawTable) ? rawTable : null" in client
assert 'table:' in client and 'mesa' in client
assert "url.protocol === 'https:'" in client

# Location writes are owner/admin-only; RPC output omits exact coordinates and owner ids.
for phrase in ('public.is_store_admin(p_store_id)', 'external_partner_profiles_owner_user_id_idx', 'get_qr_nearby_partners'):
    assert phrase in migration
fn = migration[migration.find('CREATE OR REPLACE FUNCTION public.get_qr_nearby_partners'):]
returns = fn[fn.find('RETURNS TABLE ('):fn.find('LANGUAGE sql')]
assert 'owner_user_id' not in returns and 'latitude' not in returns and 'longitude' not in returns
print('partner-origin source contract checks passed')
