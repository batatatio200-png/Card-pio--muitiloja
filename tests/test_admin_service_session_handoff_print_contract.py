from pathlib import Path

root = Path(__file__).resolve().parents[1]
admin = (root / "admin.html").read_text()

print_start = admin.index("const printBtn=document.createElement('button')")
print_end = admin.index("const controls=document.createElement('div')", print_start)
print_block = admin[print_start:print_end]
assert "printBtn.disabled" not in print_block
assert "stationBtn.disabled" not in print_block
assert "Liberado para imprimir após confirmação do pagamento" not in print_block
assert "Imprimir pedido" in print_block
assert "prep_station" in admin and "printOrderReceipt(o,stationItems,station)" in print_block

card_start = admin.index("card.append(info);if(o.waiter_handed_off_at)")
assignment_start = admin.index("if((o.fulfillment==='table'||o.service_session_id)&&o.status==='ready'", card_start)
visible_handoff = admin[card_start:assignment_start]
assert "Entregue por " in visible_handoff
assert "Status: Entregue" in visible_handoff
assert "Pagamento pendente de '+money(o.total)" in visible_handoff
assert "paymentState.textContent=o.payment_status==='paid'?'Pago'" in visible_handoff
assignment_end = admin.index("const lines=document.createElement('div')", assignment_start)
assert "if(o.waiter_handed_off_at)" not in admin[assignment_start:assignment_end]

assert "if(o.service_session_id&&o.payment_status!=='paid'&&!['new','cancelled'].includes(value))op.disabled=true" in admin
assert "sb.rpc('update_order_status'" in admin
receipt = admin[admin.index("function printOrderReceipt"):admin.index("let loyaltyProducts")]
assert "SETOR " in receipt and "Comanda avulsa" in receipt and "stationHeading" in receipt
print("PASS: standalone-comanda print enabled; delivery and payment state visible; status gating and sector/mode receipt preserved.")
