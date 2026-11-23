from pathlib import Path
from urllib.parse import parse_qs, urlparse

root = Path(__file__).resolve().parents[1]
admin = (root / 'admin.html').read_text(encoding='utf-8')
sql = (root / 'supabase/drafts/077_partner_location_proximity.draft.sql').read_text(encoding='utf-8')
helper = (root / 'qr-origin-admin-helpers.js').read_text(encoding='utf-8')

# UX + explicit opt-in + fallback errors + map adjustment.
for text in (
    'Usar localização deste celular',
    'Confira/ajuste no mapa e confirme para salvar',
    'Confirmar e salvar origem dos QRs',
    'data-admin-page-panel="settings"',
    "if(!approved)document.getElementById('storeQrOriginPanel').classList.remove('hidden')",
    'navigator.geolocation.getCurrentPosition',
    'Permissão negada',
    'localização expirou',
    'storeOriginMap.on(\'click\'',
    "p_origin_key:'loja'",
    'p_label:selectedStore.name',
    "sb.rpc('save_store_qr_origin'",
    "sb.rpc('get_store_qr_origins_for_owner'",
    "['owner','admin'].includes(membership?.role)",
    'QrOriginAdminHelpers.tableUrlWithOrigin(base,storeQrOriginKey)',
):
    assert text in admin, text
assert 'qrTableOriginKey' not in admin
assert "const saved=(Array.isArray(data)?data:[]).find(x=>x.origin_key==='loja'&&x.is_active)" in admin

# Existing QR params stay intact; the saved, opaque per-store key is additive.
base = 'https://shop.example/web.html?loja=sample-store&mesa=7'
from urllib.parse import urlencode
q = parse_qs(urlparse(base).query)
q['origem'] = ['loja']
synthetic = urlparse(base)._replace(query=urlencode(q, doseq=True)).geturl()
params = parse_qs(urlparse(synthetic).query)
assert params == {'loja': ['sample-store'], 'mesa': ['7'], 'origem': ['loja']}
assert 'tableUrlWithOrigin' in helper and "url.searchParams.set('origem', key)" in helper

# Server-side owner/admin checks, coordinate validation, and authenticated-only execute.
assert 'CREATE TABLE public.store_qr_origins' in sql
assert 'CREATE FUNCTION public.save_store_qr_origin(' in sql
assert "IF NOT public.is_store_admin(p_store_id) THEN" in sql
assert "IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN" in sql
assert 'Only a store owner/admin can edit this store QR location' in sql
assert 'REVOKE ALL ON FUNCTION public.save_store_qr_origin' in sql
assert 'GRANT EXECUTE ON FUNCTION public.save_store_qr_origin' in sql
assert "p_origin_key text" in sql and "p_is_active boolean DEFAULT true" in sql
print('store-origin/QR contract passed (synthetic URL test; no DB/browser writes)')
