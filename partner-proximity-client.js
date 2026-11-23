/* QR-origin client adapter. It never requests, reads, or stores visitor GPS. */
(function (root) {
  'use strict';

  function readQrContext(search) {
    const params = new URLSearchParams(search == null ? root.location.search : search);
    const rawSlug = String(params.get('loja') || '').trim().toLowerCase();
    const originProvided = params.has('origem');
    const rawOrigin = String(params.get('origem') || '').trim().toLowerCase();
    const slug = /^[a-z0-9](?:[a-z0-9-]{0,78}[a-z0-9])?$/.test(rawSlug) ? rawSlug : '';
    const originValid = !originProvided || /^[a-z0-9][a-z0-9-]{0,49}$/.test(rawOrigin);
    const originKey = originProvided && originValid ? rawOrigin : null;
    const rawTable = String(params.get('mesa') || '').trim();
    const table = /^[0-9]{1,3}$/.test(rawTable) ? rawTable : null;
    return { storeSlug: slug, originKey, invalidOrigin: !originValid, table };
  }

  async function loadNearbyForStore(db, storeSlug, originKey, options) {
    const slug = String(storeSlug || '').trim().toLowerCase();
    const hasOrigin = originKey !== null && originKey !== undefined;
    const key = hasOrigin ? String(originKey).trim().toLowerCase() : '';
    if (!/^[a-z0-9](?:[a-z0-9-]{0,78}[a-z0-9])?$/.test(slug)) return { context: { storeSlug: '', originKey: null, invalidOrigin: false, table: null }, partners: [] };
    if (hasOrigin && !/^[a-z0-9][a-z0-9-]{0,49}$/.test(key)) return { context: { storeSlug: slug, originKey: null, invalidOrigin: true, table: null }, partners: [] };
    // Fail closed: the nearby partner query is only meaningful for an explicit saved QR pin.
    if (!hasOrigin || !key) return { context: { storeSlug: slug, originKey: null, invalidOrigin: false, table: null }, partners: [] };
    if (!db || typeof db.rpc !== 'function') throw new TypeError('A Supabase RPC client is required');
    const opts = options || {};
    const result = await db.rpc('get_qr_nearby_partners', {
      p_store_slug: slug,
      p_origin_key: key || null,
      p_radius_km: opts.radiusKm == null ? 25 : opts.radiusKm,
      p_limit: opts.limit == null ? 12 : opts.limit
    });
    if (result && result.error) throw result.error;
    return { context: { storeSlug: slug, originKey: key || null }, partners: Array.isArray(result && result.data) ? result.data : [] };
  }

  async function loadNearby(db, search, options) {
    const context = readQrContext(search);
    if (!context.storeSlug || context.invalidOrigin) return { context, partners: [] };
    const result = await loadNearbyForStore(db, context.storeSlug, context.originKey, options);
    // The nearby RPC context contains only store/origin; keep the full QR context
    // (including mesa) from the URL as the authoritative client context.
    return { context, partners: result.partners };
  }

  function trackingPath(search, token) {
    const params = new URLSearchParams();
    params.set('token', String(token || ''));
    const source = new URLSearchParams(search == null ? root.location.search : search);
    const rawSlug = String(source.get('loja') || '').trim().toLowerCase();
    if (/^[a-z0-9](?:[a-z0-9-]{0,78}[a-z0-9])?$/.test(rawSlug)) params.set('loja', rawSlug);
    const table = String(source.get('mesa') || '').trim();
    if (/^[0-9]{1,3}$/.test(table)) params.set('mesa', table);
    if (source.has('origem')) {
      const origin = String(source.get('origem') || '').trim().toLowerCase();
      if (origin.length <= 200) params.set('origem', origin);
    }
    return 'track.html?' + params.toString();
  }

  function catalogPath(partner) {
    if (!partner || partner.partner_type !== 'hosted_store' || !/^[a-z0-9](?:[a-z0-9-]{0,78}[a-z0-9])?$/.test(String(partner.catalog_slug || ''))) return null;
    return '/web.html?loja=' + encodeURIComponent(partner.catalog_slug);
  }

  function externalDestination(partner) {
    if (!partner || partner.partner_type !== 'external' || !partner.destination_url) return null;
    try {
      const url = new URL(partner.destination_url);
      return url.protocol === 'https:' ? url.href : null;
    } catch (error) {
      return null;
    }
  }

  function renderNearbySection(anchor, partners, options) {
    if (!root.document) return null;
    const old = root.document.getElementById('qrNearbyPartners');
    if (old) old.remove();
    if (!anchor || !anchor.insertAdjacentElement || !Array.isArray(partners) || !partners.length) return null;
    const tracking = !!(options && options.tracking);
    const section = root.document.createElement('section');
    section.id = 'qrNearbyPartners';
    section.setAttribute('aria-labelledby', 'qrNearbyTitle');
    section.style.cssText = 'margin:20px 0;padding:15px;border:1px solid #493a27;border-radius:14px;background:#17130f;color:#fff';
    const heading = root.document.createElement('h2');
    heading.id = 'qrNearbyTitle';
    heading.textContent = 'Perto deste ponto';
    heading.style.cssText = 'margin:0 0 6px;color:#ffc247';
    const note = root.document.createElement('p');
    note.textContent = 'Parceiros aprovados próximos da localização salva para este link. Nenhuma localização do cliente é usada.';
    note.className = 'muted';
    const grid = root.document.createElement('div');
    grid.style.cssText = 'display:grid;grid-template-columns:repeat(auto-fit,minmax(' + (tracking ? '190px' : '220px') + ',1fr));gap:10px';
    section.append(heading, note, grid);
    for (const item of partners) {
      const card = root.document.createElement('article');
      card.style.cssText = 'padding:12px;border:1px solid #493a27;border-radius:10px;background:#100e0d;color:#fff';
      if (item.cover_url && /^https:\/\//i.test(item.cover_url)) {
        const image = root.document.createElement('img');
        image.src = item.cover_url; image.alt = ''; image.loading = 'lazy';
        image.style.cssText = 'width:100%;height:' + (tracking ? '120px' : '140px') + ';object-fit:cover;border-radius:8px';
        card.append(image);
      }
      if (item.partner_type === 'fixed_teaser') { grid.append(card); continue; }
      const name = root.document.createElement('h3'); name.textContent = item.name || 'Parceiro';
      name.style.cssText = 'margin:9px 0 4px;font-size:17px';
      const meta = root.document.createElement('p'); meta.className = 'muted';
      const distance = Number(item.distance_km);
      meta.textContent = [item.category, item.neighborhood, item.city, Number.isFinite(distance) ? distance.toFixed(1) + ' km' : ''].filter(Boolean).join(' • ');
      const description = root.document.createElement('p'); description.className = 'muted'; description.textContent = item.description || '';
      card.append(name, meta, description);
      const href = catalogPath(item) || externalDestination(item);
      if (href) {
        const link = root.document.createElement('a'); link.href = href; link.target = '_blank'; link.rel = 'noopener noreferrer';
        link.textContent = item.partner_type === 'hosted_store' ? 'Abrir cardápio' : 'Conhecer parceiro';
        link.style.cssText = 'display:inline-block;margin-top:6px;color:#ffc247;font-weight:800';
        card.append(link);
      }
      grid.append(card);
    }
    anchor.insertAdjacentElement('afterend', section);
    return section;
  }

  const api = { readQrContext, loadNearby, loadNearbyForStore, trackingPath, catalogPath, externalDestination, renderNearbySection };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.PartnerProximityClient = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
