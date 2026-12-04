// DRAFT ONLY. JWT-verified owner/admin approval for a selected already-paired terminal.
import { allowedOrigin, hasExactKeys, isUuid, jsonValue, preflightOrReject, readJsonObject, reply, requestOrigin, rpc, serviceRoleKey, supabaseBase } from '../_shared/idless-recovery-http.ts';

Deno.serve(async (req: Request) => {
  const origin = requestOrigin(req);
  const gate = preflightOrReject(req);
  if (gate) return gate;
  if (!allowedOrigin || origin !== allowedOrigin) return reply(403, { error: 'forbidden' }, origin);
  const input = await readJsonObject(req);
  if (!input || !hasExactKeys(input, ['terminal_id', 'display_code']) || !isUuid(input.terminal_id)
    || typeof input.display_code !== 'string' || !/^\d{10}$/.test(input.display_code)) {
    return reply(400, { error: 'bad_request' }, origin);
  }
  const auth = req.headers.get('authorization') ?? '';
  const match = /^Bearer ([A-Za-z0-9._~-]{20,4096})$/.exec(auth);
  if (!match) return reply(401, { error: 'unauthorized' }, origin);
  const userJwt = match[1];
  const base = supabaseBase(), key = serviceRoleKey();
  if (!base || !key) return reply(503, { error: 'unavailable' }, origin);
  try {
    // Verify the user JWT with Supabase Auth first. RPC is then called using that same JWT so
    // auth.uid() sees the actor and the SQL enforces same-store owner/admin authorization.
    const authResponse = await fetch(`${base}/auth/v1/user`, {
      method: 'GET',
      headers: { apikey: key, authorization: `Bearer ${userJwt}`, 'cache-control': 'no-store' },
      signal: AbortSignal.timeout(8000),
    });
    if (authResponse.status === 401 || authResponse.status === 403) return reply(401, { error: 'unauthorized' }, origin);
    if (!authResponse.ok) return reply(503, { error: 'unavailable' }, origin);
    const profile = await jsonValue(authResponse);
    if (!profile || typeof profile !== 'object' || Array.isArray(profile) || !isUuid((profile as Record<string, unknown>).id)) {
      return reply(401, { error: 'unauthorized' }, origin);
    }
    const approval = await rpc(base, key, 'approve_unbound_recovery', {
      p_terminal_id: input.terminal_id,
      p_display_code: input.display_code,
    }, userJwt);
    if (approval.status === 401 || approval.status === 403) return reply(401, { error: 'unauthorized' }, origin);
    if (!approval.ok) return reply(503, { error: 'unavailable' }, origin);
    const result = await jsonValue(approval);
    if (result !== true && result !== false) return reply(503, { error: 'unavailable' }, origin);
    // Same generic false response for invalid code, unauthorized store, inactive terminal, or replay.
    return reply(200, { approved: result }, origin);
  } catch {
    return reply(503, { error: 'unavailable' }, origin);
  }
});
