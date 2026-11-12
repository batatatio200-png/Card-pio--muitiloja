// DRAFT ONLY. Uses the publishable/anon key plus caller JWT.
// SQL RPC independently enforces store-admin authorization.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.49.1';
const cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type', 'access-control-allow-methods': 'POST, OPTIONS' };
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'content-type': 'application/json' } });
const hex = (bytes: Uint8Array) => [...bytes].map(x => x.toString(16).padStart(2, '0')).join('');
Deno.serve(async req => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return reply({ error: 'method_not_allowed' }, 405);
  const auth = req.headers.get('authorization');
  if (!auth?.startsWith('Bearer ')) return reply({ error: 'unauthorized' }, 401);
  try {
    const url = Deno.env.get('SUPABASE_URL')!, key = Deno.env.get('SUPABASE_ANON_KEY')!, portalBase = Deno.env.get('TRADE_PORTAL_PUBLIC_URL');
    if (!url || !key || !portalBase || !portalBase.startsWith('https://')) return reply({ error: 'server_not_configured' }, 503);
    const db = createClient(url, key, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
    const { data: { user }, error: userError } = await db.auth.getUser();
    if (userError || !user) return reply({ error: 'unauthorized' }, 401);
    const body = await req.json();
    const storeId = String(body.store_id ?? ''), email = String(body.email ?? '').trim(), name = String(body.display_name ?? '').trim(), type = String(body.customer_type ?? '');
    if (!/^[0-9a-f-]{36}$/i.test(storeId) || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254 || name.length < 1 || name.length > 160 || !['pf','cnpj'].includes(type)) return reply({ error: 'invalid_request' }, 400);
    const raw = new Uint8Array(32); crypto.getRandomValues(raw);
    const token = btoa(String.fromCharCode(...raw)).replaceAll('+','-').replaceAll('/','_').replace(/=+$/,'');
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(token));
    const expires = new Date(Date.now() + 7 * 86400000).toISOString();
    const { data, error } = await db.rpc('trade_invite_create', { p_store_id: storeId, p_recipient_email: email, p_customer_type: type, p_display_name: name, p_token_hash: hex(new Uint8Array(digest)), p_expires_at: expires });
    if (error || !data) return reply({ error: 'invite_not_created' }, 403);
    // Caller is authenticated, but link remains a bearer secret. Admin must deliver
    // it only to the invited address. No mail provider or service-role operation.
    return reply({ invite_id: data, invite_url: `${portalBase.replace(/\/$/, '')}/trade-portal.html?invite=${encodeURIComponent(token)}`, expires_at: expires });
  } catch { return reply({ error: 'invalid_request' }, 400); }
});
