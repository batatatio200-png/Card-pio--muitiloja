from pathlib import Path
root=Path(__file__).resolve().parents[1]
w=(root/'waiter.html').read_text(); web=(root/'web.html').read_text()
checks={
 'waiter QR uses fixed table-style card':'id="serviceSessionQrCard"' in w and 'class="table-qr-card hidden"' in w,
 'QR creation does not show modal':'serviceSessionQrDialog' not in w,
 'new session immediately leaves QR visible':"if(s.status==='open'&&s.public_token)showServiceSessionQr(s)" in w,
 'QR still opens shared public card catalog':'new URL(\'web.html\',location.origin)' in w,
 'public home and partner carousel remain':'id="homeView"' in web and 'get_public_partner_ads' in web and 'showPartners' in web and 'id="showMenu"' in web,
 'session order summary displays status and item':'serviceSessionCustomerOrders' in web and 'payment_status' in web and 'items' in web,
 'per-order tracking link is visible':'Acompanhar pedido' in web and 'tracking_token' in web,
 'customer can add more items':'Adicionar mais itens' in web and 'Voltar ao cardápio e adicionar mais itens' in web,
 'client QR continues to use dedicated create RPC':'public_create_service_session_order' in web,
}
for label,ok in checks.items(): print(('PASS' if ok else 'FAIL'),label); assert ok,label
