from pathlib import Path
p = Path(__file__).resolve().parents[1] / 'web.html'
s = p.read_text()
assert 'id="serviceSessionCustomerCard"' not in s
assert 'id="addMoreServiceItems"' not in s
assert 'id="serviceSessionCustomerOrders"' in s
assert 'id="showMenu"' in s and 'id="partnerCarousel"' in s and 'id="showPartners"' in s
assert "'Bem-vindo, '+publicServiceSession.customer_name" in s
assert 'Acompanhar pedido' in s and 'tracking_token' in s
assert 'Voltar ao cardápio e adicionar mais itens' not in s
render = s[s.index('function renderPublicServiceSessionSummary()'):s.index('\nasync function loadPublicServiceSession()')]
assert "if(!rows.length){box.classList.add('hidden');return}" in render
assert 'serviceSessionOrdersList' in render
start = s.index("if(serviceSessionToken){const button")
post = s[start:s.index("if(document.getElementById('fulfillment').value==='delivery'", start)]
assert 'publicServiceSession.orders.unshift' in post and 'showHome()' in post
print('PASS guest landing shows welcome, inline existing orders and tracking; no add-to-session banner; public menu/partners remain; successful order returns to welcome.')
