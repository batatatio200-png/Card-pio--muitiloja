/* Read-only WebView bridge adapter. Document-start only; native origin/path/terminal checks remain authoritative. */
(() => {
  'use strict';
  if (window.__TV_DEVICE_BRIDGE_ADAPTER__) return;
  const origin = 'https://tio-batata-cardapio.netlify.app';
  const page = new URL(window.location.href);
  const ids = page.searchParams.getAll('terminal');
  if (page.origin !== origin || page.pathname !== '/tv-screen.html' || ids.length !== 1 ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(ids[0]) ||
      !window.TvDevice || typeof window.TvDevice.postMessage !== 'function') return;

  const pending = new Map();
  window.addEventListener('message', event => {
    if (typeof event.data !== 'string' || event.data.length > 4096) return;
    let response;
    try { response = JSON.parse(event.data); } catch (_) { return; }
    if (typeof response.requestId !== 'string') return;
    const entry = pending.get(response.requestId);
    if (!entry) return;
    pending.delete(response.requestId);
    clearTimeout(entry.timer);
    entry.resolve(response);
  });

  function request(action, terminalId) {
    if (terminalId !== ids[0]) return Promise.reject(new Error('Terminal fora do contexto desta tela.'));
    const nonce = new Uint8Array(16);
    if (!window.crypto || typeof window.crypto.getRandomValues !== 'function') {
      return Promise.reject(new Error('Gerador seguro indisponível.'));
    }
    window.crypto.getRandomValues(nonce);
    const requestId = `tv-${Array.from(nonce, byte => byte.toString(16).padStart(2, '0')).join('')}`;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        pending.delete(requestId);
        reject(new Error('O armazenamento seguro da TV não respondeu.'));
      }, 5000);
      pending.set(requestId, { resolve, reject, timer });
      try {
        window.TvDevice.postMessage(JSON.stringify({ requestId, terminalId, action }));
      } catch (_) {
        clearTimeout(timer);
        pending.delete(requestId);
        reject(new Error('Não foi possível consultar o armazenamento seguro da TV.'));
      }
    });
  }

  const api = Object.freeze({
    async getDeviceSecret(terminalId) {
      const result = await request('getDeviceSecret', terminalId);
      if (result.ok !== true) throw new Error('Credencial segura indisponível.');
      if (result.provisioned !== true) return null;
      if (typeof result.secret !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(result.secret)) {
        throw new Error('Resposta de credencial inválida.');
      }
      return result.secret;
    },
    async revokeLocal(terminalId) {
      const result = await request('revoke', terminalId);
      if (result.ok !== true || result.serverRevocationRequested !== false) {
        throw new Error('Não foi possível confirmar a remoção local.');
      }
      return { localCredentialDeleted: result.localCredentialDeleted === true, serverRevocationRequested: false };
    }
  });

  Object.defineProperty(window, 'TV_DEVICE_CREDENTIALS', {
    value: api, configurable: false, enumerable: false, writable: false
  });
  Object.defineProperty(window, '__TV_DEVICE_BRIDGE_ADAPTER__', {
    value: true, configurable: false, enumerable: false, writable: false
  });
})();
