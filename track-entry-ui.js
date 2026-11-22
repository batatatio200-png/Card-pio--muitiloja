(function () {
  const scriptUrl = document.currentScript && document.currentScript.src;
  const stylesheet = document.createElement('link');
  stylesheet.rel = 'stylesheet';
  stylesheet.href = scriptUrl ? new URL('origin-ui.css' + new URL(scriptUrl).search, scriptUrl).href : 'origin-ui.css';
  document.head.append(stylesheet);

  function welcomePrefix(name) {
    const clean = String(name || '').trim();
    if (/^(a|à)\s+/i.test(clean)) return 'Bem-vindo à';
    if (/^(o|ao)\s+/i.test(clean)) return 'Bem-vindo ao';
    if (/(padaria|farmácia|lanchonete|loja|pizzaria|cafeteria|barraca|mercearia|sorveteria|clínica|academia|casa|cantina|doceria|confeitaria|boutique|churrascaria)$/i.test(clean)) return 'Bem-vindo à';
    return 'Bem-vindo ao';
  }

  function safeHttpsUrl(raw) {
    const value = String(raw || '').trim();
    if (!/^https:\/\//i.test(value)) return '';
    try {
      const url = new URL(value);
      return url.protocol === 'https:' ? url.href : '';
    } catch (_) {
      return '';
    }
  }

  function cardKey(card) {
    const link = String(card.link_url || '').trim().toLowerCase();
    if (link) return 'url:' + link;
    return 'title:' + String(card.title || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim().toLowerCase();
  }

  function uniqueCards(cards) {
    const seen = new Set();
    return cards.filter(card => {
      const key = cardKey(card);
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    });
  }

  const box = document.querySelector('.box');
  if (!box) return;
  const origin = document.createElement('header');
  origin.id = 'trackingOriginHeader';
  origin.className = 'origin-sticky tracking-origin';
  origin.hidden = true;
  const main = document.createElement('div');
  main.className = 'origin-main';
  const copy = document.createElement('div');
  copy.className = 'origin-copy';
  const welcome = document.createElement('span');
  welcome.className = 'origin-welcome';
  const name = document.createElement('strong');
  name.className = 'origin-name';
  const summary = document.createElement('div');
  summary.className = 'origin-order-summary';
  const orderNumber = document.createElement('span');
  orderNumber.className = 'origin-order-number';
  const orderStatus = document.createElement('span');
  orderStatus.className = 'origin-order-status';
  summary.append(orderNumber, orderStatus);
  copy.append(welcome, name);
  main.append(copy, summary);
  const rail = document.createElement('section');
  rail.className = 'sticky-partner-bar hidden';
  rail.id = 'trackingPartnerBar';
  rail.setAttribute('aria-label', 'Ofertas da plataforma e parceiros vinculados ao pedido');
  const label = document.createElement('span');
  label.className = 'sticky-partner-label';
  label.textContent = 'Ofertas e parceiros';
  const cards = document.createElement('div');
  cards.className = 'sticky-partner-cards';
  cards.id = 'trackingPartnerCards';
  cards.setAttribute('role', 'list');
  rail.append(label, cards);
  origin.append(main, rail);
  box.prepend(origin);

  const legacyBrand = box.querySelector('.brand');
  if (legacyBrand) legacyBrand.hidden = true;
  const legacyPartnerArea = document.getElementById('thanks');
  if (legacyPartnerArea) {
    const legacyHeading = Array.from(legacyPartnerArea.querySelectorAll('h2')).find(el => el.textContent.trim() === 'Parceiros');
    if (legacyHeading) legacyHeading.hidden = true;
    for (const selector of ['#partnerImageCarousel', '#partnerHero', '.partner-controls', '#directoryToggle', '#partnerDirectory']) {
      const node = legacyPartnerArea.querySelector(selector);
      if (node) node.hidden = true;
    }
  }

  let platformOffers = [];
  let offerLoadStarted = false;
  let renderedCardsKey = null;
  async function loadPlatformOffers() {
    if (offerLoadStarted) return;
    offerLoadStarted = true;
    try {
      if (typeof sb === 'undefined') return;
      const result = await sb.from('platform_banners')
        .select('id,title,description,image_url,link_url,sort_order,is_active')
        .eq('is_active', true)
        .order('sort_order')
        .order('created_at');
      if (!result.error && Array.isArray(result.data)) {
        platformOffers = result.data.map(row => ({
          id: 'platform-' + row.id,
          title: row.title,
          description: row.description || '',
          image_path: row.image_url,
          link_url: row.link_url,
          kind: 'promotion',
          platform_banner: true,
          is_active: row.is_active
        }));
      }
    } catch (error) {
      console.warn('Ofertas centrais indisponíveis na página de acompanhamento.', error);
    }
    updateOrigin();
  }

  function updateOrigin() {
    const details = document.getElementById('details');
    const message = document.getElementById('message');
    const detailLines = details ? Array.from(details.querySelectorAll('p')).map(el => el.textContent.trim()) : [];
    const storeLine = detailLines.find(line => line.startsWith('Loja:'));
    const orderLine = detailLines.find(line => line.startsWith('Pedido:'));
    const storeName = storeLine ? storeLine.slice('Loja:'.length).trim() : '';
    const preview = new URLSearchParams(location.search).get('preview') === '1';
    const resolvedName = storeName || (preview ? 'Tio Batata' : '');
    if (!resolvedName) return;

    welcome.textContent = welcomePrefix(resolvedName);
    name.textContent = resolvedName;
    origin.hidden = false;
    if (orderLine) orderNumber.textContent = orderLine.slice('Pedido:'.length).trim();
    const statusText = message ? message.textContent.trim() : '';
    if (statusText && statusText !== 'Atualizando…' && statusText !== 'Consultando status…') {
      orderStatus.textContent = statusText;
    }

    let orderPartners = [];
    try {
      if (typeof partners !== 'undefined' && Array.isArray(partners)) orderPartners = partners;
    } catch (_) {}
    const combined = [
      ...platformOffers,
      ...orderPartners.filter(card => card && card.is_active !== false).map(card => ({ ...card, kind: 'partnership' }))
    ];
    const unique = uniqueCards(combined);
    const nextCardsKey = JSON.stringify(unique.map(card => [card.title, card.link_url, card.image_path, card.platform_banner]));
    if (nextCardsKey !== renderedCardsKey) {
      renderedCardsKey = nextCardsKey;
      cards.replaceChildren();
      for (const card of unique) {
        const href = safeHttpsUrl(card.link_url);
        const item = href ? document.createElement('a') : document.createElement('div');
        item.className = 'sticky-partner-card';
        item.setAttribute('role', 'listitem');
        if (href) {
          item.href = href;
          item.target = '_blank';
          item.rel = 'noopener noreferrer';
          item.setAttribute('aria-label', (card.platform_banner ? 'Oferta: ' : 'Parceiro: ') + card.title + ' — abre em nova aba');
        }
        const thumb = document.createElement('span');
        thumb.className = 'sticky-partner-thumb';
        const imageUrl = safeHttpsUrl(card.image_path);
        if (imageUrl) {
          const image = document.createElement('img');
          image.src = imageUrl;
          image.alt = '';
          image.loading = 'lazy';
          thumb.append(image);
        } else {
          thumb.textContent = card.platform_banner ? '★' : '✦';
          thumb.setAttribute('aria-hidden', 'true');
        }
        const detailsCopy = document.createElement('span');
        detailsCopy.className = 'sticky-partner-copy';
        const kind = document.createElement('span');
        kind.className = 'sticky-partner-kind';
        kind.textContent = card.platform_banner ? 'Oferta' : 'Parceiro';
        const title = document.createElement('strong');
        title.textContent = String(card.title || '');
        detailsCopy.append(kind, title);
        item.append(thumb, detailsCopy);
        cards.append(item);
      }
    }
    rail.classList.toggle('hidden', unique.length === 0);
  }

  if (typeof sb !== 'undefined') loadPlatformOffers();
  const observer = new MutationObserver(updateOrigin);
  const details = document.getElementById('details');
  const message = document.getElementById('message');
  if (details) observer.observe(details, { childList: true, subtree: true, characterData: true, attributes: true });
  if (message) observer.observe(message, { childList: true, subtree: true, characterData: true, attributes: true });
  window.setInterval(updateOrigin, 700);
  updateOrigin();
})();
