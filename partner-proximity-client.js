/* QR-origin client adapter. It never requests, reads, or stores visitor GPS. */
(function (root) {
  'use strict';

  function readQrContext(search) {
    const params = new URLSearchParams(search == null ? root.location.search : search);
    const rawSlug = String(params.get('loja') || '').trim().toLowerCase();
    const rawOrigin = String(params.get('origem') || '').trim().toLowerCase();
    const slug = /^[a-z0-9](?:[a-z0-9-]{0,78}[a-z0-9])?$/.test(rawSlug) ? rawSlug : '';
    const originKey = /^[a-z0-9][a-z0-9-]{0,49}$/.test(rawOrigin) ? rawOrigin : null;
    return { storeSlug: slug, originKey, table: params.get('mesa') || null };
  }

  async function loadNearby(db, search, options) {
    const context = readQrContext(search);
    if (!context.storeSlug) return { context, partners: [] };
    if (!db || typeof db.rpc !== 'function') throw new TypeError('A Supabase RPC client is required');
    const opts = options || {};
    const result = await db.rpc('get_qr_nearby_partners', {
      p_store_slug: context.storeSlug,
      p_origin_key: context.originKey,
      p_radius_km: opts.radiusKm == null ? 25 : opts.radiusKm,
      p_limit: opts.limit == null ? 12 : opts.limit
    });
    if (result && result.error) throw result.error;
    return { context, partners: Array.isArray(result && result.data) ? result.data : [] };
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

  const api = { readQrContext, loadNearby, catalogPath, externalDestination };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.PartnerProximityClient = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
