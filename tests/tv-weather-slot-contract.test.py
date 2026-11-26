from pathlib import Path
html = Path(__file__).resolve().parents[1].joinpath('tv-screen.html').read_text()
assert '.screen{height:100dvh;width:100vw;display:grid;grid-template-rows:auto auto minmax(0,1fr) auto' in html
assert '.sideInfo{position:relative;grid-row:2;left:auto;bottom:auto;z-index:2;display:flex;flex-direction:row;align-items:center;justify-content:flex-end' in html
assert '.brand h1{font-size:clamp(20px,4vh,44px);margin:0;min-width:0;max-width:100%;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}' in html
assert '.stage{grid-row:3;min-height:0' in html
assert '.bottom{grid-row:4;display:flex' in html
assert '.portrait .screen{grid-template-rows:auto auto minmax(0,1fr) auto}' in html
assert 'id="weatherLayer"' in html and 'id="orderLayer"' in html
assert html.index('<aside class="sideInfo">') < html.index('<footer class="bottom">')
assert html.index('<section class="stage"') < html.index('<aside class="sideInfo">')
assert 'position:fixed;left:clamp(12px,2vw,28px);bottom:clamp(56px,8vh,100px)' not in html
print('Weather/order overlay reserved-row contract: PASS')
