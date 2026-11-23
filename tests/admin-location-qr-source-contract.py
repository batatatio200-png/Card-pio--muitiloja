from pathlib import Path

root = Path(__file__).resolve().parents[1]
admin = (root / 'admin.html').read_text(encoding='utf-8')
client = (root / 'partner-proximity-client.js').read_text(encoding='utf-8')
web = (root / 'web.html').read_text(encoding='utf-8')
tracking = (root / 'track.html').read_text(encoding='utf-8')

assert 'qr-origin-admin-helpers.js' in admin
assert 'QrOriginAdminHelpers.parseCoordinates(' in admin
assert "const coordinates=QrOriginAdminHelpers.parseCoordinates(document.getElementById('storeOriginLat').value,document.getElementById('storeOriginLng').value)" in admin
assert 'if(!coordinates.ok||coordinates.latitude===null)' in admin
assert 'QrOriginAdminHelpers.tableUrlWithOrigin(' in admin
assert "['owner','admin'].includes(membership?.role)" in admin
assert "url.searchParams.set('origem'" not in admin, 'origin URL assembly should use the tested shared helper'
assert "if (!hasOrigin || !key) return" in client, 'nearby calls must fail closed without an explicit QR pin'
assert "const params=new URLSearchParams(location.search),raw=params.get('origem')" in web
assert "/^[a-z0-9][a-z0-9-]{0,49}$/i.test(raw)?raw:null" in web, 'web must accept only an explicit, bounded QR-origin key'
assert "db.rpc('get_qr_nearby_partners',{p_store_slug:'tio-batata',p_origin_key:origin" in web
assert 'PartnerProximityClient.loadNearbyForStore(sb,storeSlug,originKey)' in tracking
print('admin location/QR source contract checks passed')
