"""Contract checks for the TV media library branch; no production service access."""
from pathlib import Path

root = Path(__file__).resolve().parents[1]
sql = (root / "061_tv_media_playlists.sql").read_text()
admin = (root / "admin.html").read_text()
ui = (root / "tv-media-library.js").read_text()
player = (root / "tv-screen.html").read_text()

# Separate persistent media, playlist and ordered membership records.
for marker in (
    "CREATE TABLE IF NOT EXISTS public.store_tv_media",
    "CREATE TABLE IF NOT EXISTS public.store_tv_playlists",
    "CREATE TABLE IF NOT EXISTS public.store_tv_playlist_media",
    "ADD COLUMN IF NOT EXISTS playlist_id uuid",
):
    assert marker in sql, marker

# Server-side authorization, per-store media ownership, and transactional save RPCs.
for marker in (
    "public.is_store_admin(p_store_id)",
    "public.save_store_tv_playlist",
    "public.assign_store_tv_terminal_playlists",
    "m.store_id=p_store_id",
    "store_tv_media_public_read",
    "GRANT SELECT ON public.store_tv_media TO anon, authenticated",
):
    assert marker in sql, marker

# Current plan is reflected truthfully: no false 200/512 MB capability.
assert "file_size_bytes <= 52428800" in sql
assert "file_size_limit" in sql and "52428800" in sql
assert "MAX_FILE_BYTES=50*1024*1024" in ui
assert "50 MB por arquivo" in ui
assert "200 MB em imagens e 512 MB em vídeos" in ui

# Upload is library-only; playlist changes are draft until explicit RPC save.
assert "upload(path,file" in ui
assert "Não foram adicionados a nenhuma playlist" in ui
assert "rpc('save_store_tv_playlist'" in ui
assert "rpc('assign_store_tv_terminal_playlists'" in ui
assert "tvPlaylistSave" in ui and "tvAssignmentSave" in ui
assert 'data-tv-tab="media"' in admin and 'data-tv-tab="playlist"' in admin
assert 'data-tv-tab="assignments"' in admin and 'data-tv-page="assignments"' in admin
assert 'src="tv-media-library.js"' in admin

# Paired terminal playback resolves its saved assignment; legacy paths remain.
assert "pairedTerminalContent?.playlist_id" in player
assert "store_tv_playlist_media" in player and "store_tv_media" in player
assert "settings.content_source==='custom_playlist'" in player
assert "Controls anteriores" not in ui  # UI keeps legacy controls behind an explicit compatibility section
assert "tvLegacyControls" in ui and "fieldset.disabled=true" in ui
assert "location.reload()" in player
print("TV media/playlist contract: PASS")
