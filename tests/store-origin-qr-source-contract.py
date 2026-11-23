from pathlib import Path
from urllib.parse import parse_qs, urlencode, urlparse

root = Path(__file__).resolve().parents[1]
admin = (root / 'admin.html').read_text(encoding='utf-8')
draft = (root / 'supabase/drafts/077_partner_location_proximity.draft.sql').read_text(encoding='utf-8')
forward = (root / 'supabase/drafts/081_store_qr_owner_scoped_access.draft.sql').read_text(encoding='utf-8')
helper = (root / 'qr-origin-admin-helpers.js').read_text(encoding='utf-8')

# The UI is explicit opt-in, allows review/adjustment, and uses only store admin RPCs.
for text in (
    'Usar localização deste celular',
    'Confira/ajuste no mapa e confirme para salvar',
    'Confirmar e salvar origem dos QRs',
    'data-admin-page-panel="settings"',
    "if(!approved)document.getElementById('storeQrOriginPanel').classList.remove('hidden')",
    'navigator.geolocation.getCurrentPosition',
    'Permissão negada',
    'localização expirou',
    "storeOriginMap.on('click'",
    "p_origin_key:'loja'",
    'p_label:selectedStore.name',
    "sb.rpc('save_store_qr_origin'",
    "sb.rpc('get_store_qr_origins_for_owner'",
    "['owner','admin'].includes(membership?.role)",
    'QrOriginAdminHelpers.tableUrlWithOrigin(base,storeQrOriginKey)',
):
    assert text in admin, text
assert "const saved=(Array.isArray(data)?data:[]).find(x=>x.origin_key==='loja'&&x.is_active)" in admin
assert 'qrTableOriginKey' not in admin

# Adding the origin leaves the existing slug and table-number query parameters intact.
base = 'https://shop.example/web.html?loja=sample-store&mesa=7'
q = parse_qs(urlparse(base).query)
q['origem'] = ['loja']
synthetic = urlparse(base)._replace(query=urlencode(q, doseq=True)).geturl()
assert parse_qs(urlparse(synthetic).query) == {
    'loja': ['sample-store'], 'mesa': ['7'], 'origem': ['loja']
}
assert "url.searchParams.set('origem', key)" in helper
assert 'tableUrlWithOrigin' in helper

# The original draft dependency exists, but production needs this narrow forward update.
assert 'CREATE TABLE public.store_qr_origins' in draft
assert 'CREATE FUNCTION public.save_store_qr_origin(' in draft
for text in (
    'CREATE OR REPLACE FUNCTION public.save_store_qr_origin(',
    'CREATE OR REPLACE FUNCTION public.get_store_qr_origins_for_owner(',
    'public.is_store_admin(p_store_id)',
    'Authentication required',
    'Invalid coordinate pair',
    'Only a store owner/admin can edit this store QR location',
    'Only a store owner/admin can read this store QR location',
    'REVOKE ALL ON FUNCTION public.save_store_qr_origin',
    'GRANT EXECUTE ON FUNCTION public.save_store_qr_origin',
    'REVOKE ALL ON FUNCTION public.get_store_qr_origins_for_owner',
    'GRANT EXECUTE ON FUNCTION public.get_store_qr_origins_for_owner',
):
    assert text in forward, text
assert 'public.is_platform_admin()' not in forward
assert 'CREATE TABLE ' not in forward
assert 'ALTER TABLE ' not in forward
assert 'UPDATE public.' not in forward
assert 'DELETE FROM public.' not in forward
print('store-origin/QR source contract passed (synthetic URL and source/auth checks)')
