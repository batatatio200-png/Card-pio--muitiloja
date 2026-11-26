from pathlib import Path
root=Path(__file__).resolve().parents[1]
tv=(root/'tv-screen.html').read_text()
sql=(root/'supabase/migrations/20261126190000_tv_ready_order_board.sql').read_text()
assert 'function renderOrderBoard(rows=orderBoardRows,page=0)' in tv
assert "contentSlidesSinceBoard>=3" in tv
assert 'function renderOrderBoard(rows=orderBoardRows,page=0)' in tv
assert 'rows.slice(page*pageSize,(page+1)*pageSize)' in tv
assert "if(order.table_number){number.textContent+=' • Mesa '+String(order.table_number)}if(order.first_name){number.textContent+=' • '+shortDisplayName(order.first_name)}" in tv
assert 'renderOrderBoard(rows,page+1)' in tv
assert "orderBoardRows=rows" in tv
assert "p_store_slug:store?.slug||slug" in tv
assert "o.status IN ('preparing', 'ready')" in sql
assert "'first_name', q.first_name" in sql and "'waiter_name', q.waiter_name" in sql
assert "'table_number', q.table_number" in sql and "'items', q.items" in sql
assert "split_part(trim(coalesce(o.customer_name, '')), ' ', 1)" in sql
assert "assigned_waiter_name" in sql and "created_by_display_name" in sql
assert 'customer_phone' not in sql and 'customer_email' not in sql
assert "COALESCE(i.service_status, 'pending') <> 'delivered'" in sql
assert 'object-fit:cover;object-position:center' in tv
assert 'function renderOrderNotice' not in tv and 'pendingOrderAlerts' not in tv
assert 'orderPoll=setInterval(pollOrders,10000)' in tv
print('Ready/preparing queue board contract: PASS')
