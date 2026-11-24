(function () {
  const scriptUrl = document.currentScript && document.currentScript.src;
  function loadSharedCarousel() {
    if (window.OfferCarousel) return Promise.resolve();
    if (window.__offerCarouselLoad) return window.__offerCarouselLoad;
    window.__offerCarouselLoad = new Promise((resolve, reject) => {
      const script = document.createElement('script');
      script.src = scriptUrl ? new URL('offer-carousel.js' + new URL(scriptUrl).search, scriptUrl).href : 'offer-carousel.js';
      script.onload = resolve;
      script.onerror = reject;
      document.head.append(script);
    });
    return window.__offerCarouselLoad;
  }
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
    try { const url = new URL(value); return url.protocol === 'https:' ? url.href : ''; } catch (_) { return ''; }
  }

  function renderOrigin() {
    if (window.__multilojaOriginUiReady) return;
    const header = document.querySelector('body > header.header');
    const home = document.getElementById('homeView');
    const storeData = typeof store !== 'undefined' ? store : null;
    if (!header || !home || !storeData || !storeData.name || !window.OfferCarousel) return;
    window.__multilojaOriginUiReady = true;

    const logo = document.getElementById('logo');
    const wordmark = document.getElementById('wordmark');
    const tag = header.querySelector('.tag');
    const banner = document.getElementById('banner');
    if (banner) home.prepend(banner);
    header.replaceChildren();
    header.id = 'originHeader';
    header.className = 'origin-sticky';
    header.dataset.storeSlug = String(storeData.slug || '');

    const identity = document.createElement('div');
    identity.className = 'origin-main';
    if (logo) {
      logo.className = 'origin-logo';
      logo.alt = 'Logo de ' + storeData.name;
      const logoUrl = safeHttpsUrl(storeData.logo_path);
      if (logoUrl) { logo.src = logoUrl; logo.style.display = 'block'; logo.hidden = false; }
      else { logo.removeAttribute('src'); logo.style.display = 'none'; }
      identity.append(logo);
    }
    const copy = document.createElement('div'); copy.className = 'origin-copy';
    const welcome = document.createElement('span'); welcome.className = 'origin-welcome'; welcome.textContent = welcomePrefix(storeData.name);
    const name = document.createElement('h1'); name.className = 'origin-name'; name.textContent = storeData.name; name.id = 'originStoreName';
    copy.append(welcome, name); identity.append(copy);
    if (tag) { tag.className = 'origin-tag'; identity.append(tag); }
    header.append(identity);

    const rail = document.createElement('section');
    rail.id = 'originPartnerBar'; rail.className = 'sticky-partner-bar hidden';
    rail.setAttribute('aria-label', 'Ofertas ativas da plataforma e parceiros desta loja');
    header.append(rail);
    document.documentElement.classList.add('origin-ui-active');

    const currentCards = typeof storefrontCards !== 'undefined' && Array.isArray(storefrontCards) ? storefrontCards : [];
    window.OfferCarousel.mount(rail, currentCards);
    const legacy = document.getElementById('partnerFeatureArea');
    if (legacy) legacy.classList.add('hidden');
    if (wordmark) wordmark.textContent = storeData.name;
  }

  loadSharedCarousel().then(() => {
    let attempts = 0;
    const timer = window.setInterval(() => {
      attempts += 1;
      try {
        if (typeof store !== 'undefined' && store && store.id && document.title === store.name + ' — Cardápio') {
          renderOrigin();
          if (window.__multilojaOriginUiReady) window.clearInterval(timer);
        }
      } catch (error) { console.warn('Cabeçalho de origem não foi atualizado.', error); }
      if (attempts > 600) window.clearInterval(timer);
    }, 100);
  }).catch(error => console.warn('Carrossel de ofertas indisponível.', error));
})();
