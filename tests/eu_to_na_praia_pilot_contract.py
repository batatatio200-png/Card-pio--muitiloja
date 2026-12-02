from pathlib import Path
from html.parser import HTMLParser
import re

root=Path(__file__).resolve().parent.parent
html=(root/'eu-to-na-praia.html').read_text()
config=(root/'eu-to-na-praia-config.js').read_text()
class Parse(HTMLParser):
    def __init__(self): super().__init__(); self.ids=[]; self.inline=[]; self.in_inline=False
    def handle_starttag(self,tag,attrs):
        attrs=dict(attrs)
        if 'id' in attrs:self.ids.append(attrs['id'])
        if tag=='script' and 'src' not in attrs:self.in_inline=True
    def handle_endtag(self,tag):
        if tag=='script':self.in_inline=False
    def handle_data(self,data):
        if self.in_inline:self.inline.append(data)
p=Parse();p.feed(html);js=''.join(p.inline)
assert len(p.ids)==len(set(p.ids)), 'duplicate HTML IDs'
assert "brandName: 'Eu Tô Na Praia'" in config and 'city: \'Bertioga\'' in config
assert 'navigator.geolocation.getCurrentPosition' in js
assert "getElementById('locateMe').addEventListener('click'" in js, 'GPS must require an explicit click'
assert not re.search(r'\b(fetch|XMLHttpRequest|sendBeacon)\s*\(',js), 'no location or guide data upload in this static pilot'
assert not any(x in js.lower() for x in ['localstorage','sessionstorage','watchposition'])
assert 'navigator.geolocation.getCurrentPosition' not in html.split("<script>")[0], 'no geolocation request on initial page load'
assert 'OpenStreetMap' in html and 'geojson' not in html.lower()
assert 'tio-batata' not in html.lower(), 'pilot must not route into the Tio Batata store'
assert 'tio batata' in (root/'docs'/'eu-to-na-praia-pilot.md').read_text().lower(), 'docs must declare no store changes'
assert all(s in html for s in ['Praia da Enseada','Praia de Itaguaré','Forte São João','São Lourenço'])
experiences=(root/'eu-to-na-praia-experiencias.html').read_text()
assert 'id="experienceEntry"' in html and "new URL('eu-to-na-praia-experiencias.html'" in html
assert 'eu-to-na-praia-experiencias.html' in html
assert 'data-kind="hospedagem"' in experiences and 'data-kind="barraca"' in experiences
assert "safeType==='hospedagem'||safeType==='camping'" in experiences
assert "safeType==='barraca'" in experiences
assert "x.hidden=true" in experiences and 'experienceCarousel' in experiences
assert 'originContext' in experiences and 'origem_nome' in experiences
assert "new URL('web.html'" in experiences and "link.hidden=false" in experiences
assert 'estabelecimentos parceiros ainda não estão cadastrados' in experiences
assert 'bertioga.sp.gov.br/turismo/pontos-turisticos/trilhas' in experiences
assert all(x in experiences for x in ['Itaguaré: natureza mais reservada','Riviera de São Lourenço','Barra do Una','São Sebastião · além de Bertioga','turismosaosebastiao.com.br/item/barra-do-una','Praia de São Lourenço · Prefeitura'])
assert 'Prainha Branca' not in experiences and 'www.guaruja.sp.gov.br' not in experiences
assert 'id="praias"' in experiences and 'id="beachRulesPanel"' in experiences
assert 'id="experiencias" aria-labelledby="experiencesTitle" hidden' in experiences, 'offer carousel must be hidden until rules are acknowledged'
assert 'id="continueBeach"' in experiences and "detail.hidden=true;activities.hidden=false" in experiences
assert all(x in experiences for x in ['data-beach="itag-uare"','data-beach="riviera"','data-beach="barra-do-una"','data-beach="enseada"','data-beach="guaratuba"','data-beach="boraceia"'])
assert "params.get('praia')" in experiences and "chooseBeach(requestedBeach)" in experiences
assert 'selectedBeachSource' in experiences and 'confirm' in experiences.lower()
assert all(x in experiences for x in ['c.dataset.beachMatch===currentBeach','data-beach-match="barra-do-una"','data-beach-match="riviera"'])
assert 'href="#praias">Escolher praia' in experiences
assert 'Veja o que tem para curtir nas praias' in experiences
assert 'id="localBusinesses"' in experiences and 'id="businessGrid"' in experiences
assert all(x in experiences for x in ['Índia das Ostras','Barraca do Carvalho','Giselle Restaurante e Bar','Barraca do Careca','Barraca Débora','Petisco da Mary'])
assert 'Google Maps' in experiences and 'consultados em fontes públicas em 24/11/2026' in experiences
assert 'não confirmam parceria, disponibilidade ou operação presencial' in experiences
assert all(x in experiences for x in ['Barraca da Dai','Barraca do Carlinho','Point da Família','Sol e Mar Barraca de Praia','Barraca do Denis'])
assert 'Barraca da Hélia' in experiences and 'Foto a confirmar' in experiences
assert 'Maitinga · entre Carlinho e Dai · Bertioga' in experiences and 'Sem imagem pública identificada' in experiences
assert experiences.index("name:'Barraca do Carlinho'") < experiences.index("name:'Barraca da Hélia'") < experiences.index("name:'Barraca da Dai'")
assert 'photoPending:true' in experiences and 'item.photoPending?' in experiences and 'foto pendente.' in experiences
assert 'Barraca do Careca' in experiences
assert all(x in experiences for x in ['POUSADA MAITINGA','Cádiz Pousada e Lazer','Pé na Areia Hotel Pousada','Inn 12 Acquaville','Pousada La Naila','Pousada do Francês Bertioga','Praia Maitinga - Hospedagem'])
assert all(x in experiences for x in ['Bella Casa Pães e Doces','Farma Saúde','Supermercado Krill','Dom Miguel Espaço Gourmet','Sorveteria Napoleta Bertioga'])
assert '\"category\":\"hospedagem\"' in experiences and "safeType==='hospedagem'||safeType==='camping'" in experiences
assert 'Conferir no mapa ↗' in experiences and 'mapsUrl' in experiences
assert all(v in experiences for v in ['Barracas','Hospedagem','Restaurantes','Passeios e experiências','Adegas e tabacarias','Outros comércios e serviços'])
assert "categoryOrder=['barraca','hospedagem','restaurante','passeio','adega_tabacaria','comercio']" in experiences
assert "categoryLabels[category]+' ('+items.length+')'" in experiences
assert 'business-category-group' in experiences and 'business-category-title' in experiences
assert 'Passeio de Escuna em Bertioga — barco do pirata' in experiences and "category:'passeio'" in experiences
assert all(n in experiences for n in ['Adega & Tabacaria Siqueira','Smoke Culture headshop','Salsa Tabacaria Headshop',"Tabacaria Bert's narguilé",'Adega Diretoria Drinks','Adega Litoral','Adega Império Drink’s','ADEGA CAMALEÃO'])
assert '"category":"adega_tabacaria"' in experiences and "Adegas e tabacarias" in experiences
assert all(x in experiences for x in ['Centro · Bertioga','Centervalle · Bertioga','Jardim Albatroz · Bertioga','Jardim Vicente de Carvalho · Bertioga','Maitinga · Bertioga'])
assert 'Ver como funcionaria' in experiences and 'demoUrl' in experiences
assert 'categoryFilters' in experiences and "group.hidden=value!=='todas'" in experiences
assert "area:'Itaguaré · Bertioga',category:'restaurante'" in experiences and "area:'Barra do Una · São Sebastião',category:'restaurante'" in experiences
assert "Dom Miguel Espaço Gourmet" in experiences and '"category":"restaurante"' in experiences
assert 'separados pela região' in experiences and 'Fotos têm crédito abaixo' in experiences
assert 'Sou responsável — quero anunciar' in experiences and 'openJoin(item,cta)' in experiences
assert 'role="dialog" aria-modal="true"' in experiences and 'Cadastro, planos/preços, pagamento e confirmação ainda não estão conectados' in experiences
assert 'nenhum dado será enviado ou salvo' in experiences
assert 'grid.append(card)' in experiences and 'businessGrid.append(group)' in experiences and 'item.photo' in experiences and 'item.creditUrl' in experiences
assert '(showcase.hidden?activities:showcase).scrollIntoView' in experiences and 'renderBusinesses(currentBeach)' in experiences
assert "safeType==='barraca'&&item.category==='barraca'" in experiences and 'object-fit:contain' in experiences
assert 'class="beach-guide"' in html and html.index('class="beach-guide"') < html.index('id="novidades"'), 'beach rules should be prominent before news'
assert all(s in html for s in ['o que pode e o que é melhor evitar','Camping e churrasco','Tendas e barracas','Animais e caixas de som','Veja o alerta da Prefeitura'])
# Family wristband entry point and installable web-app shell.
assert 'id="family-safety"' in html and 'Pulseirinha de proteção para a família' in html
assert 'até dois perfis infantis por responsável' in html and 'sem rastreamento automático' in html
assert 'href="eu-to-na-praia-pulseirinha-demo.html"' in html and 'id="installApp"' in html
assert 'rel="manifest" href="eu-to-na-praia.webmanifest"' in html
assert 'serviceWorker.register' not in js, 'must not replace the store root service worker'
assert 'beforeinstallprompt' in js and 'Adicionar à Tela de Início' in js
import json
manifest=json.loads((root/'eu-to-na-praia.webmanifest').read_text())
assert manifest['display']=='standalone' and manifest['start_url']=='./eu-to-na-praia.html'
assert manifest['scope']=='./eu-to-na-praia' and len(manifest['icons'])>=2
for icon in manifest['icons']:
    from PIL import Image
    image=Image.open(root/icon['src'])
    expected=int(icon['sizes'].split('x')[0])
    assert image.size==(expected,expected)
brace=Parse();demo=(root/'eu-to-na-praia-pulseirinha-demo.html').read_text();brace.feed(demo)
assert len(brace.ids)==len(set(brace.ids)), 'duplicate demo HTML IDs'
assert 'máximo 2' in demo and 'Perfil de exemplo 1' in demo and 'Perfil de exemplo 2' in demo
assert 'não há login, qr válido, armazenamento ou envio' in demo.lower()
assert 'Simular leitura deste QR' in demo and 'Você encontrou esta criança?' in demo
assert 'Procure o salva-vidas mais próximo.' in demo and 'Ligar para o responsável' in demo
assert 'Telefone do responsável (fictício)' in demo and 'Ponto informado pela família:' in demo
assert 'shareGuardian' in demo and 'showChild1' in demo and 'showPoint1' in demo
assert "guardianName.value.trim().split(/\\s+/)[0]" in demo, 'public preview only displays guardian first name'
assert 'não aparece como texto' in demo and 'serviço de intermediação de chamadas' in demo
assert "call.addEventListener('click'" in demo and 'nenhuma ligação foi iniciada' in demo
assert 'tel:' not in demo.lower(), 'demonstration must not trigger a real call'
assert not re.search(r'\b(fetch|XMLHttpRequest|sendBeacon)\s*\(',demo), 'demo must not upload profile data'
assert not any(x in demo.lower() for x in ['localstorage','sessionstorage','watchposition','geolocation','serviceworker.register'])
assert 'guardianPhone' in demo and 'textContent=guardianPhone' not in demo and "phone.value" not in demo, 'guardian phone must not render in public preview'
print('Eu Tô Na Praia contract checks passed (static source checks only).')
prototype=(root/'eu-to-na-praia-escuna-demo.html').read_text()
assert 'Passeio de Escuna em Bertioga' in prototype and 'Escuna Gênesis' in prototype
assert 'Experiência do visitante' in prototype and 'Visão do responsável' in prototype
assert 'Vendas de ingresso até' in prototype and 'Adicionar horário de saída' in prototype
assert 'Simular escolha de ingresso' in prototype and 'não é reserva' in prototype
assert 'não há reserva, venda de ingresso, cobrança, envio de dados' in prototype.lower()
assert not re.search(r'\b(fetch|XMLHttpRequest|sendBeacon)\s*\(',prototype), 'demo must not send booking or operator data'
assert not any(x in prototype.lower() for x in ['localstorage','sessionstorage']), 'demo does not persist schedule changes'
assert 'eu-to-na-praia-escuna-demo.html' in experiences
