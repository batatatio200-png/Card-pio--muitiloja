// DRAFT ONLY. Do not copy into supabase/functions or deploy until schema/app integration is approved.
// Public step receives only the device verifier hash; the exact allowlisted web Origin is required.
import { allowedOrigin, hasExactKeys, jsonValue, preflightOrReject, readJsonObject, reply, requestOrigin, rpc, serviceRoleKey, supabaseBase, trustedClientIp } from '../_shared/idless-recovery-http.ts';
const enc = new TextEncoder();
const hex = (bytes: Uint8Array) => [...bytes].map(x => x.toString(16).padStart(2, '0')).join('');

Deno.serve(async (req: Request) => {
  const origin = requestOrigin(req);
  const gate = preflightOrReject(req);
  if (gate) return gate;
  if (!allowedOrigin || origin !== allowedOrigin) return reply(403, { error: 'forbidden' }, origin);
  const input = await readJsonObject(req);
  if (!input || !hasExactKeys(input, ['verifier_hash']) || typeof input.verifier_hash !== 'string' || !/^[0-9a-f]{64}$/.test(input.verifier_hash)) {
    return reply(400, { error: 'bad_request' }, origin);
  }
  const ip = trustedClientIp(req);
  if (!ip) return reply(503, { error: 'unavailable' }, origin);
  const base = supabaseBase(), key = serviceRoleKey();
  if (!base || !key) return reply(503, { error: 'unavailable' }, origin);
  try {
    const rateKey = hex(new Uint8Array(await crypto.subtle.digest('SHA-256', enc.encode(ip))));
    const upstream = await rpc(base, key, 'begin_unbound_recovery', {
      p_verifier_hash: input.verifier_hash,
      p_rate_key: rateKey,
    });
    if (!upstream.ok) return reply(upstream.status === 429 || upstream.status === 400 ? 429 : 503, { error: upstream.status === 429 || upstream.status === 400 ? 'rate_limited' : 'unavailable' }, origin);
    const value = await jsonValue(upstream);
    const rows = Array.isArray(value) ? value : value && typeof value === 'object' ? [value] : [];
    const row = rows.length === 1 ? rows[0] as Record<string, unknown> : null;
    if (!row || typeof row.challenge_id !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(row.challenge_id)
      || typeof row.display_code !== 'string' || !/^\d{10}$/.test(row.display_code)
      || typeof row.expires_at !== 'string' || !Number.isFinite(Date.parse(row.expires_at))) {
      return reply(503, { error: 'unavailable' }, origin);
    }
    // The 10-digit code is intentionally shown to the physical TV for the admin to enter.
    // Never return the verifier hash, rate key, server credentials, or upstream response verbatim.
    return reply(200, { challenge_id: row.challenge_id, display_code: row.display_code, expires_at: row.expires_at }, origin);
  } catch {
    return reply(503, { error: 'unavailable' }, origin);
  }
});
