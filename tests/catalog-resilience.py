from pathlib import Path

html = (Path(__file__).parent.parent / "web.html").read_text()
start = html[html.index("async function start(){"):html.index("function renderPublicServiceSessionSummary")]

# Public store and catalog are loaded before optional auth/marketing/checkout data.
assert start.index("db.from('stores')") < start.index("db.rpc('get_public_store_categories'")
assert start.index("db.rpc('get_public_store_categories'") < start.index("db.from('products')")
assert start.index("db.from('products')") < start.index("loadMyStoreCustomer()")
assert "reportStageFailure('customer-profile'" not in start  # stage is passed through optional()
assert "optional('customer-profile',()=>loadMyStoreCustomer())" in start
assert "optional('loyalty',()=>loadPublicLoyaltyCampaigns())" in start
assert "deliveryOpt.disabled=true" in start and "tableOpt.disabled=true" in start
assert "payment-options" in start and "pixOption.disabled=!pixEnabled" in start
assert "Não foi possível carregar '+(stageLabels[stage]||'o cardápio')" in start

# Keep the existing splash action and its behavior unchanged.
assert '<button class="primary-cta" id="showMenu">Ver cardápio <span>→</span></button>' in html
assert "document.getElementById('showMenu').onclick=showMenu" in html
assert "function showMenu(){moveTioBatataVideo('tioBatataMenuVideoSlot')" in html
assert "location.search" in html and "const slug=" in html
print('catalog resilience static assertions: PASS')
