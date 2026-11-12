// DRAFT ONLY. Caller JWT is verified by Auth; SQL RPC independently enforces store-admin authorization.
// CORS only controls browser access and is not an authorization mechanism.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.49.1';
import { jsonResponse, originPolicy, preflightResponse } from './cors.ts';
const hex = (bytes: Uint8Array) => [...bytes].map(x => x.toString(16).padStart(2, '0')).join('');
Deno.serve(async req => {
  const allowedOrigins = Deno.env.get('TRADE_INVITE_ALLOWED_ORIGINS');
  const origin = req.headers.get('origin');
  const policy = originPolicy(origin, allowedOrigins);
  if (policy.status === 503) return jsonResponse({ error: 'server_not_configured' }, 503, policy);
  if (policy.status === 403) return jsonResponse({ error: 'origin_not_allowed' }, 403, policy);
  if (req.method === 'OPTIONS') return preflightResponse(origin, policy);
  if (req.method !== 'POST') return jsonResponse({ error: 'method_not_allowed' }, 405, policy);
  const auth = req.headers.get('authorization');
  if (!auth?.startsWith('Bearer ')) return jsonResponse({ error: 'unauthorized' }, 401, policy);
  try {
    const url = Deno.env.get('SUPABASE_URL'), key = Deno.env.get('SUPABASE_ANON_KEY'), portalBase = Deno.env.get('TRADE_PORTAL_PUBLIC_URL');
    if (!url || !key || !portalBase || !portalBase.startsWith('https://')) return jsonResponse({ error: 'server_not_configured' }, 503, policy);
    const db = createClient(url, key, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
    const { data: { user }, error: userError } = await db.auth.getUser();
    if (userError || !user) return jsonResponse({ error: 'unauthorized' }, 401, policy);
    const body = await req.json();
    const storeId = String(body.store_id ?? ''), email = String(body.email ?? '').trim(), name = String(body.display_name ?? '').trim(), type = String(body.customer_type ?? '');
    if (!/^[0-9a-f-]{36}$/i.test(storeId) || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254 || name.length < 1 || name.length > 160 || !['pf','cnpj'].includes(type)) return jsonResponse({ error: 'invalid_request' }, 400, policy);
    const raw = new Uint8Array(32); crypto.getRandomValues(raw);
    const token = btoa(String.fromCharCode(...raw)).replaceAll('+','-').replaceAll('/','_').replace(/=+$/,'');
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(token));
    const expires = new Date(Date.now() + 7 * 86400000).toISOString();
    const { data, error } = await db.rpc('trade_invite_create', { p_store_id: storeId, p_recipient_email: email, p_customer_type: type, p_display_name: name, p_token_hash: hex(new Uint8Array(digest)), p_expires_at: expires });
    if (error || !data) return jsonResponse({ error: 'invite_not_created' }, 403, policy);
    // Token is returned only in the intended authenticated admin response, never logged.
    return jsonResponse({ invite_id: data, invite_url: `${portalBase.replace(/\/$/, '')}/trade-portal.html?invite=${encodeURIComponent(token)}`, expires_at: expires }, 200, policy);
  } catch {
    // Do not log request bodies, auth headers, or bearer invitation tokens.
    return jsonResponse({ error: 'invalid_request' }, 400, policy);
  }
});
