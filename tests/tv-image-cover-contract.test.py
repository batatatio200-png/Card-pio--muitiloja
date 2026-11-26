from pathlib import Path
html=(Path(__file__).resolve().parents[1]/'tv-screen.html').read_text()
assert '.media img{display:block;width:100%;height:100%;min-width:0;min-height:0;object-fit:cover;object-position:center;border:0}' in html
assert '.media iframe,.media video{width:100%;height:100%;object-fit:contain;border:0}' in html
assert 'function renderOrderNotice(order)' in html
assert 'renderOrderNotice(pendingOrderAlerts.shift())' in html
print('TV image fill preserves player content and order flow: PASS')
