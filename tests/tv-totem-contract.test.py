from pathlib import Path
html = Path(__file__).resolve().parents[1].joinpath('tv-screen.html').read_text()
assert '.portrait .slide{width:min(100%,750px);height:100%;grid-template-columns:1fr;grid-template-rows:minmax(0,1.3fr) minmax(170px,.9fr)}' in html
assert '.portrait .demo-scene{grid-template-columns:1fr!important;grid-template-rows:minmax(0,1.2fr) minmax(0,.8fr)!important}' in html
assert '@media (min-aspect-ratio:1/1){.portrait .screen{width:min(100vw,56.25vh);height:100dvh;margin-inline:auto' in html
assert '.portrait .slide{width:100%;height:100%;grid-template-columns:1fr;grid-template-rows:minmax(0,1.2fr) minmax(0,.8fr)}' in html
assert 'object-fit:contain' in html
assert '@media (min-aspect-ratio:1/1){.portrait .slide{width:min(100%,1500px)' not in html
assert "settings.orientation==='portrait'" in html
print('Totem portrait layout contract: PASS')
