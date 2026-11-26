from pathlib import Path
root = Path(__file__).resolve().parents[1]
tv = (root / 'tv-screen.html').read_text()
admin = (root / 'admin.html').read_text()
sql = (root / 'supabase/migrations/20261126180000_tv_order_interstitials.sql').read_text()

# Real notifications are interstitial slides, not a floating layer over the playlist.
assert 'orderLayer' not in tv and 'renderOrders()' not in tv and 'activeOrderAlerts' not in tv
assert 'function renderOrderNotice(order)' in tv
assert 'pendingOrderAlerts.push({order_number:o.order_number,status:o.status' in tv
assert 'else if(pendingOrderAlerts.length){renderOrderNotice(pendingOrderAlerts.shift())}' in tv
assert 'ATUALIZAÇÃO DO PEDIDO' in tv
# Only order number + current status appear on the shared/public TV; no personal fields.
assert "detail.textContent='Pedido #'+String(order.order_number)" in tv
assert 'customer_name' not in tv and 'customer_phone' not in tv
for status in ('new', 'confirmed', 'preparing', 'ready', 'out_for_delivery', 'delivered', 'cancelled'):
    assert f"{status}:'" in tv
    assert f"'{status}'" in sql
# Both catalog fields are optional and wired from the authenticated store settings UI.
assert "show_product_descriptions!==false" in tv and "show_product_prices!==false" in tv
assert tv.count('description:tvProductDescription(p)') >= 3
assert "select('item_type,product_id,title,description,image_url,video_url,link_url,display_seconds,is_active,sort_order,sound_enabled')" in tv
assert "if(item.item_type==='product'&&item.product_id)" in tv
assert 'tvShowProductDescriptions' in admin and 'tvShowProductPrices' in admin
assert 'show_product_descriptions:document' in admin and 'show_product_prices:document' in admin
assert 'DEFAULT true' in sql
# Preserve automatic player refresh and the 10-second order poll.
assert 'setInterval(checkRefresh,10000)' in tv
assert 'orderPoll=setInterval(pollOrders,10000)' in tv
assert "p_store_slug:store?.slug||slug" in tv
print('TV order interstitial, privacy, catalog display and polling contract: PASS')
