/* Shared offer carousel for platform banners and this store's active partnerships. */
(function () {
  'use strict';

  function safeHttpsUrl(raw) {
    const value = String(raw || '').trim();
    if (!/^https:\/\//i.test(value)) return '';
    try { const url = new URL(value); return url.protocol === 'https:' ? url.href : ''; }
    catch (_) { return ''; }
  }

  function key(card) {
    const url = safeHttpsUrl(card.link_url);
    if (url) return 'url:' + url.toLowerCase();
    return 'title:' + String(card.title || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim().toLowerCase();
  }

  function uniqueActiveCards(cards) {
    const seen = new Set();
    return (Array.isArray(cards) ? cards : []).filter(card => {
      if (!card || card.is_active !== true || (!card.platform_banner && card.kind !== 'partnership')) return false;
      const id = key(card);
      if (!id || id === 'title:') return false;
      if (seen.has(id)) return false;
      seen.add(id);
      return true;
    });
  }

  function mount(rail, cards) {
    if (!rail) return;
    const items = uniqueActiveCards(cards);
    rail.replaceChildren();
    rail.classList.toggle('hidden', items.length === 0);
    if (!items.length) return;

    const label = document.createElement('span');
    label.className = 'sticky-partner-label';
    label.textContent = 'Ofertas e parceiros';
    const region = document.createElement('div');
    region.className = 'hero-carousel';
    region.setAttribute('role', 'region');
    region.setAttribute('aria-roledescription', 'carrossel');
    region.setAttribute('aria-label', 'Ofertas e parceiros desta loja');
    const slide = document.createElement('div');
    slide.className = 'hero-slide';
    slide.setAttribute('aria-live', 'off');
    const prev = document.createElement('button');
    prev.type = 'button'; prev.className = 'hero-arrow prev'; prev.textContent = '‹';
    prev.setAttribute('aria-label', 'Oferta anterior');
    const next = document.createElement('button');
    next.type = 'button'; next.className = 'hero-arrow next'; next.textContent = '›';
    next.setAttribute('aria-label', 'Próxima oferta');
    const count = document.createElement('span');
    count.className = 'hero-pagination'; count.setAttribute('aria-live', 'polite');
    const controls = document.createElement('div'); controls.className = 'hero-controls';
    controls.append(prev, next, count);
    region.append(slide, controls);
    rail.append(label, region);

    let index = 0;
    const reducedMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)');
    let timer = 0;
    let hovered = false;
    let focused = false;
    let manuallyChanged = false;

    function render() {
      const card = items[index];
      slide.replaceChildren();
      const href = safeHttpsUrl(card.link_url);
      const surface = href ? document.createElement('a') : document.createElement('div');
      surface.className = 'sticky-partner-card hero-card';
      if (href) {
        surface.href = href;
        surface.target = '_blank';
        surface.rel = 'noopener noreferrer';
        surface.setAttribute('aria-label', (card.platform_banner ? 'Oferta: ' : 'Parceiro: ') + String(card.title || '') + ' — abre em nova aba');
      }
      const imageUrl = safeHttpsUrl(card.image_path || card.image_url);
      if (imageUrl) {
        const image = document.createElement('img'); image.className = 'hero-image';
        image.src = imageUrl; image.alt = ''; image.loading = 'lazy';
        surface.append(image);
      }
      const shade = document.createElement('span'); shade.className = 'hero-shade'; shade.setAttribute('aria-hidden', 'true');
      const copy = document.createElement('span'); copy.className = 'sticky-partner-copy';
      const kind = document.createElement('span'); kind.className = 'sticky-partner-kind';
      kind.textContent = card.platform_banner ? 'Oferta' : 'Parceiro';
      const title = document.createElement('strong'); title.textContent = String(card.title || 'Conheça esta oferta');
      copy.append(kind, title);
      if (card.description) {
        const desc = document.createElement('span'); desc.className = 'hero-subtitle'; desc.textContent = String(card.description); copy.append(desc);
      }
      if (card.platform_banner && card.price_amount !== null && card.price_amount !== undefined && Number.isFinite(Number(card.price_amount)) && Number(card.price_amount) >= 0) {
        const price = document.createElement('span'); price.className = 'hero-price';
        price.textContent = new Intl.NumberFormat('pt-BR', { style: 'currency', currency: 'BRL' }).format(Number(card.price_amount));
        price.setAttribute('aria-label', 'Preço do banner: ' + price.textContent); copy.append(price);
      }
      surface.append(shade, copy);
      slide.append(surface);
      count.textContent = (index + 1) + ' / ' + items.length;
      slide.setAttribute('aria-live', manuallyChanged ? 'polite' : 'off');
      prev.hidden = next.hidden = items.length < 2;
    }
    function stop() { if (timer) window.clearInterval(timer); timer = 0; }
    function start() {
      stop();
      if (items.length > 1 && !(reducedMotion && reducedMotion.matches) && !hovered && !focused && !document.hidden) {
        timer = window.setInterval(() => { index = (index + 1) % items.length; manuallyChanged = false; render(); }, 6000);
      }
    }
    function move(delta) { index = (index + delta + items.length) % items.length; manuallyChanged = true; render(); start(); }
    prev.addEventListener('click', () => move(-1));
    next.addEventListener('click', () => move(1));
    region.addEventListener('mouseenter', () => { hovered = true; stop(); });
    region.addEventListener('mouseleave', () => { hovered = false; start(); });
    region.addEventListener('focusin', () => { focused = true; stop(); });
    region.addEventListener('focusout', event => { if (!region.contains(event.relatedTarget)) { focused = false; start(); } });
    document.addEventListener('visibilitychange', start);
    if (reducedMotion && reducedMotion.addEventListener) reducedMotion.addEventListener('change', start);
    render(); start();
  }

  window.OfferCarousel = { mount, uniqueActiveCards, safeHttpsUrl };
})();
