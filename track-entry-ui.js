(function () {
  const scriptUrl = document.currentScript && document.currentScript.src;
  function loadSharedCarousel() {
    if (window.OfferCarousel) return Promise.resolve();
    if (window.__offerCarouselLoad) return window.__offerCarouselLoad;
    window.__offerCarouselLoad = new Promise((resolve, reject) => {
      const script = document.createElement('script');
      script.src = scriptUrl ? new URL('offer-carousel.js' + new URL(scriptUrl).search, scriptUrl).href : 'offer-carousel.js';
      script.onload = resolve; script.onerror = reject; document.head.append(script);
    });
    return window.__offerCarouselLoad;
  }
  const stylesheet = document.createElement('link'); stylesheet.rel = 'stylesheet';
  stylesheet.href = scriptUrl ? new URL('origin-ui.css' + new URL(scriptUrl).search, scriptUrl).href : 'origin-ui.css';
  document.head.append(stylesheet);

  function welcomePrefix(name) {
    const clean = String(name || '').trim();
    if (/^(a|à)\s+/i.test(clean)) return 'Bem-vindo à';
    if (/^(o|ao)\s+/i.test(clean)) return 'Bem-vindo ao';
    if (/(padaria|farmácia|lanchonete|loja|pizzaria|cafeteria|barraca|mercearia|sorveteria|clínica|academia|casa|cantina|doceria|confeitaria|boutique|churrascaria)$/i.test(clean)) return 'Bem-vindo à';
    return 'Bem-vindo ao';
  }

  const box = document.querySelector('.box');
  if (!box) return;
  const origin = document.createElement('header'); origin.id = 'trackingOriginHeader';
  origin.className = 'origin-sticky tracking-origin'; origin.hidden = true;
  const main = document.createElement('div'); main.className = 'origin-main';
  const copy = document.createElement('div'); copy.className = 'origin-copy';
  const welcome = document.createElement('span'); welcome.className = 'origin-welcome';
  const name = document.createElement('strong'); name.className = 'origin-name';
  const summary = document.createElement('div'); summary.className = 'origin-order-summary';
  const orderNumber = document.createElement('span'); orderNumber.className = 'origin-order-number';
  const orderStatus = document.createElement('span'); orderStatus.className = 'origin-order-status';
  summary.append(orderNumber, orderStatus); copy.append(welcome, name); main.append(copy, summary);
  const rail = document.createElement('section'); rail.className = 'sticky-partner-bar hidden'; rail.id = 'trackingPartnerBar';
  rail.setAttribute('aria-label', 'Ofertas ativas da plataforma e parceiros desta loja');
  origin.append(main, rail); box.prepend(origin);
  const legacyBrand = box.querySelector('.brand'); if (legacyBrand) legacyBrand.hidden = true;
  const legacyPartnerArea = document.getElementById('thanks');
  if (legacyPartnerArea) {
    const legacyHeading = Array.from(legacyPartnerArea.querySelectorAll('h2')).find(el => el.textContent.trim() === 'Parceiros');
    if (legacyHeading) legacyHeading.hidden = true;
    for (const selector of ['#partnerImageCarousel', '#partnerHero', '.partner-controls', '#directoryToggle', '#partnerDirectory']) {
      const node = legacyPartnerArea.querySelector(selector); if (node) node.hidden = true;
    }
  }

  let platformOffers = [];
  let offerLoadStarted = false;
  let renderedKey = null;
  function renderOffers() {
    if (!window.OfferCarousel) return;
    let orderPartners = [];
    try { if (typeof partners !== 'undefined' && Array.isArray(partners)) orderPartners = partners; } catch (_) {}
    const combined = [...platformOffers,
      ...orderPartners.filter(card => card && card.is_active !== false).map(card => ({ ...card, kind: 'partnership', is_active: true }))];
    const normalized = window.OfferCarousel.uniqueActiveCards(combined);
    const key = JSON.stringify(normalized.map(card => [card.id, card.title, card.description, card.link_url, card.image_path || card.image_url, card.platform_banner, card.price_amount]));
    if (key !== renderedKey) { renderedKey = key; window.OfferCarousel.mount(rail, normalized); }
  }
  async function loadPlatformOffers() {
    if (offerLoadStarted) return;
    offerLoadStarted = true;
    try {
      if (typeof sb === 'undefined') return;
      const result = await sb.from('platform_banners')
        .select('id,title,description,image_url,link_url,price_amount,sort_order,is_active')
        .eq('is_active', true).order('sort_order').order('created_at');
      if (!result.error && Array.isArray(result.data)) {
        platformOffers = result.data.map(row => ({
          id: 'platform-' + row.id, title: row.title, description: row.description || '',
          image_path: row.image_url, link_url: row.link_url, price_amount: row.price_amount, kind: 'promotion',
          platform_banner: true, is_active: row.is_active
        }));
      }
    } catch (error) { console.warn('Ofertas centrais indisponíveis na página de acompanhamento.', error); }
    renderOffers();
  }

  function updateOrigin() {
    const details = document.getElementById('details'); const message = document.getElementById('message');
    const detailLines = details ? Array.from(details.querySelectorAll('p')).map(el => el.textContent.trim()) : [];
    const storeLine = detailLines.find(line => line.startsWith('Loja:'));
    const orderLine = detailLines.find(line => line.startsWith('Pedido:'));
    const storeName = storeLine ? storeLine.slice('Loja:'.length).trim() : '';
    const preview = new URLSearchParams(location.search).get('preview') === '1';
    const resolvedName = storeName || (preview ? 'Tio Batata' : '');
    if (!resolvedName) return;
    welcome.textContent = welcomePrefix(resolvedName); name.textContent = resolvedName; origin.hidden = false;
    if (orderLine) orderNumber.textContent = orderLine.slice('Pedido:'.length).trim();
    const statusText = message ? message.textContent.trim() : '';
    if (statusText && statusText !== 'Atualizando…' && statusText !== 'Consultando status…') orderStatus.textContent = statusText;
    renderOffers();
  }

  loadSharedCarousel().then(() => { updateOrigin(); loadPlatformOffers(); })
    .catch(error => console.warn('Carrossel de ofertas indisponível.', error));
  const observer = new MutationObserver(updateOrigin);
  const details = document.getElementById('details'); const message = document.getElementById('message');
  if (details) observer.observe(details, { childList: true, subtree: true, characterData: true, attributes: true });
  if (message) observer.observe(message, { childList: true, subtree: true, characterData: true, attributes: true });
  window.setInterval(updateOrigin, 700);
})();
