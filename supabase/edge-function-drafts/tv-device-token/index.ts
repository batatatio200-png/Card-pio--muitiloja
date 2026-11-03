// DRAFT SOURCE ONLY — copy to supabase/functions only after review and deployment approval.
// POST { terminal_id, device_secret }; never accepts credentials in query or URL.
const corsOrigin = Deno.env.get('TV_DEVICE_ALLOWED_ORIGIN') ?? '';
const headers = (origin: string) => ({
  'Access-Control-Allow-Origin': origin === corsOrigin && corsOrigin ? corsOrigin : 'null',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type',
  'Vary': 'Origin', 'Cache-Control': 'no-store, private', 'Pragma': 'no-cache',
  'Content-Type': 'application/json',
});
const json = (status: number, body: unknown, origin: string) => new Response(JSON.stringify(body), { status, headers: headers(origin) });
const b64url = (b: Uint8Array) => btoa(String.fromCharCode(...b)).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
const enc = new TextEncoder();
async function sign(data: string, key: string) {
  const k = await crypto.subtle.importKey('raw', enc.encode(key), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return b64url(new Uint8Array(await crypto.subtle.sign('HMAC', k, enc.encode(data))));
}
Deno.serve(async req => {
  const origin = req.headers.get('origin') ?? '';
  if (req.method === 'OPTIONS') return new Response(null, {status:204, headers:headers(origin)});
  if (req.method !== 'POST' || origin !== corsOrigin || !corsOrigin) return json(403,{error:'forbidden'},origin);
  const declaredLength = Number(req.headers.get('content-length') || 0);
  if (declaredLength > 2048) return json(413,{error:'request_too_large'},origin);
  try {
    const {terminal_id,device_secret} = await req.json();
    // Trust only the platform-injected Cloudflare client IP. Never consume
    // caller-controlled forwarding headers: they can be spoofed to evade throttling.
    const clientIp = req.headers.get('cf-connecting-ip')?.trim();
    if (!clientIp || clientIp.length > 64 || /[^0-9a-fA-F:.]/.test(clientIp)) return json(503,{error:'unavailable'},origin);
    const rateDigest = new Uint8Array(await crypto.subtle.digest('SHA-256', enc.encode(clientIp)));
    const rateKey = [...rateDigest].map(x=>x.toString(16).padStart(2,'0')).join('');
    const windowCheck = await fetch(`${Deno.env.get('SUPABASE_URL')}/rest/v1/rpc/tv_device_auth_rate_limit`, {method:'POST',headers:{apikey:Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,authorization:`Bearer ${Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!}`,'content-type':'application/json'},body:JSON.stringify({p_rate_key:rateKey})});
    if (!windowCheck.ok || await windowCheck.json() !== true) return json(429,{error:'rate_limited'},origin); 
    if (typeof terminal_id !== 'string' || !/^[0-9a-f-]{36}$/i.test(terminal_id) || typeof device_secret !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(device_secret)) return json(401,{error:'unauthorized'},origin);
    const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', enc.encode(device_secret)));
    const verifier = [...digest].map(x=>x.toString(16).padStart(2,'0')).join('');
    const base = Deno.env.get('SUPABASE_URL')!, key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, signingKey = Deno.env.get('TV_DEVICE_JWT_SECRET')!;
    if (!base || !key || !signingKey || signingKey.length < 32) return json(503,{error:'unavailable'},origin);
    const r = await fetch(`${base}/rest/v1/rpc/tv_device_authenticate`, {method:'POST', headers:{apikey:key,authorization:`Bearer ${key}`,'content-type':'application/json'}, body:JSON.stringify({p_terminal_id:terminal_id,p_verifier_hash:verifier})});
    if (!r.ok) return json(503,{error:'unavailable'},origin);
    const device = await r.json(); if (!device?.terminal_id || !device?.store_id || device.terminal_id !== terminal_id || !/^[0-9a-f-]{36}$/i.test(device.terminal_id) || !/^[0-9a-f-]{36}$/i.test(device.store_id)) return json(401,{error:'unauthorized'},origin);
    const now = Math.floor(Date.now()/1000), payload = {iss:'tv-device',aud:'tv-content',sub:device.terminal_id,store:device.store_id,scope:['tv:content:read'],iat:now,exp:now+300,jti:crypto.randomUUID()};
    const head=b64url(enc.encode(JSON.stringify({alg:'HS256',typ:'JWT'}))), body=b64url(enc.encode(JSON.stringify(payload))), unsigned=`${head}.${body}`;
    return json(200,{access_token:`${unsigned}.${await sign(unsigned,signingKey)}`,token_type:'Bearer',expires_in:300,terminal_id:device.terminal_id,store_id:device.store_id},origin);
  } catch { return json(400,{error:'bad_request'},origin); }
});
