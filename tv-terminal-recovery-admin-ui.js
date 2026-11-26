(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.TvTerminalRecoveryAdmin = api;
})(typeof window !== 'undefined' ? window : null, function () {
  'use strict';

  const ENDPOINT_PATH = '/functions/v1/tv-terminal-recovery-admin-approve';
  const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

  function canApproveRole(role) {
    return role === 'owner' || role === 'admin';
  }

  function isValidDisplayCode(value) {
    return typeof value === 'string' && /^\d{10}$/.test(value);
  }

  function eligibleTerminals(rows) {
    if (!Array.isArray(rows)) return [];
    return rows
      .filter(row => row && row.is_active === true && Boolean(row.paired_at) && UUID_PATTERN.test(String(row.id || '')))
      .map(row => ({ id: String(row.id), terminal_name: String(row.terminal_name || 'TV / Totem') }));
  }

  async function approve(options) {
    const {
      supabaseUrl, publishableKey, accessToken, role, terminalId, allowedTerminalIds,
      currentStoreId, loadedStoreId, displayCode, physicalTvConfirmed, fetchImpl
    } = options || {};

    if (!canApproveRole(role)) throw new Error('not_authorized');
    if (!currentStoreId || currentStoreId !== loadedStoreId) throw new Error('stale_store_scope');
    if (!UUID_PATTERN.test(String(terminalId || '')) || !Array.isArray(allowedTerminalIds) ||
        !allowedTerminalIds.map(String).includes(String(terminalId))) throw new Error('terminal_not_in_scope');
    if (!isValidDisplayCode(displayCode)) throw new Error('invalid_code');
    if (physicalTvConfirmed !== true) throw new Error('physical_tv_not_confirmed');
    if (typeof accessToken !== 'string' || !accessToken || typeof supabaseUrl !== 'string' || !supabaseUrl) {
      throw new Error('missing_authenticated_session');
    }
    if (typeof fetchImpl !== 'function') throw new Error('request_unavailable');

    const baseUrl = supabaseUrl.replace(/\/+$/, '');
    const response = await fetchImpl(baseUrl + ENDPOINT_PATH, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'apikey': publishableKey,
        'Authorization': 'Bearer ' + accessToken
      },
      body: JSON.stringify({ terminal_id: String(terminalId), display_code: displayCode })
    });
    let payload;
    try {
      payload = await response.json();
    } catch (_) {
      throw new Error('generic_request_failure');
    }
    if (!response.ok || !payload || typeof payload.approved !== 'boolean') {
      throw new Error('generic_request_failure');
    }
    return { approved: payload.approved };
  }

  return { canApproveRole, isValidDisplayCode, eligibleTerminals, approve, ENDPOINT_PATH };
});
