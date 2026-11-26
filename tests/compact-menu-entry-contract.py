from html.parser import HTMLParser
from pathlib import Path

source = (Path(__file__).resolve().parents[1] / 'web.html').read_text()

class Elements(HTMLParser):
    def __init__(self):
        super().__init__()
        self.ids = []
        self.attrs = {}
    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if 'id' in attrs:
            self.ids.append(attrs['id'])
            self.attrs[attrs['id']] = attrs

page = Elements()
page.feed(source)
assert len(page.ids) == len(set(page.ids)), 'duplicate DOM ids'
assert 'discovery-strip' in source, 'compact regional strip missing'
assert 'NA REGIÃO' in source and 'Conheça os parceiros' in source
assert 'id="showPartners">Ver parceiros' in source
assert 'id="showMenu">Ir para o cardápio' in source
assert source.index('id="showPartners">Ver parceiros') < source.index('id="showMenu">Ir para o cardápio')
for element_id in ('promotionCarousel', 'partnerCarousel'):
    assert element_id in page.ids, f'legacy render target {element_id} must remain mounted'
assert 'class="feature-area hidden" aria-hidden="true"' in source
assert 'class="partner-feature-area hidden" id="partnerFeatureArea" aria-hidden="true"' in source
assert "section.classList.add('hidden');partnerIndex" in source, 'background partner loading must not reopen the carousel'
assert "document.getElementById('showPartners').onclick=showPartners" in source
assert "document.getElementById('showMenu').onclick=showMenu" in source
assert "function showPartners()" in source and "function showMenu()" in source

slots = (Path(__file__).resolve().parents[1] / 'partner-carousel-slots.js').read_text()
assert 'id=\"partnerAdApplicationsArea\"' in source
assert "document.getElementById('partnerAdApplicationsArea')" in source
assert 'anchor.append(section)' in slots
assert "anchor.insertAdjacentElement('afterend', section)" not in slots
print('PASS: compact entry, hidden initial carousels, stable renderer targets and navigation order')
