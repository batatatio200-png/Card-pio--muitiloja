/* DRAFT SOURCE ONLY — new secure TV client helper; not wired into production pages.
 * The 32-byte secret is persisted locally, never placed in URL/hash/QR/logs.
 * Pairing QR keeps using the existing one-use 5-minute authorization token.
 */
(() => {
  const KEY = 'tv-device-secret-v1';
  const enc = new TextEncoder();
  const hex = bytes => [...bytes].map(x => x.toString(16).padStart(2, '0')).join('');
  async function getOrCreateSecret(storage = localStorage) {
    let secret = storage.getItem(KEY);
    if (!secret) {
      const raw = crypto.getRandomValues(new Uint8Array(32));
      secret = btoa(String.fromCharCode(...raw)).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
      storage.setItem(KEY, secret);
    }
    if (!/^[A-Za-z0-9_-]{43}$/.test(secret)) throw new Error('Invalid local device secret; re-pair this TV.');
    return secret;
  }
  async function verifier(secret) {
    return hex(new Uint8Array(await crypto.subtle.digest('SHA-256', enc.encode(secret))));
  }
  async function requestPairing({pairRequestEndpoint, terminalName='TV / Totem'}) {
    const secret = await getOrCreateSecret();
    const response = await fetch(pairRequestEndpoint, {method:'POST',cache:'no-store',headers:{'content-type':'application/json'},body:JSON.stringify({terminal_name:terminalName,device_verifier_hash:await verifier(secret)})});
    if (!response.ok) throw new Error('Pairing could not be created.');
    const data = await response.json();
    if (!data?.terminal_id || !data?.token) throw new Error('Invalid pairing response.');
    return {terminal_id:data.terminal_id, pairing_token:data.token, expires_at:data.expires_at};
  }
  async function getContent({terminalId, tokenEndpoint, contentEndpoint}) {
    const secret = await getOrCreateSecret();
    const tokenResponse = await fetch(tokenEndpoint, {method:'POST',cache:'no-store',headers:{'content-type':'application/json'},body:JSON.stringify({terminal_id:terminalId,device_secret:secret})});
    if (!tokenResponse.ok) throw new Error('Device authorization denied.');
    const {access_token} = await tokenResponse.json();
    const response = await fetch(contentEndpoint, {method:'POST',cache:'no-store',headers:{'content-type':'application/json',authorization:`Bearer ${access_token}`},body:'{}'});
    if (!response.ok) throw new Error('TV content unavailable or access revoked.');
    return response.json();
  }
  window.TVDeviceAuth = Object.freeze({requestPairing,getContent});
})();
