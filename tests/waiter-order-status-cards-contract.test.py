from pathlib import Path

root = Path(__file__).resolve().parents[1]
web = (root / 'web.html').read_text()
sql = (root / 'supabase/migrations/20261126213900_waiter_session_order_status_rows.sql').read_text()
tv = (root / 'tv-screen.html').read_text()
tvsql = (root / 'supabase/migrations/20261126213800_tv_order_status_immediate.sql').read_text()
config = (root / 'config.js').read_text()

# The waiter session returns separate order rows and never folds statuses together.
assert "'order_number',o.order_number" in sql
assert "'status',o.status" in sql
assert "'tracking_token',o.tracking_token" in sql
assert "where store_id=v_store.id and service_session_id=v_session.id order by created_at desc limit 30" in sql
assert "status<>'cancelled'" not in sql.lower()

# Customer UI creates one visible card/status badge per order and links to that order's own token.
assert "row.dataset.orderNumber=String(o.order_number)" in web
assert "badge.dataset.status=o.status" in web
assert "badge.textContent=labels[o.status]||o.status" in web
assert "u.searchParams.set('token',o.tracking_token)" in web
assert "link.textContent='Acompanhar este pedido'" in web
assert 'publicSessionRefreshTimer=setInterval(()=>{if(!document.hidden)loadPublicServiceSession()},5000)' in web
assert 'publicSessionRefreshBusy' in web

# TV feed includes waiter-entered orders from the moment they are received, and shows immediate status changes.
for status in ('new', 'confirmed', 'preparing', 'ready', 'out_for_delivery'):
    assert f"'{status}'" in tvsql
for status in ('delivered', 'cancelled'):
    assert f"'{status}'" in tvsql
assert '90 seconds' in tvsql
assert 'created_by_display_name' in tvsql and 'assigned_waiter_name' in tvsql
assert 'customer_phone' not in tvsql and 'address' not in tvsql
assert 'orderBoardSignature' in tv and 'if(changed&&rows.length){renderOrderBoard(rows,0)}' in tv
assert 'orderPoll=setInterval(pollOrders,2000)' in tv
assert 'deploy-preview-172--tio-batata-cardapio.netlify.app' in config
assert 'https://ejsiymcevzdxeefptvmq.supabase.co' in config
print('Waiter order cards / per-order statuses / immediate TV changes: PASS')
