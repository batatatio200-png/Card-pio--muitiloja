/* DRAFT SOURCE ONLY — secure TV client helper; requires the Android Keystore bridge.
 * Never falls back to localStorage/sessionStorage, and never puts secrets in URLs.
 */
(() => {
  'use strict';
  const enc = new TextEncoder();
  const hex = bytes => [...bytes].map(x => x.toString(16).padStart(2, '0')).join('');
  const bridge = () => {
    const b = window.TV_DEVICE_CREDENTIALS;
    if (!b || typeof b.getDeviceSecret !== 'function' || typeof b.storeDeviceSecret !== 'function') {
      throw new Error('Armazenamento seguro da TV indisponível; pareamento bloqueado.');
    }
    return b;
  };
  function httpsEndpoint(value) {
    const u = new URL(value, location.href);
    if (u.protocol !== 'https:' || u.username || u.password || u.search || u.hash) throw new Error('Endpoint seguro inválido.');
    return u.href;
  }
  async function createSecret() {
    const raw = crypto.getRandomValues(new Uint8Array(32));
    return btoa(String.fromCharCode(...raw)).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
  }
  async function verifier(secret) {
    return hex(new Uint8Array(await crypto.subtle.digest('SHA-256', enc.encode(secret))));
  }
  async function requestPairing({pairRequestEndpoint, terminalName='TV / Totem'}) {
    const endpoint = httpsEndpoint(pairRequestEndpoint);
    const b = bridge();
    // Create verifier-bound pending pairing first; persist secret securely as soon as terminal ID arrives.
    const secret = await createSecret();
    const response = await fetch(endpoint, {method:'POST', cache:'no-store', credentials:'omit', headers:{'content-type':'application/json'}, body:JSON.stringify({terminal_name:String(terminalName).slice(0,80), device_verifier_hash:await verifier(secret)})});
    if (!response.ok) throw new Error('Não foi possível iniciar o pareamento seguro.');
    const data = await response.json();
    if (typeof data?.terminal_id !== 'string' || typeof data?.token !== 'string' || !/^[0-9a-f-]{36}$/i.test(data.terminal_id)) throw new Error('Resposta de pareamento inválida.');
    // Native implementation must encrypt under a non-exportable Android Keystore key and reject untrusted origins.
    await b.storeDeviceSecret(data.terminal_id, secret);
    secret.replace?.(/./g, '\0');
    return {terminal_id:data.terminal_id, pairing_token:data.token, expires_at:data.expires_at};
  }
  async function getContent({terminalId, tokenEndpoint, contentEndpoint}) {
    const b = bridge(), id = String(terminalId);
    if (!/^[0-9a-f-]{36}$/i.test(id)) throw new Error('Terminal inválido.');
    const secret = await b.getDeviceSecret(id);
    if (typeof secret !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(secret)) throw new Error('Segredo seguro não disponível; novo pareamento necessário.');
    const tokenUrl = httpsEndpoint(tokenEndpoint), contentUrl = httpsEndpoint(contentEndpoint);
    if (new URL(tokenUrl).origin !== new URL(contentUrl).origin) throw new Error('APIs de autenticação divergentes.');
    const tokenResponse = await fetch(tokenUrl, {method:'POST',cache:'no-store',credentials:'omit',headers:{'content-type':'application/json'},body:JSON.stringify({terminal_id:id,device_secret:secret})});
    if (!tokenResponse.ok) throw new Error('Autorização do aparelho negada.');
    const {access_token} = await tokenResponse.json();
    if (typeof access_token !== 'string' || access_token.length < 20) throw new Error('Sessão inválida.');
    const response = await fetch(contentUrl, {method:'POST',cache:'no-store',credentials:'omit',headers:{'content-type':'application/json',authorization:`Bearer ${access_token}`},body:JSON.stringify({terminal_id:id})});
    if (!response.ok) throw new Error('Conteúdo indisponível ou acesso revogado.');
    return response.json();
  }
  window.TVDeviceAuth = Object.freeze({requestPairing,getContent});
})();
