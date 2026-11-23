/* Isolated synthetic partner-location logic for PR #69 preview/tests only. */
(function (root) {
  'use strict';

  const EARTH_RADIUS_KM = 6371.0088;

  function validCoordinates(point) {
    if (!point || typeof point !== 'object') return false;
    if (point.latitude === null || point.latitude === '' || point.longitude === null || point.longitude === '') return false;
    const lat = Number(point.latitude);
    const lng = Number(point.longitude);
    return Number.isFinite(lat) && Number.isFinite(lng) && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;
  }

  function resolvePartnerLocation(partner, stores) {
    if (!partner) return null;
    if (partner.partner_type === 'enrolled_store') {
      const store = (Array.isArray(stores) ? stores : []).find(item => item && item.id === partner.store_id);
      if (!store || !validCoordinates(store.location)) return null;
      return { coordinates: store.location, source: 'store', store_id: store.id };
    }
    if (partner.partner_type === 'external' && validCoordinates(partner.own_location)) {
      return { coordinates: partner.own_location, source: 'external_profile' };
    }
    return null;
  }

  function distanceKm(a, b) {
    if (!validCoordinates(a) || !validCoordinates(b)) return null;
    const rad = value => Number(value) * Math.PI / 180;
    const lat1 = rad(a.latitude), lat2 = rad(b.latitude);
    const deltaLat = lat2 - lat1;
    const deltaLng = rad(b.longitude) - rad(a.longitude);
    const h = Math.sin(deltaLat / 2) ** 2 + Math.cos(lat1) * Math.cos(lat2) * Math.sin(deltaLng / 2) ** 2;
    return 2 * EARTH_RADIUS_KM * Math.asin(Math.min(1, Math.sqrt(h)));
  }

  function rankPartners(partners, stores, visitorCoordinates) {
    if (!validCoordinates(visitorCoordinates)) return [];
    return (Array.isArray(partners) ? partners : [])
      .filter(partner => partner && partner.is_active === true && partner.approved === true)
      .map(partner => {
        const resolved = resolvePartnerLocation(partner, stores);
        if (!resolved) return null;
        const distance = distanceKm(visitorCoordinates, resolved.coordinates);
        if (!Number.isFinite(distance)) return null;
        return { partner, distance_km: distance, location_source: resolved.source };
      })
      .filter(Boolean)
      .sort((a, b) => a.distance_km - b.distance_km || String(a.partner.id).localeCompare(String(b.partner.id)));
  }

  function updateExternalLocation(partner, coordinates) {
    if (!partner || partner.partner_type !== 'external') return { ok: false, reason: 'store_location_is_inherited' };
    if (!validCoordinates(coordinates)) return { ok: false, reason: 'invalid_coordinates' };
    return { ok: true, partner: Object.assign({}, partner, { own_location: { latitude: Number(coordinates.latitude), longitude: Number(coordinates.longitude) } }) };
  }

  const api = { validCoordinates, resolvePartnerLocation, distanceKm, rankPartners, updateExternalLocation };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.PartnerLocationDemo = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
