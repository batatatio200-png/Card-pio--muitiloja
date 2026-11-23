// Supabase Edge Function: authenticated subscriptions + secret-only outbox worker.
// Required secrets: PUSH_VAPID_PUBLIC_KEY, PUSH_VAPID_PRIVATE_KEY,
// PUSH_SUBSCRIPTION_ENCRYPTION_KEY (64 hex chars), PUSH_DISPATCH_SECRET.
import { createClient } from 'npm:@supabase/supabase-js@2';
import webpush from 'npm:web-push@3.6.7';

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type', 'Access-Control-Allow-Methods': 'GET, POST, DELETE, OPTIONS' };
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
const b64 = (a: Uint8Array) => btoa(String.fromCharCode(...a));
const unb64 = (s: string) => Uint8Array.from(atob(s), c => c.charCodeAt(0));
const hexBytes = (s: string) => Uint8Array.from(s.match(/.{2}/g) || [], b => parseInt(b, 16));
const enc = new TextEncoder();
const endpointAllowed = (raw: string) => {
  try {
    const u = new URL(raw);
    return u.protocol === 'https:' && !u.username && !u.password && [
      'fcm.googleapis.com', 'updates.push.services.mozilla.com', 'push.services.mozilla.com', 'web.push.apple.com'
    ].includes(u.hostname.toLowerCase());
  } catch { return false; }
};
const digest = async (value: string) => [...new Uint8Array(await crypto.subtle.digest('SHA-256', enc.encode(value)))].map(x => x.toString(16).padStart(2, '0')).join('');
const constantTimeEqual = async (a: string, b: string) => {
  const [x, y] = await Promise.all([digest(a), digest(b)]);
  let d = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) d |= (x.charCodeAt(i) || 0) ^ (y.charCodeAt(i) || 0);
  return d === 0;
};
const service = () => createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false, autoRefreshToken: false } });
const failDb = (error: any, label: string) => { if (error) throw new Error(label); };
async function requireLease(db: any, event: any) {
  const { data, error } = await db.rpc('push_outbox_lease_is_current', { p_event_id: event.id, p_lease_token: event.lease_token });
  failDb(error, 'lease_check_failed');
  return data === true;
}
async function checkedUpdate(query: any, label: string) { const { error } = await query; failDb(error, label); }
async function encryptSubscription(value: unknown) {
  const keyHex = Deno.env.get('PUSH_SUBSCRIPTION_ENCRYPTION_KEY') || '';
  if (!/^[a-f0-9]{64}$/i.test(keyHex)) throw new Error('server_config');
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const key = await crypto.subtle.importKey('raw', hexBytes(keyHex), 'AES-GCM', false, ['encrypt']);
  const cipher = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, enc.encode(JSON.stringify(value)));
  return { cipher: b64(new Uint8Array(cipher)), iv: b64(iv) };
}
async function decryptSubscription(row: any) {
  const keyHex = Deno.env.get('PUSH_SUBSCRIPTION_ENCRYPTION_KEY') || '';
  if (!/^[a-f0-9]{64}$/i.test(keyHex)) throw new Error('server_config');
  const key = await crypto.subtle.importKey('raw', hexBytes(keyHex), 'AES-GCM', false, ['decrypt']);
  const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: unb64(row.encryption_iv) }, key, unb64(row.encrypted_subscription));
  return JSON.parse(new TextDecoder().decode(plain));
}

Deno.serve(async req => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method === 'GET') {
    const key = Deno.env.get('PUSH_VAPID_PUBLIC_KEY');
    return key ? json({ vapidPublicKey: key }) : json({ error: 'push_not_configured' }, 503);
  }
  if (!['POST', 'DELETE'].includes(req.method)) return json({ error: 'method_not_allowed' }, 405);
  let body: any;
  try { body = await req.json(); } catch { return json({ error: 'invalid_json' }, 400); }

  if (body?.action === 'dispatch') {
    const supplied = (req.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
    const secret = Deno.env.get('PUSH_DISPATCH_SECRET') || '';
    if (!secret || !(await constantTimeEqual(supplied, secret))) return json({ error: 'unauthorized' }, 401);
    if (!Deno.env.get('PUSH_VAPID_PUBLIC_KEY') || !Deno.env.get('PUSH_VAPID_PRIVATE_KEY')) return json({ error: 'push_not_configured' }, 503);
    try {
      webpush.setVapidDetails('mailto:push@tio-batata-cardapio.netlify.app', Deno.env.get('PUSH_VAPID_PUBLIC_KEY')!, Deno.env.get('PUSH_VAPID_PRIVATE_KEY')!);
      const db = service();
      const { data: events, error: claimError } = await db.rpc('claim_push_outbox', { p_limit: Math.max(1, Math.min(Number(body.limit) || 20, 50)) });
      failDb(claimError, 'claim_failed');
      let deliveredEvents = 0;
      for (const event of events || []) {
        // New-order events notify only store ADM. Waiters need a separate ready event
        // scoped to assignment/shared pool; the platform master does not receive store orders.
        const { data: subs, error: subError } = await db.from('push_subscriptions').select('*').is('revoked_at', null).lte('created_at', event.created_at).eq('store_id', event.store_id).eq('audience', 'store_admin');
        failDb(subError, 'subscription_lookup_failed');
        let retry = false;
        for (const sub of subs || []) {
          if (!(await requireLease(db, event))) break;
          const { data: member, error: memberError } = await db.from('store_members').select('role').eq('store_id', sub.store_id).eq('user_id', sub.user_id).maybeSingle();
          failDb(memberError, 'membership_lookup_failed');
          if (!member || !['owner', 'admin'].includes(member.role)) {
            await checkedUpdate(db.from('push_subscriptions').update({ revoked_at: new Date().toISOString() }).eq('id', sub.id), 'subscription_revoke_failed');
            continue;
          }
          const { data: prior, error: priorError } = await db.from('push_deliveries').select('state,attempts').eq('event_id', event.id).eq('subscription_id', sub.id).maybeSingle();
          failDb(priorError, 'delivery_lookup_failed');
          if (prior?.state === 'sent' || prior?.state === 'dead') continue;
          const { error: pendingError } = await db.from('push_deliveries').upsert({ event_id: event.id, subscription_id: sub.id, state: 'pending', attempts: prior?.attempts || 0, updated_at: new Date().toISOString() }, { onConflict: 'event_id,subscription_id' });
          failDb(pendingError, 'delivery_reserve_failed');
          if (!(await requireLease(db, event))) break;
          try {
            const subscription = await decryptSubscription(sub);
            await webpush.sendNotification(subscription, JSON.stringify(event.payload), { TTL: 60, urgency: 'normal' });
          } catch (e) {
            if (!(await requireLease(db, event))) break;
            const status = Number((e as any)?.statusCode) || 0;
            const dead = status === 404 || status === 410;
            const attempt = Number(prior?.attempts || 0) + 1;
            if (dead) await checkedUpdate(db.from('push_subscriptions').update({ revoked_at: new Date().toISOString() }).eq('id', sub.id), 'subscription_revoke_failed');
            const { error: deliveryError } = await db.from('push_deliveries').upsert({ event_id: event.id, subscription_id: sub.id, state: dead ? 'dead' : 'retry', attempts: attempt, last_error: dead ? `endpoint_${status}` : `push_http_${status || 'network'}`, updated_at: new Date().toISOString() }, { onConflict: 'event_id,subscription_id' });
            failDb(deliveryError, 'delivery_record_failed');
            if (!dead) retry = true;
            continue;
          }
          if (!(await requireLease(db, event))) break;
          // A provider can accept before its result is stored: delivery is at-least-once,
          // not exactly-once. Fencing protects outbox state from stale workers.
          const { error: sentError } = await db.from('push_deliveries').upsert({ event_id: event.id, subscription_id: sub.id, state: 'sent', updated_at: new Date().toISOString() }, { onConflict: 'event_id,subscription_id' });
          failDb(sentError, 'delivery_record_failed');
          await checkedUpdate(db.from('push_subscriptions').update({ last_success_at: new Date().toISOString() }).eq('id', sub.id), 'subscription_success_update_failed');
        }
        if (!(await requireLease(db, event))) continue;
        const updates = retry && event.attempts < 8
          ? { state: 'retry', lease_token: null, locked_at: null, lease_until: null, available_at: new Date(Date.now() + Math.min(60, 2 ** event.attempts) * 60_000).toISOString(), last_error: 'delivery_retry' }
          : { state: retry ? 'dead' : 'sent', lease_token: null, locked_at: null, lease_until: null, sent_at: retry ? null : new Date().toISOString(), last_error: retry ? 'retry_limit' : null };
        const { data: finalized, error: finalizeError } = await db.from('push_outbox').update(updates).eq('id', event.id).eq('state', 'processing').eq('lease_token', event.lease_token).select('id');
        failDb(finalizeError, 'event_finalize_failed');
        if (finalized?.length) deliveredEvents++;
      }
      return json({ claimed: (events || []).length, completed: deliveredEvents });
    } catch (_e) { return json({ error: 'dispatch_failed' }, 500); }
  }

  const authorization = req.headers.get('authorization') || '';
  const token = authorization.replace(/^Bearer\s+/i, '');
  if (!token || token === authorization || !(Deno.env.get('SUPABASE_ANON_KEY') || Deno.env.get('SUPABASE_PUBLISHABLE_KEY'))) return json({ error: 'authentication_required' }, 401);
  const publicKey = Deno.env.get('SUPABASE_ANON_KEY') || Deno.env.get('SUPABASE_PUBLISHABLE_KEY')!;
  const authClient = createClient(Deno.env.get('SUPABASE_URL')!, publicKey, { global: { headers: { Authorization: `Bearer ${token}` } }, auth: { persistSession: false, autoRefreshToken: false } });
  const { data: authData, error: authError } = await authClient.auth.getUser();
  const user = authData?.user;
  if (authError || !user) return json({ error: 'authentication_required' }, 401);
  const audience = body?.audience;
  const storeId = typeof body?.store_id === 'string' ? body.store_id : null;
  if (!['store_admin', 'waiter', 'platform_master'].includes(audience)) return json({ error: 'invalid_audience' }, 400);
  const db = service();
  const subscription = body?.subscription;
  if (req.method === 'DELETE' || body.action === 'unsubscribe') {
    if (!subscription || typeof subscription.endpoint !== 'string' || !endpointAllowed(subscription.endpoint)) return json({ error: 'invalid_subscription' }, 400);
    const hash = await digest(subscription.endpoint);
    const { error } = await db.from('push_subscriptions').update({ revoked_at: new Date().toISOString() }).eq('endpoint_hash', hash).eq('user_id', user.id).is('revoked_at', null);
    if (error) return json({ error: 'unsubscribe_failed' }, 500);
    return json({ ok: true });
  }
  if (audience === 'platform_master') {
    if (storeId) return json({ error: 'invalid_scope' }, 400);
    const { data, error } = await db.from('platform_admins').select('user_id').eq('user_id', user.id).maybeSingle();
    if (error) return json({ error: 'authorization_check_failed' }, 500);
    if (!data) return json({ error: 'forbidden' }, 403);
  } else {
    if (!storeId) return json({ error: 'invalid_scope' }, 400);
    const { data: member, error: memberError } = await db.from('store_members').select('role').eq('store_id', storeId).eq('user_id', user.id).maybeSingle();
    if (memberError) return json({ error: 'authorization_check_failed' }, 500);
    if (audience === 'store_admin' && !['owner', 'admin'].includes(member?.role || '')) return json({ error: 'forbidden' }, 403);
    if (audience === 'waiter') {
      const { data: profile, error: profileError } = await db.from('store_waiter_profiles').select('active').eq('store_id', storeId).eq('user_id', user.id).maybeSingle();
      if (profileError) return json({ error: 'authorization_check_failed' }, 500);
      if (member?.role !== 'waiter' || profile?.active !== true) return json({ error: 'forbidden' }, 403);
    }
  }
  if (!subscription || typeof subscription.endpoint !== 'string' || subscription.endpoint.length > 4096 || !endpointAllowed(subscription.endpoint) || typeof subscription.keys?.p256dh !== 'string' || subscription.keys.p256dh.length > 1024 || typeof subscription.keys?.auth !== 'string' || subscription.keys.auth.length > 1024) return json({ error: 'invalid_subscription' }, 400);
  const endpointHash = await digest(subscription.endpoint);
  const { data: existing, error: existingError } = await db.from('push_subscriptions').select('id,user_id,store_id,audience').eq('endpoint_hash', endpointHash).maybeSingle();
  if (existingError) return json({ error: 'subscription_lookup_failed' }, 500);
  if (existing && (existing.user_id !== user.id || existing.store_id !== storeId || existing.audience !== audience)) return json({ error: 'endpoint_in_use' }, 409);
  if (body.action !== 'subscribe') return json({ error: 'invalid_action' }, 400);
  let encrypted;
  try { encrypted = await encryptSubscription(subscription); } catch { return json({ error: 'server_not_configured' }, 503); }
  const { error } = await db.from('push_subscriptions').upsert({ user_id: user.id, store_id: storeId, audience, endpoint_hash: endpointHash, encrypted_subscription: encrypted.cipher, encryption_iv: encrypted.iv, updated_at: new Date().toISOString(), revoked_at: null }, { onConflict: 'endpoint_hash' });
  if (error) return json({ error: 'subscription_save_failed' }, 500);
  return json({ ok: true });
});
