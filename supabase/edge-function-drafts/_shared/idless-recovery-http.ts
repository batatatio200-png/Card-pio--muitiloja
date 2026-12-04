// Shared helpers for DRAFT-only existing-terminal ID-less recovery Edge Functions.
// Never log request bodies, secrets, codes, bearer tokens, or upstream error bodies.
export const allowedOrigin = Deno.env.get('TV_RECOVERY_ALLOWED_ORIGIN') ?? '';
const JSON_LIMIT = 2048;

export const isUuid = (value: unknown): value is string =>
  typeof value === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);

const responseHeaders = (origin: string) => {
  const h = new Headers({
    'Vary': 'Origin',
    'Cache-Control': 'no-store, private',
    'Pragma': 'no-cache',
    'X-Content-Type-Options': 'nosniff',
    'Content-Type': 'application/json; charset=utf-8',
  });
  if (allowedOrigin && origin === allowedOrigin) {
    h.set('Access-Control-Allow-Origin', allowedOrigin);
    h.set('Access-Control-Allow-Methods', 'POST, OPTIONS');
    h.set('Access-Control-Allow-Headers', 'authorization, apikey, content-type');
    h.set('Access-Control-Max-Age', '300');
  }
  return h;
};

export const reply = (status: number, body: unknown, origin: string) =>
  new Response(JSON.stringify(body), { status, headers: responseHeaders(origin) });

export const preflightOrReject = (req: Request): Response | null => {
  const origin = req.headers.get('origin') ?? '';
  if (!allowedOrigin || origin !== allowedOrigin) return reply(403, { error: 'forbidden' }, origin);
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: responseHeaders(origin) });
  if (req.method !== 'POST' || new URL(req.url).search !== '') return reply(405, { error: 'method_not_allowed' }, origin);
  return null;
};

export const requestOrigin = (req: Request) => req.headers.get('origin') ?? '';

export async function readJsonObject(req: Request): Promise<Record<string, unknown> | null> {
  const mediaType = (req.headers.get('content-type') ?? '').split(';', 1)[0].trim().toLowerCase();
  if (mediaType !== 'application/json') return null;
  const declared = req.headers.get('content-length');
  if (declared !== null && (!/^\d+$/.test(declared) || Number(declared) > JSON_LIMIT)) return null;
  if (!req.body) return null;
  const reader = req.body.getReader();
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > JSON_LIMIT) {
        await reader.cancel();
        return null;
      }
      chunks.push(value);
    }
  } catch {
    return null;
  }
  try {
    const raw = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) { raw.set(chunk, offset); offset += chunk.byteLength; }
    const value: unknown = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(raw));
    if (value === null || typeof value !== 'object' || Array.isArray(value)) return null;
    return value as Record<string, unknown>;
  } catch {
    return null;
  }
}

export const hasExactKeys = (value: Record<string, unknown>, keys: string[]) => {
  const actual = Object.keys(value).sort();
  const expected = [...keys].sort();
  return actual.length === expected.length && actual.every((key, i) => key === expected[i]);
};

// Supabase project URL comes only from server configuration; reject malformed/non-HTTPS values.
export function supabaseBase(): string | null {
  const value = Deno.env.get('SUPABASE_URL') ?? '';
  try {
    const u = new URL(value);
    if (u.protocol !== 'https:' || u.username || u.password || u.search || u.hash || u.pathname !== '/' || !u.hostname.endsWith('.supabase.co')) return null;
    return u.origin;
  } catch { return null; }
}

export const serviceRoleKey = () => Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';

export async function rpc(base: string, key: string, name: string, args: unknown, bearer = key): Promise<Response> {
  return await fetch(`${base}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: { apikey: key, authorization: `Bearer ${bearer}`, 'content-type': 'application/json', 'content-profile': 'tv_recovery_lab', 'accept-profile': 'tv_recovery_lab', 'cache-control': 'no-store' },
    body: JSON.stringify(args),
    signal: AbortSignal.timeout(8000),
  });
}

export const jsonValue = async (response: Response): Promise<unknown | null> => {
  try { return await response.json(); } catch { return null; }
};

export function trustedClientIp(req: Request): string | null {
  // Only Cloudflare's gateway-injected header is accepted. Do not use forwarding headers.
  const ip = (req.headers.get('cf-connecting-ip') ?? '').trim();
  if (!ip || ip.length > 64 || ip.includes(',') || /[^0-9a-fA-F:.]/.test(ip)) return null;
  const ipv4 = /^(?:\d{1,3}\.){3}\d{1,3}$/.test(ip) && ip.split('.').every(part => Number(part) <= 255);
  const ipv6 = ip.includes(':') && /^[0-9a-fA-F:]+$/.test(ip) && ip.split(':').length <= 8;
  if (!ipv4 && !ipv6) return null;
  // Lowercase reduces trivial textual variants; the gateway is the source of this value.
  return ip.toLowerCase();
}
