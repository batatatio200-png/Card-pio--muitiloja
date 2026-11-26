from pathlib import Path
import re

root = Path(__file__).resolve().parent
sql = (root / "20261126222000_catalog_display_playlists.sql").read_text()
web = (root / "web.html").read_text()
master = (root / "platform-admin.html").read_text()

# A catalog QR location receives a reusable playlist; it is not a licensed TV terminal.
for marker in (
    "CREATE TABLE IF NOT EXISTS public.catalog_display_playlist_assignments",
    "REFERENCES public.store_qr_origins(id) ON DELETE CASCADE",
    "REFERENCES public.store_tv_playlists(store_id, id) ON DELETE CASCADE",
    "public.master_list_catalog_display_locations()",
    "public.master_set_catalog_display_playlist(p_origin_id uuid,p_playlist_id uuid)",
    "public.get_catalog_display_playlist(p_store_slug text,p_origin_key text)",
    "public.is_platform_admin()",
    "q.address",
    "m.media_url",
    "m.description",
    "pm.display_seconds",
    "p_origin_key",
):
    assert marker in sql, marker
assert "store_tv_terminals" not in sql
assert "store_tv_licenses" not in sql
assert "license_id" not in sql

# The public card reads the QR origin and auto-plays exactly its assigned playlist when present.
for marker in (
    "let storefrontCards=[],catalogDisplayPlaylist=null",
    "get_catalog_display_playlist",
    "p_origin_key:raw",
    "const raw=pageParams.get('origem')||'loja'",
    "if(catalogDisplayPlaylist)return catalogDisplayPlaylist",
):
    assert marker in web, marker
assert "item.media_type" in web and "item.media_url" in web
assert "renderPromoCarousel();renderPartnerCards();renderPartnerCarousel()}catch(error){console.warn('Anúncios aprovados indisponíveis:" in web
assert "await loadCatalogDisplayPlaylist()" in web
assert "catalogDisplayPlaylist.length>1" in web

# Master chooses a playlist per existing QR/catalog location. No terminal or license UI is added.
for marker in (
    'data-master-section="catalogdisplays"',
    'id="masterCatalogDisplays"',
    'master_list_catalog_display_locations',
    'master_set_catalog_display_playlist',
    "origin.address",
    "p_origin_id:origin.id",
    "Este player roda dentro do catálogo: não cria terminal",
):
    assert marker in master, marker
assert "store_tv_terminals" not in master[master.find('id="masterCatalogDisplays"'):master.find('id="masterPartners"')]

# New IDs are unique and all expected elements exist.
ids = re.findall(r'\bid="([^"]+)"', master)
assert len(ids) == len(set(ids)), "duplicate id in Master panel"
print("Catalog display playlist contract: PASS")
