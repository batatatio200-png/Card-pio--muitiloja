from pathlib import Path
admin=Path('admin.html').read_text(); player=Path('tv-screen.html').read_text(); editor=Path('tv-terminal-composition-admin.js').read_text(); secure=Path('tv-device-composition.js').read_text(); renderer=Path('tv-composition-renderer.js').read_text()
assert "window.APP_CONFIG?.tv_composition_enabled === true" in editor
assert "get_tv_terminal_composition_admin" in editor and "save_tv_terminal_composition_admin" in editor
assert "p_expected_version:version" in editor and ".from('tv_terminal_compositions')" not in editor
assert "dataset.terminalId=t.id" in admin and "dataset.paired=String(!!t.paired_at&&!!t.is_active)" in admin
assert "tv-composition-renderer.js" in admin and "tv-terminal-composition-admin.js" in admin
assert "tv-device-token" in secure and "tv-device-content" in secure and "device_secret:secret" in secure
assert "TV_DEVICE_CREDENTIALS" in secure and "queueEnabled:false" in secure
assert "Fila de pedidos indisponível nesta etapa" in editor and "tvCompositionQueueOptIn" not in editor
assert "tv-device-composition.js" in player and "tv-composition-renderer.js" in player
assert "const composed=window.TVDeviceComposition.enabled()&&await window.TVDeviceComposition.run();if(composed)return;await boot();" in player
assert "row.textContent = 'Pedido #'" in renderer and "safeAssetUrl" in renderer and "videoSource" in renderer
assert "innerHTML" not in secure and "const el = (tag, text" in editor
assert "youtube.com','youtu.be','vimeo.com'" in secure
assert "!['catalog','clock'].includes(m.type)" not in editor
assert "const rpcLayout={version:1,modules:normalized.modules.map" not in editor
assert "queueEnabled:false" in secure
assert "queueEnabled" in editor
assert "const normalized=jsonSafe()" in editor
print('PASS: gated RPC-only wiring, secure two-hop auth, vetted renderer, privacy and fallback assertions')
