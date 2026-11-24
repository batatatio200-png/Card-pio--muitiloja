from html.parser import HTMLParser
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
hub=(ROOT/'store-workspace.html').read_text()
admin=(ROOT/'admin.html').read_text()
for text in (hub,admin):
    p=HTMLParser();p.feed(text);p.close()
for token in ("module('Cardápio e estoque'", "label:'Cadastrar produto'", "label:'Produtos e estoque'", "module('Vendas'", "module('Pedidos'", "module('Balcão / PDV'", "model==='salon'", "model==='hospitality'", "salon-admin.html?loja=", "lodging-admin.html?loja=", "sinal recebido fora do sistema", "!ownerError&&isOwner===true"):
    assert token in hub, token
# The URL constructor must bind its local argument rather than an undefined variable.
assert "new URLSearchParams({loja:store.slug,painel:panel})" in hub
assert "new URLSearchParams({loja:store.slug,painel})" not in hub
# The table payment dialog must exist when the synchronous admin script binds handlers.
assert admin.index('<dialog id="adminCloseTableBillDialog"') < admin.index('<script>\nlet activeAdminPage=')
assert "section.hidden=true" in hub
assert "showAdminPage(safePanels.has(requestedPanel)?requestedPanel:defaultAdminPage)" in admin
assert "sectionTargets[new URLSearchParams(location.search).get('secao')]" in admin
assert "produtos:['catalog','productAddPanel']" in admin
assert "estoque:['catalog','productsPanel']" in admin
assert "vendas:['sales','salesPanel']" in admin
print('Branch-specific workspace and authorized deep-link contract: PASS')



# Sales dashboard: readable contrast, period shortcuts, payment/status/channel and text filters.
for token in ("id=\"salesPaymentFilter\"", "id=\"salesStatusFilter\"", "id=\"salesChannelFilter\"", "id=\"salesSearch\"", "data-sales-range=\"today\"", "function renderSalesOrders()", "methodCard", "methodPix", "methodCash", "sales-order-card"):
    assert token in admin, token
assert "#salesPanel .channel-sales-grid .item" in admin
assert "background:#f5f9f7!important" in admin
print('Sales dashboard filters and contrast contract: PASS')
