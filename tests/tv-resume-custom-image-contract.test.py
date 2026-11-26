from pathlib import Path
root=Path(__file__).resolve().parents[1]
tv=(root/"tv-screen.html").read_text()
admin=(root/"admin.html").read_text()
sql=(root/"supabase/migrations/20261126200000_tv_order_notification_image.sql").read_text()
assert "settings?.order_notification_image_url||lastOrderImage" in tv
assert "document.addEventListener('visibilitychange'" in tv and "resumeTvSession(true)" in tv
assert "window.addEventListener('pageshow'" in tv and "window.addEventListener('online'" in tv
assert "function resumeTvSession(forceReload=false)" in tv
assert "tvOrderImageFile" in admin
assert "uploadBrandImage(orderImageFile,'tv-order-notification')" in admin
assert "order_notification_image_url:orderImageUrl" in admin
assert "order_notification_image_url text" in sql
assert "object-fit:cover;object-position:center" in tv
assert "contentSlidesSinceBoard>=3" in tv
print("Resume, order image setting, privacy and cadence contract: PASS")
