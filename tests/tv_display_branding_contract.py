from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
admin = (ROOT / "admin.html").read_text(encoding="utf-8")
player = (ROOT / "tv-screen.html").read_text(encoding="utf-8")
migration = (ROOT / "supabase/migrations/20261125100000_tv_display_branding.sql").read_text(encoding="utf-8")

assert 'id="tvDisplayName"' in admin
assert 'id="tvDisplayLogoFile"' in admin
assert 'display_name:document.getElementById(\'tvDisplayName\').value.trim()||null' in admin
assert 'display_logo_url:displayLogoUrl' in admin
assert "uploadBrandImage(document.getElementById('tvDisplayLogoFile').files[0],'tv-logo')" in admin
assert 'ADD COLUMN IF NOT EXISTS display_name text' in migration
assert 'ADD COLUMN IF NOT EXISTS display_logo_url text' in migration
assert "settings?.display_name||screenName||store?.name" in player
assert "settings?.display_logo_url||store?.logo_path" in player
# Branding touches only the top header; the existing playlist/render/timer and database loading remain present.
for marker in ['function render(showPlaylist=false)', 'setTimeout(()=>{', 'loadLicensedDevice(store.id)', "from('store_tv_playlist_items')", "from('storefront_cards')"]:
    assert marker in player, marker
assert "el('stage').replaceChildren(slide)" in player
print('TV branding contract checks passed; existing TV playback and playlist loader remain in place.')
