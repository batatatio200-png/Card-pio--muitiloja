// DRAFT ONLY. No UUID is returned until the approved challenge proves possession of its secret.
import { allowedOrigin, hasExactKeys, isUuid, jsonValue, preflightOrReject, readJsonObject, reply, requestOrigin, rpc, serviceRoleKey, supabaseBase } from '../_shared/idless-recovery-http.ts';

Deno.serve(async (req: Request) => {
  const origin = requestOrigin(req);
  const gate = preflightOrReject(req);
  if (gate) return gate;
  if (!allowedOrigin || origin !== allowedOrigin) return reply(403, { error: 'forbidden' }, origin);
  const input = await readJsonObject(req);
  if (!input || !hasExactKeys(input, ['challenge_id', 'device_secret']) || !isUuid(input.challenge_id)
    || typeof input.device_secret !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(input.device_secret)) {
    return reply(400, { error: 'bad_request' }, origin);
  }
  const base = supabaseBase(), key = serviceRoleKey();
  if (!base || !key) return reply(503, { error: 'unavailable' }, origin);
  try {
    const upstream = await rpc(base, key, 'check_unbound_recovery_approved', {
      p_challenge_id: input.challenge_id,
      p_device_secret: input.device_secret,
    });
    if (!upstream.ok) return reply(503, { error: 'unavailable' }, origin);
    const value = await jsonValue(upstream);
    const rows = Array.isArray(value) ? value : value && typeof value === 'object' ? [value] : [];
    // Empty result deliberately looks the same for pending, expired, wrong-secret, and unknown IDs.
    if (rows.length === 0) return reply(200, { approved: false }, origin);
    if (rows.length !== 1) return reply(503, { error: 'unavailable' }, origin);
    const row = rows[0] as Record<string, unknown>;
    if (row.challenge_id !== input.challenge_id || !isUuid(row.terminal_id)
      || typeof row.expires_at !== 'string' || !Number.isFinite(Date.parse(row.expires_at))
      || typeof row.approved_at !== 'string' || !Number.isFinite(Date.parse(row.approved_at))) {
      return reply(503, { error: 'unavailable' }, origin);
    }
    // The verifier hash and raw device secret are never sent back; the terminal ID is disclosed only after RPC proof.
    return reply(200, { approved: true, challenge_id: row.challenge_id, terminal_id: row.terminal_id, expires_at: row.expires_at, approved_at: row.approved_at }, origin);
  } catch {
    return reply(503, { error: 'unavailable' }, origin);
  }
});
