from pathlib import Path
r=Path(__file__).resolve().parents[1]
sql=(r/"supabase/migrations/20261126210000_order_web_push.sql").read_text()
track=(r/"track.html").read_text();admin=(r/"admin.html").read_text();fn=(r/"netlify/functions/push-order.mjs").read_text();web=(r/"web.html").read_text();cfg=(r/"config.js").read_text();installer=(r/"install-app.js").read_text()
assert "audience IN ('store','customer')" in sql
assert 'register_customer_order_push_subscription' in sql and 'unregister_customer_order_push_subscription' in sql and 'register_store_push_subscription' in sql
assert 'fcm\\.googleapis\\.com' in sql and 'push\\.services\\.mozilla\\.com' in sql
assert 'tracking_token=p_tracking_token' in sql and "order_id=NEW.id" in sql
assert "TG_OP='INSERT'" in sql and "TG_OP='UPDATE'" in sql
assert 'vault.decrypted_secrets' in sql and 'net.http_post' in sql
assert 'orderPushPanel' in track and 'register_customer_order_push_subscription' in track
assert '/install-app.js' in track and 'VAPID_PUBLIC_KEY' in cfg
assert "const isOrderTrack=location.pathname.endsWith('/track.html')" in installer
assert "(isPublicMenu||isOrderTrack)?'/web.html?loja='" in installer
assert "orderAlertTimer=setInterval(pollNewOrders,15000)" in admin
assert 'register_store_push_subscription' in admin and 'pushManager.subscribe' in admin
assert 'PUSH_WEBHOOK_SECRET' in fn and 'VAPID_PRIVATE_KEY' in fn
assert 'timingSafeEqual' in fn and 'sendNotification' in fn
assert 'customer_phone' not in fn and 'tracking_token' not in fn
assert 'Acompanhar pedido e ativar avisos neste celular' in web and "searchParams.set('loja',slug)" in web
print('Customer/store push, install and privacy contract: PASS')
