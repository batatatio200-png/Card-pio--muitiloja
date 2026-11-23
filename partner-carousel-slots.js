/* Invitation-only placeholders. Never invent real partner names, contacts, locations, or results. */
(function (root) {
  'use strict';
  const SLOTS = [
    { id: 'beleza', category: 'beleza', label: 'BARBEARIA & BELEZA', title: 'Imagine sua barbearia aqui', benefit: 'Um espaço no cardápio digital para apresentar a identidade visual e o link do seu próprio negócio.', colors: ['#26324d', '#9a4b31'], icon: '✂' },
    { id: 'hospedagem', category: 'hospedagem', label: 'HOSPEDAGEM', title: 'Imagine sua hospedagem aqui', benefit: 'Mostre seu espaço com uma imagem e as informações que você escolher.', colors: ['#164b4b', '#d2944c'], icon: '⌂' },
    { id: 'camping', category: 'camping', label: 'CAMPING', title: 'Imagine seu camping aqui', benefit: 'Apresente seu próprio lugar neste espaço demonstrativo para parceiros.', colors: ['#23452f', '#c47c40'], icon: '△' },
    { id: 'barraca', category: 'barraca', label: 'COMÉRCIO LOCAL', title: 'Imagine seu comércio aqui', benefit: 'Um convite para apresentar seu negócio com uma arte própria.', colors: ['#49322b', '#cc7539'], icon: '◇' },
    { id: 'lazer', category: 'lazer', label: 'LAZER & SERVIÇOS', title: 'Imagine seu serviço aqui', benefit: 'Use um criativo próprio para mostrar o que seu negócio oferece.', colors: ['#3b3150', '#bf6d69'], icon: '✦' }
  ];
  function norm(value) { return String(value || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim().toLowerCase(); }
  function eligibleFeatured(cards) {
    return (Array.isArray(cards) ? cards : []).filter(x => x && x.is_active && x.kind === 'partnership')
      .sort((a, b) => Number(a.sort_order || 0) - Number(b.sort_order || 0)).slice(0, 5);
  }
  function invitationSlots(storeSlug, nearbyPartners) {
    if (norm(storeSlug) !== 'tio-batata') return [];
    const real = Array.isArray(nearbyPartners) ? nearbyPartners.filter(p => p && (p.partner_type === 'hosted_store' || p.partner_type === 'external')) : [];
    const categories = new Set(real.map(p => norm(p.category)));
    return SLOTS.filter(slot => !categories.has(norm(slot.category)));
  }
  function illustration(slot) {
    const [a, b] = slot.colors;
    const xml = value => String(value).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/\"/g, '&quot;').replace(/'/g, '&apos;');
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 760 420"><defs><linearGradient id="g" x2="1" y2="1"><stop stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient><radialGradient id="r"><stop stop-color="#fff" stop-opacity=".24"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient></defs><rect width="760" height="420" fill="url(#g)"/><circle cx="600" cy="100" r="250" fill="url(#r)"/><path d="M0 350 Q190 240 380 350 T760 330 V420 H0Z" fill="#120f18" fill-opacity=".28"/><circle cx="590" cy="200" r="92" fill="#fff" fill-opacity=".12"/><text x="590" y="232" text-anchor="middle" font-size="92" fill="#fff" fill-opacity=".92">${xml(slot.icon)}</text><text x="45" y="90" font-family="Arial,sans-serif" font-size="18" font-weight="700" letter-spacing="4" fill="#fff" fill-opacity=".8">ESPAÇO DEMONSTRATIVO</text><text x="45" y="145" font-family="Arial,sans-serif" font-size="25" font-weight="800" fill="#fff">${xml(slot.label)}</text></svg>`;
    return 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
  }
  function render(anchor, storeSlug, nearbyPartners) {
    if (!root.document || !anchor || !anchor.insertAdjacentElement || norm(storeSlug) !== 'tio-batata') return null;
    const existing = root.document.getElementById('partnerInvitationSlots'); if (existing) existing.remove();
    const slots = invitationSlots(storeSlug, nearbyPartners);
    if (!slots.length) return null;
    const section = root.document.createElement('section'); section.id = 'partnerInvitationSlots'; section.className = 'partner-invitation-area';
    section.setAttribute('aria-labelledby', 'partnerInvitationTitle');
    const heading = root.document.createElement('div'); heading.className = 'section-title';
    const titleWrap = root.document.createElement('div');
    const eyebrow = root.document.createElement('span'); eyebrow.className = 'eyebrow'; eyebrow.textContent = 'ESPAÇOS DEMONSTRATIVOS';
    const title = root.document.createElement('h2'); title.id = 'partnerInvitationTitle'; title.textContent = 'Sua empresa pode aparecer aqui';
    titleWrap.append(eyebrow, title); heading.append(titleWrap);
    const note = root.document.createElement('p'); note.className = 'partner-invitation-note'; note.textContent = 'Convites ilustrativos — não são empresas ou anúncios reais. Cada exemplo é ocultado quando um parceiro ativo aprovado da mesma categoria é encontrado para este ponto.';
    const grid = root.document.createElement('div'); grid.className = 'partner-invitation-grid';
    slots.forEach(slot => {
      const card = root.document.createElement('article'); card.className = 'partner-invitation-card';
      const img = root.document.createElement('img'); img.className = 'partner-invitation-art'; img.src = illustration(slot); img.alt = 'Ilustração demonstrativa: ' + slot.label; img.loading = 'lazy';
      const body = root.document.createElement('div'); body.className = 'partner-invitation-copy';
      const badge = root.document.createElement('span'); badge.className = 'partner-invitation-badge'; badge.textContent = 'CONVITE • EXEMPLO';
      const h = root.document.createElement('h3'); h.textContent = slot.title;
      const p = root.document.createElement('p'); p.textContent = slot.benefit;
      const fine = root.document.createElement('small'); fine.textContent = 'Imagem ilustrativa, sem nome, contato ou localização de negócio real.';
      body.append(badge, h, p, fine); card.append(img, body); grid.append(card);
    });
    section.append(heading, note, grid); anchor.insertAdjacentElement('afterend', section); return section;
  }
  const api = { eligibleFeatured, invitationSlots, render, slots: SLOTS.map(({id,category,title}) => ({id,category,title})) };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.PartnerCarouselSlots = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
