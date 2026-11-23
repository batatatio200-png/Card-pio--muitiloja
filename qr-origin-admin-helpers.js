/* Shared, side-effect-free helpers for the store QR-origin admin form. */
(function (root) {
  'use strict';
  const ORIGIN_KEY = /^[a-z0-9][a-z0-9-]{0,49}$/;

  function parseCoordinates(latitudeText, longitudeText) {
    const latText = String(latitudeText == null ? '' : latitudeText).trim();
    const lngText = String(longitudeText == null ? '' : longitudeText).trim();
    if (!latText && !lngText) return { ok: true, latitude: null, longitude: null };
    if (!latText || !lngText) return { ok: false, error: 'Informe latitude e longitude válidas ou deixe as duas vazias.' };
    const latitude = Number(latText), longitude = Number(lngText);
    if (!Number.isFinite(latitude) || latitude < -90 || latitude > 90 || !Number.isFinite(longitude) || longitude < -180 || longitude > 180) {
      return { ok: false, error: 'Informe latitude e longitude válidas ou deixe as duas vazias.' };
    }
    return { ok: true, latitude, longitude };
  }

  function validateOrigin(keyText, labelText, latitudeText, longitudeText) {
    const key = String(keyText == null ? '' : keyText).trim().toLowerCase();
    const label = String(labelText == null ? '' : labelText).trim();
    if (!ORIGIN_KEY.test(key)) return { ok: false, error: 'Confira a chave, o nome e o par de coordenadas (ou deixe ambas vazias).' };
    if (!label || label.length > 80) return { ok: false, error: 'Confira a chave, o nome e o par de coordenadas (ou deixe ambas vazias).' };
    const coordinates = parseCoordinates(latitudeText, longitudeText);
    if (!coordinates.ok) return { ok: false, error: 'Confira a chave, o nome e o par de coordenadas (ou deixe ambas vazias).' };
    return { ok: true, key, label, latitude: coordinates.latitude, longitude: coordinates.longitude };
  }

  function tableUrlWithOrigin(baseUrl, originKey) {
    const url = new URL(baseUrl, root.location && root.location.origin ? root.location.origin : 'https://example.test');
    const key = String(originKey == null ? '' : originKey).trim().toLowerCase();
    if (ORIGIN_KEY.test(key)) url.searchParams.set('origem', key);
    else url.searchParams.delete('origem');
    return url.href;
  }

  const api = { parseCoordinates, validateOrigin, tableUrlWithOrigin };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.QrOriginAdminHelpers = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
