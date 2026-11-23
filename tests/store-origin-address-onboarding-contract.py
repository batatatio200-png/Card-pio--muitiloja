from pathlib import Path
root=Path(__file__).resolve().parents[1]
admin=(root/'admin.html').read_text()
sql=(root/'supabase/drafts/082_store_qr_origin_address.draft.sql').read_text()
# Setup/onboarding displays the address capture UI; GPS remains a deliberate tap.
assert "document.getElementById('onboardingPanel').append(loc)" in admin
assert 'Usar localização deste celular' in admin and 'navigator.geolocation.getCurrentPosition' in admin
assert 'fetch(url,{headers:{Accept:\'application/json\'},signal:controller.signal' in admin
assert "setTimeout(()=>controller.abort(),8000)" in admin and "AbortController" in admin
for field in ['storeOriginStreet','storeOriginNumber','storeOriginNeighborhood','storeOriginCity','storeOriginState','storeOriginPostcode','storeOriginCountry']:
    assert field in admin
assert 'saveStoreOriginDraft()' in admin and 'sessionStorage.setItem' in admin
assert 'discardStoreQrOriginDraft' in admin and 'clearStoreOriginDraft()' in admin
assert 'Confirmar e salvar origem dos QRs' in admin
assert "if(!window.confirm(" in admin
# RPC comes only from confirm handler, includes address fields and no silent geolocation invocation.
assert "p_address:{street:" in admin
assert "reverseGeocodeStoreOrigin(pos.coords.latitude,pos.coords.longitude)" in admin
assert "err.code===1?'Permissão negada." in admin
for column in ['street','number','state','postcode','country']:
    assert f"'{column}'" in sql and f"'{column}'" in admin
assert 'ADD COLUMN IF NOT EXISTS address jsonb;' in sql
assert 'address jsonb NOT NULL' not in sql and 'address jsonb DEFAULT' not in sql
assert 'CHECK (address IS NULL OR jsonb_typeof(address) = 'object')' in sql
assert 'ON CONFLICT (store_id,origin_key) DO UPDATE' in sql
assert 'UPDATE public.' not in sql and 'DELETE FROM public.' not in sql
# Reverse-geocode parser covers all available address parts, including locality aliases.
for token in ["'road'","'house_number'","'neighbourhood'","'suburb'","'city'","'town'","'state'","'postcode'","'country'"]:
    assert token in admin
assert "this.map did not" not in admin
# Permission denial/timeout and geocoder failures preserve a manual route and never auto-persist.
assert "err.code===1?'Permissão negada." in admin
assert "err.code===3?'A localização expirou" in admin
assert "Não foi possível buscar o endereço agora. Coordenadas mantidas" in admin
assert "O mapa não retornou endereço; você pode preencher os campos manualmente" in admin
confirm=admin.index("if(!window.confirm('Confirmar e salvar esta origem fixa")
rpc=admin.index("sb.rpc('save_store_qr_origin'")
assert confirm < rpc
assert "if(!window.confirm(" in admin and "return;const selectedStore=currentStore" in admin[confirm:rpc]
assert "restoreStoreOriginDraft()" in admin and "clearStoreOriginDraft()" in admin

print('store-origin onboarding/address contract passed')
