from pathlib import Path
r=Path(__file__).resolve().parents[1]
s=(r/"track.html").read_text()
assert '<link rel="manifest" href="/manifest-cardapio.webmanifest">' in s
assert '<link rel="apple-touch-icon" href="/pwa-icon-192.png">' in s
assert '/install-app.js' in s
assert 'orderPushPanel' in s and 'register_customer_order_push_subscription' in s
assert 'isOrderTrack' in (r/"install-app.js").read_text()
print('Order tracker install manifest and push opt-in contract: PASS')
