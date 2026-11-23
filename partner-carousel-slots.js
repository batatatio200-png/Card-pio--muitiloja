/* Invitation-only placements for Tio Batata. No inventory, pricing or partner data is created here. */
(function (root) {
  'use strict';
  let targetStoreEnabled = false;
  let occupancyKnown = false;
  let occupiedSlotKeys = new Set();
  const FEATURED = Array.from({ length: 5 }, (_, i) => ({
    slot_key: `home-featured-${i + 1}`,
    position: i + 1,
    title: `Espaço demonstrativo — destaque ${i + 1}`,
    description: 'Este espaço pode receber um anúncio aprovado para a tela inicial.'
  }));
  const SLOTS = [
    { id: 'beleza', category: 'beleza', label: 'BARBEARIA & BELEZA', title: 'Imagine sua barbearia aqui', benefit: 'Um espaço no cardápio digital para apresentar a identidade visual e o link do seu próprio negócio.', colors: ['#26324d', '#9a4b31'], icon: '✂' },
    { id: 'hospedagem', category: 'hospedagem', label: 'HOSPEDAGEM', title: 'Imagine sua hospedagem aqui', benefit: 'Mostre seu espaço com uma imagem e as informações que você escolher.', colors: ['#164b4b', '#d2944c'], icon: '⌂' },
    { id: 'camping', category: 'camping', label: 'CAMPING', title: 'Imagine seu camping aqui', benefit: 'Apresente seu próprio lugar neste espaço demonstrativo para parceiros.', colors: ['#23452f', '#c47c40'], icon: '△' },
    { id: 'barraca', category: 'barraca', label: 'COMÉRCIO LOCAL', title: 'Imagine seu comércio aqui', benefit: 'Um convite para apresentar seu negócio com uma arte própria.', colors: ['#49322b', '#cc7539'], icon: '◇' },
    { id: 'lazer', category: 'lazer', label: 'LAZER & SERVIÇOS', title: 'Imagine seu serviço aqui', benefit: 'Use um criativo próprio para mostrar o que seu negócio oferece.', colors: ['#3b3150', '#bf6d69'], icon: '✦' }
  ];
  function norm(value) { return String(value || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim().toLowerCase(); }
  function paidSlotKey(card) {
    if (!card || !card.paid_placement) return null;
    if (FEATURED.some(x => x.slot_key === card.slot_key)) return card.slot_key;
    const id = String(card.id || '').match(/^paid-(home-featured-[1-5])$/);
    return id ? id[1] : null;
  }
  function invitationCard(slot, availabilityUnknown = false) {
    return {
      id: `invite-${slot.slot_key}`, kind: 'partnership', is_active: true, paid_placement: false, availability_unknown: availabilityUnknown,
      application_slot_key: slot.slot_key, application_title: slot.title,
      title: slot.title, description: slot.description, image_path: null, video_url: null, link_url: null,
      display_seconds: 15, advance_on_video_end: false, sort_order: 0
    };
  }
  function setOccupiedSlots(value) {
    let rows = value;
    if (typeof rows === 'string') { try { rows = JSON.parse(rows || '[]'); } catch (_) { rows = null; } }
    occupancyKnown = Array.isArray(rows);
    occupiedSlotKeys = new Set(occupancyKnown ? rows.filter(key => FEATURED.some(slot => slot.slot_key === key) || key === 'nearby-highlight') : []);
    return occupancyKnown;
  }
  function eligibleFeatured(cards) {
    const active = (Array.isArray(cards) ? cards : []).filter(x => x && x.is_active && x.kind === 'partnership');
    if (!targetStoreEnabled) return active.sort((a, b) => Number(a.sort_order || 0) - Number(b.sort_order || 0)).slice(0, 5);
    const paid = new Map(active.map(x => [paidSlotKey(x), x]).filter(([key]) => !!key));
    const regular = active.filter(x => !x.paid_placement).sort((a, b) => Number(a.sort_order || 0) - Number(b.sort_order || 0)).slice(0, 5);
    if (!occupancyKnown) return [...regular, ...FEATURED.map(slot => paid.get(slot.slot_key) || invitationCard(slot, true))];
    const placements = FEATURED.map(slot => paid.get(slot.slot_key) || (occupiedSlotKeys.has(slot.slot_key) ? null : invitationCard(slot))).filter(Boolean);
    return [...regular, ...placements];
  }
  function invitationSlots(storeSlug, nearbyPartners) {
    if (norm(storeSlug) !== 'tio-batata') return [];
    if (!occupancyKnown) return SLOTS;
    const real = Array.isArray(nearbyPartners) ? nearbyPartners.filter(p => p && (p.partner_type === 'hosted_store' || p.partner_type === 'external')) : [];
    // The production inventory has one unique nearby-highlight slot, not one slot per category.
    // A published paid nearby placement suppresses all nearby invitation cards.
    if (occupiedSlotKeys.has('nearby-highlight') || real.some(p => p.slot_key === 'nearby-highlight' || p.paid_placement === true)) return [];
    const categories = new Set(real.map(p => norm(p.category)));
    return SLOTS.filter(slot => !categories.has(norm(slot.category)));
  }
  function illustration(slot) {
    const [a, b] = slot.colors;
    const xml = value => String(value).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/\"/g, '&quot;').replace(/'/g, '&apos;');
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 760 420"><defs><linearGradient id="g" x2="1" y2="1"><stop stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient><radialGradient id="r"><stop stop-color="#fff" stop-opacity=".24"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient></defs><rect width="760" height="420" fill="url(#g)"/><circle cx="600" cy="100" r="250" fill="url(#r)"/><path d="M0 350 Q190 240 380 350 T760 330 V420 H0Z" fill="#120f18" fill-opacity=".28"/><circle cx="590" cy="200" r="92" fill="#fff" fill-opacity=".12"/><text x="590" y="232" text-anchor="middle" font-size="92" fill="#fff" fill-opacity=".92">${xml(slot.icon)}</text><text x="45" y="90" font-family="Arial,sans-serif" font-size="18" font-weight="700" letter-spacing="4" fill="#fff" fill-opacity=".8">ESPAÇO DEMONSTRATIVO</text><text x="45" y="145" font-family="Arial,sans-serif" font-size="25" font-weight="800" fill="#fff">${xml(slot.label)}</text></svg>`;
    return 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
  }
  function addCta(parent, slotKey, category, label, unavailable = false) {
    const button = root.document.createElement('button');
    button.type = 'button'; button.className = 'secondary-cta partner-slot-cta'; button.textContent = unavailable ? 'Disponibilidade indisponível' : 'Anuncie aqui';
    button.dataset.adSlotKey = slotKey;
    button.dataset.adCategory = category || '';
    button.dataset.adPlacementLabel = label || slotKey;
    if (unavailable) button.dataset.adUnavailable = 'true';
    button.setAttribute('aria-label', unavailable ? `Disponibilidade indisponível — ${label || slotKey}` : `Anuncie aqui — ${label || slotKey}`);
    button.style.cssText = 'margin-top:12px;min-height:42px';
    parent.append(button);
  }
  function decorateFeaturedCarousel() {
    if (!root.document) return;
    const box = root.document.getElementById('partnerCarousel');
    if (!box) return;
    const slides = box.querySelectorAll('.partner-feature-slide');
    slides.forEach(slide => {
      if (slide.querySelector('.partner-slot-cta')) return;
      const heading = slide.querySelector('.promo-copy h3');
      const match = heading && heading.textContent.match(/destaque\s+([1-5])$/i);
      if (!match || !heading.textContent.toLowerCase().startsWith('espaço demonstrativo')) return;
      const copy = slide.querySelector('.promo-copy');
      if (copy) addCta(copy, `home-featured-${match[1]}`, '', `destaque da tela inicial ${match[1]}`, !occupancyKnown);
    });
  }
  function render(anchor, storeSlug, nearbyPartners) {
    if (!root.document || !anchor || !anchor.insertAdjacentElement || norm(storeSlug) !== 'tio-batata') return null;
    targetStoreEnabled = true;
    const existing = root.document.getElementById('partnerInvitationSlots'); if (existing) existing.remove();
    const slots = invitationSlots(storeSlug, nearbyPartners);
    const unavailable = !occupancyKnown;
    if (!slots.length) return null;
    const section = root.document.createElement('section'); section.id = 'partnerInvitationSlots'; section.className = 'partner-invitation-area';
    section.setAttribute('aria-labelledby', 'partnerInvitationTitle');
    const heading = root.document.createElement('div'); heading.className = 'section-title';
    const titleWrap = root.document.createElement('div');
    const eyebrow = root.document.createElement('span'); eyebrow.className = 'eyebrow'; eyebrow.textContent = 'ESPAÇOS DEMONSTRATIVOS';
    const title = root.document.createElement('h2'); title.id = 'partnerInvitationTitle'; title.textContent = 'Sua empresa pode aparecer aqui';
    titleWrap.append(eyebrow, title); heading.append(titleWrap);
    const note = root.document.createElement('p'); note.className = 'partner-invitation-note'; note.textContent = unavailable ? 'Convites ilustrativos — não são empresas ou anúncios reais. A consulta de disponibilidade falhou; os botões abaixo apenas informam que não é possível enviar uma proposta agora.' : 'Convites ilustrativos — não são empresas ou anúncios reais. A posição anunciada só será confirmada após consulta à disponibilidade e aprovação.';
    const grid = root.document.createElement('div'); grid.className = 'partner-invitation-grid';
    slots.forEach((slot, index) => {
      const card = root.document.createElement('article'); card.className = 'partner-invitation-card';
      const img = root.document.createElement('img'); img.className = 'partner-invitation-art'; img.src = illustration(slot); img.alt = 'Ilustração demonstrativa: ' + slot.label; img.loading = 'lazy';
      const body = root.document.createElement('div'); body.className = 'partner-invitation-copy';
      const badge = root.document.createElement('span'); badge.className = 'partner-invitation-badge'; badge.textContent = 'CONVITE • EXEMPLO';
      const h = root.document.createElement('h3'); h.textContent = slot.title;
      const p = root.document.createElement('p'); p.textContent = slot.benefit;
      const fine = root.document.createElement('small'); fine.textContent = 'Imagem ilustrativa, sem nome, contato ou localização de negócio real.';
      body.append(badge, h, p, fine);
      // These cards share the single Master inventory key nearby-highlight. Category is context only,
      // never a second slot or a price; the server's locked approval is the occupancy authority.
      addCta(body, 'nearby-highlight', slot.category, 'parceiros próximos', unavailable);
      const single = root.document.createElement('small'); single.className = 'partner-invitation-single-slot-note'; single.textContent = 'Todos estes convites usam a mesma posição única de parceiros próximos. Se ela estiver ocupada ou indisponível, nenhuma proposta será enviada.'; body.append(single);
      card.append(img, body); grid.append(card);
    });
    section.append(heading, note, grid); anchor.insertAdjacentElement('afterend', section); return section;
  }
  if (root.document && typeof root.MutationObserver === 'function') {
    const box = root.document.getElementById('partnerCarousel');
    if (box) new root.MutationObserver(decorateFeaturedCarousel).observe(box, { childList: true, subtree: true });
  }
  const api = { eligibleFeatured, invitationSlots, render, setOccupiedSlots, isOccupancyKnown: () => occupancyKnown, slots: SLOTS.map(({id,category,title}) => ({id,category,title})), featured: FEATURED.map(x => ({slot_key:x.slot_key,position:x.position,title:x.title})) };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.PartnerCarouselSlots = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
