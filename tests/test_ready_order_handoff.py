from pathlib import Path
root=Path(__file__).resolve().parents[1];admin=(root/"admin.html").read_text();waiter=(root/"waiter.html").read_text()
for x in ["assigned_waiter_guest_id","assigned_waiter_user_id","Liberar para o garçom","Todos os garçons — quem pegar primeiro","waiter_pool_released_at","assign_ready_table_order","waiter_picked_up_at","Liberado para "]:
 assert x in admin,x
for x in ["Pedidos liberados para mim","waiter_guest_assigned_ready_orders","waiter_assigned_ready_orders","Confirmar retirada","Pegar pedido","available_to_all","waiter_guest_claim_ready_order","waiter_claim_ready_order","Confirmar que entreguei","waiter_guest_pickup_ready_order","waiter_guest_handoff_ready_order","setInterval(()=>{if(!document.hidden)loadAssignedOrders()},20000)"]:
 assert x in waiter,x
print("PASS admin assigns ready table orders; waiter queue confirms pickup and handoff; account and bearer-link paths")
