"""Regression checks for automatic TV refresh without a manual refresh control."""
from pathlib import Path
html = Path(__file__).resolve().parents[1].joinpath('tv-screen.html').read_text()
assert 'Atualizar TV' not in html
assert 'refreshButton' not in html
assert 'async function snapshotTv()' in html
assert "db.from('store_tv_settings').select('*')" in html
assert "db.from('store_tv_playlist_items').select(" in html
assert "db.from('storefront_cards').select(" in html
assert "db.from('products').select(" in html
assert "db.rpc('get_store_tv_terminal_content',{p_terminal_id:terminalId})" in html
assert "db.from('store_tv_playlists').select('id,name,is_active,updated_at')" in html
assert "db.from('store_tv_playlist_media').select('id,media_id,display_seconds,sort_order,created_at')" in html
assert "db.from('store_tv_media').select('id,title,media_type,media_url,updated_at')" in html
assert 'setInterval(checkRefresh,10000)' in html
assert "document.addEventListener('visibilitychange',()=>{if(!document.hidden)checkRefresh()})" in html
assert "if(value!==refreshSignature){refreshSignature=value;location.reload()}" in html
# Retain the existing safety check so a terminal without active assignment cannot load customer content.
assert "pairedTerminalContent?.playlist_id" in html
print('TV automatic-refresh contract: PASS')
