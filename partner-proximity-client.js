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
    return { storeSlug: slug, originKey, invalidOrigin: !originValid, table: params.get('mesa') || null };
  }

  async function loadNearbyForStore(db, storeSlug, originKey, options) {
    const slug = String(storeSlug || '').trim().toLowerCase();
    const hasOrigin = originKey !== null && originKey !== undefined;
    const key = hasOrigin ? String(originKey).trim().toLowerCase() : '';
    if (!/^[a-z0-9](?:[a-z0-9-]{0,78}[a-z0-9])?$/.test(slug)) return { context: { storeSlug: '', originKey: null, invalidOrigin: false, table: null }, partners: [] };
    if (hasOrigin && !/^[a-z0-9][a-z0-9-]{0,49}$/.test(key)) return { context: { storeSlug: slug, originKey: null, invalidOrigin: true, table: null }, partners: [] };
    if (!db || typeof db.rpc !== 'function') throw new TypeError('A Supabase RPC client is required');
    const opts = options || {};
    const result = await db.rpc('get_qr_nearby_partners', {
      p_store_slug: slug,
      p_origin_key: key || null,
      p_radius_km: opts.radiusKm == null ? 25 : opts.radiusKm,
      p_limit: opts.limit == null ? 12 : opts.limit
    });
    if (result && result.error) throw result.error;
    return { context: { storeSlug: slug, originKey: key || null, table: null }, partners: Array.isArray(result && result.data) ? result.data : [] };
  }

  async function loadNearby(db, search, options) {
    const context = readQrContext(search);
    if (!context.storeSlug || context.invalidOrigin) return { context, partners: [] };
    const result = await loadNearbyForStore(db, context.storeSlug, context.originKey, options);
    return { context: Object.assign({}, context, result.context), partners: result.partners };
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

  const api = { readQrContext, loadNearby, loadNearbyForStore, catalogPath, externalDestination };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.PartnerProximityClient = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
