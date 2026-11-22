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

  function partnershipKey(card) {
    const link = String(card.link_url || '').trim().toLowerCase();
    if (link) return 'url:' + link;
    return 'title:' + String(card.title || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim().toLowerCase();
  }

  function removeDuplicateStorePartners(cards) {
    const seen = new Set();
    return cards.filter(card => {
      if (card.kind !== 'partnership') return true;
      const key = partnershipKey(card);
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    });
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

  function renderOrigin() {
    if (window.__multilojaOriginUiReady) return;
    const header = document.querySelector('body > header.header');
    const home = document.getElementById('homeView');
    const storeData = typeof store !== 'undefined' ? store : null;
    if (!header || !home || !storeData || !storeData.name) return;
    window.__multilojaOriginUiReady = true;

    const logo = document.getElementById('logo');
    const wordmark = document.getElementById('wordmark');
    const tag = header.querySelector('.tag');
    const banner = document.getElementById('banner');
    if (banner) home.prepend(banner);

    header.replaceChildren();
    header.id = 'originHeader';
    header.className = 'origin-sticky';

    const identity = document.createElement('div');
    identity.className = 'origin-main';
    if (logo) {
      logo.className = 'origin-logo';
      logo.alt = 'Logo de ' + storeData.name;
      const logoUrl = safeHttpsUrl(storeData.logo_path);
      if (logoUrl) {
        logo.src = logoUrl;
        logo.style.display = 'block';
        logo.hidden = false;
      } else {
        logo.removeAttribute('src');
        logo.style.display = 'none';
      }
      identity.append(logo);
    }

    const copy = document.createElement('div');
    copy.className = 'origin-copy';
    const welcome = document.createElement('span');
    welcome.className = 'origin-welcome';
    welcome.textContent = welcomePrefix(storeData.name);
    const name = document.createElement('h1');
    name.className = 'origin-name';
    name.textContent = storeData.name;
    name.id = 'originStoreName';
    copy.append(welcome, name);
    identity.append(copy);
    if (tag) {
      tag.className = 'origin-tag';
      identity.append(tag);
    }
    header.append(identity);

    const rail = document.createElement('section');
    rail.id = 'originPartnerBar';
    rail.className = 'sticky-partner-bar hidden';
    rail.setAttribute('aria-label', 'Ofertas da plataforma e parceiros cadastrados nesta loja');
    const label = document.createElement('span');
    label.className = 'sticky-partner-label';
    label.textContent = 'Ofertas e parceiros';
    const cards = document.createElement('div');
    cards.className = 'sticky-partner-cards';
    cards.id = 'originPartnerCards';
    cards.setAttribute('role', 'list');
    const directoryButton = document.createElement('button');
    directoryButton.className = 'sticky-partner-directory';
    directoryButton.type = 'button';
    directoryButton.textContent = 'Ver todos';
    directoryButton.setAttribute('aria-label', 'Ver todos os parceiros desta loja');
    directoryButton.hidden = true;
    directoryButton.addEventListener('click', () => {
      const openDirectory = document.getElementById('showPartners');
      if (openDirectory) openDirectory.click();
    });
    rail.append(label, cards, directoryButton);
    header.append(rail);
    document.documentElement.classList.add('origin-ui-active');

    const cardsSource = typeof storefrontCards !== 'undefined' && Array.isArray(storefrontCards) ? storefrontCards : [];
    const deduped = removeDuplicateStorePartners(cardsSource);
    if (typeof storefrontCards !== 'undefined') storefrontCards = deduped;
    if (typeof renderPartnerCards === 'function') renderPartnerCards();

    const seen = new Set();
    const visible = deduped.filter(card => card.is_active && (card.platform_banner || card.kind === 'partnership'))
      .filter(card => {
        const key = partnershipKey(card);
        if (seen.has(key)) return false;
        seen.add(key);
        return true;
      });
    for (const card of visible) {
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
      if (safeHttpsUrl(card.image_path)) {
        const image = document.createElement('img');
        image.src = safeHttpsUrl(card.image_path);
        image.alt = '';
        image.loading = 'lazy';
        thumb.append(image);
      } else {
        thumb.textContent = card.platform_banner ? '★' : '✦';
        thumb.setAttribute('aria-hidden', 'true');
      }
      const details = document.createElement('span');
      details.className = 'sticky-partner-copy';
      const kind = document.createElement('span');
      kind.className = 'sticky-partner-kind';
      kind.textContent = card.platform_banner ? 'Oferta' : 'Parceiro';
      const title = document.createElement('strong');
      title.textContent = String(card.title || '');
      details.append(kind, title);
      item.append(thumb, details);
      cards.append(item);
    }
    if (visible.length) rail.classList.remove('hidden');
    directoryButton.hidden = !deduped.some(card => card.kind === 'partnership' && card.is_active);
    const oldCarousel = document.getElementById('partnerFeatureArea');
    if (oldCarousel) oldCarousel.classList.add('hidden');
    if (wordmark) wordmark.textContent = storeData.name;
  }

  let attempts = 0;
  const timer = window.setInterval(() => {
    attempts += 1;
    try {
      if (typeof store !== 'undefined' && store && store.id && document.title === store.name + ' — Cardápio') {
        renderOrigin();
        if (window.__multilojaOriginUiReady) window.clearInterval(timer);
      }
    } catch (error) {
      console.warn('Cabeçalho de origem não foi atualizado.', error);
    }
    if (attempts > 600) window.clearInterval(timer);
  }, 100);
})();
