/* Invitation-only premium placements for Tio Batata. No nearby demo partners are rendered. */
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

  function render(anchor) {
    targetStoreEnabled = true;
    if (!root.document) return null;
    const existing = root.document.getElementById('partnerInvitationSlots');
    if (existing) existing.remove();
    return null;
  }

  if (root.document && typeof root.MutationObserver === 'function') {
    const box = root.document.getElementById('partnerCarousel');
    if (box) new root.MutationObserver(decorateFeaturedCarousel).observe(box, { childList: true, subtree: true });
  }
  const api = { eligibleFeatured, render, setOccupiedSlots, isOccupancyKnown: () => occupancyKnown, featured: FEATURED.map(x => ({ slot_key: x.slot_key, position: x.position, title: x.title })) };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.PartnerCarouselSlots = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
