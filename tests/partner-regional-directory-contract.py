from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
web = (ROOT / 'web.html').read_text()
client = (ROOT / 'partner-proximity-client.js').read_text()

assert '<script src="partner-proximity-client.js"></script>' in web
assert "db.rpc('get_qr_nearby_partners'" in web
assert 'nearbyPartners=nearby;renderPartnerCards()' in web
assert 'Os comércios parceiros aprovados desta região aparecem automaticamente.' in web

start = web.index('function renderPartnerCards(){')
end = web.index('async function loadStorefrontCards()', start)
renderer = web[start:end]
assert "if(slug!=='tio-batata')" in renderer
assert "['hosted_store','external'].includes(partner.partner_type)" in renderer
assert "partner.cover_url" in renderer and "!/^https:\\/\\//i.test(imageUrl)" in renderer
assert 'PartnerProximityClient.catalogPath(partner)' in renderer
assert 'PartnerProximityClient.externalDestination(partner)' in renderer
assert 'link.href=destination' in renderer
assert 'link.append(image);card.append(link)' in renderer
assert "document.getElementById('showRegionalPartners').classList.toggle('hidden',count===0)" in renderer
assert 'id="showRegionalPartners"' in web
assert "document.getElementById('showRegionalPartners').onclick=showPartners" in web
assert 'createElement(\'button\')' not in renderer
assert 'storefrontCards' not in renderer
assert 'catalogDisplayPlaylist' not in renderer
assert 'playlist' not in renderer.lower()
assert 'renderLegacyPartnerCards();return' in renderer
assert "nearbyPartners=[];renderPartnerCards()" in web
assert 'function catalogPath(partner)' in client
assert 'function externalDestination(partner)' in client
print('PASS: regional directory loads proximity results, shows image-only direct links, is independent from playlists and preserves other-store directory behavior.')
