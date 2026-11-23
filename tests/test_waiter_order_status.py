from pathlib import Path
import re
s=(Path(__file__).resolve().parent.parent / 'waiter.html').read_text()
for x in ['Novo pedido','Confirmado','Em preparo','Pronto — pode retirar','Pronto — itens entregues','Pedido cancelado','Atualizar pedidos','order-status-badge','order-update-error']:
 assert x in s,x
assert "o.status==='ready'&&pendingItems" in s
assert "i.service_status!=='delivered'" in s
assert "setInterval(()=>{if(!document.hidden)refreshOrderStatus()},20000)" in s
assert "if(!table||table.id!==tableId||request!==ordersRequest)return" in s
assert "waiter_guest_table_orders" in s and "waiter_table_orders" in s
assert "waiter_guest_mark_item_delivered" in s and "mark_table_order_item_delivered" in s
assert "o.status!=='cancelled'&&o.payment_status!=='paid'" in s
assert 'Mostre este QR ao cliente' in s
print('PASS: statuses, ready vs delivered, refresh guard, errors, existing delivery/QR/payment guard')
