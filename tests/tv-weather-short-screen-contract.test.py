from pathlib import Path
html = Path(__file__).resolve().parents[1].joinpath('tv-screen.html').read_text()
assert 'padding-top:0' in html
assert '@media (max-height:600px) and (min-aspect-ratio:1/1)' in html
for marker in (
    '.screen{padding:clamp(8px,1.6vw,18px);gap:6px}',
    '.sideInfo{padding-top:0;gap:6px}',
    '.stage{min-height:0;overflow:hidden}',
    '.slide{width:100%;height:100%;max-height:100%;min-height:0;grid-template-rows:minmax(0,1fr);border-radius:14px}',
    '.media img{display:block;width:100%;height:100%;min-width:0;min-height:0;object-fit:contain;border:0}',
    'object-fit:contain',
    '.portrait .screen{width:min(100vw,56.25vh)',
    'pairedTerminalContent?.playlist_id',
):
    assert marker in html, marker
assert html.index('<header class="top">') < html.index('<div id="weatherLayer"></div>') < html.index('<div class="clock" id="clock">') < html.index('<section class="stage"')
print('Short landscape / Totem fit and media preservation: PASS')
