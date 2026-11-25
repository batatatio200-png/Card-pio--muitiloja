import { createHmac } from 'node:crypto';
import { isIP } from 'node:net';

const MAX_BODY_BYTES = 4096;
const DB_TIMEOUT_MS = 8000;
const LIMIT_RPC = 'tour_public_ip_rate_limit';
const WRITE_RPC = 'tour_public_request_reservation';
const FIELDS = new Set([
  'p_store_slug', 'p_departure_id', 'p_party_size',
  'p_contact_name', 'p_contact_phone', 'p_idempotency_key',
]);
const SAFE_DB_ERRORS = new Map([
  ['Dados da reserva inválidos.', 400],
  ['Loja indisponível.', 404],
  ['Chave de solicitação já utilizada.', 409],
  ['Saída indisponível.', 409],
  ['Reservas indisponíveis.', 409],
  ['Vagas insuficientes.', 409],
]);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const RESPONSE_HEADERS = {
  'Content-Type': 'application/json; charset=utf-8',
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
};

function json(status, body, headers = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...RESPONSE_HEADERS, ...headers },
  });
}

function ipv6Words(ip) {
  let value = ip.toLowerCase();
  if (value.includes('.')) {
    const cut = value.lastIndexOf(':');
    const octets = value.slice(cut + 1).split('.').map(Number);
    value = `${value.slice(0, cut + 1)}${((octets[0] << 8) | octets[1]).toString(16)}:${((octets[2] << 8) | octets[3]).toString(16)}`;
  }
  const halves = value.split('::');
  const left = halves[0] ? halves[0].split(':') : [];
  const right = halves.length > 1 && halves[1] ? halves[1].split(':') : [];
  const zeros = Array(8 - left.length - right.length).fill('0');
  return [...left, ...zeros, ...right].map((word) => Number.parseInt(word || '0', 16));
}

// IPv4 is grouped as /32; IPv6 privacy addresses are grouped as /64.
// The raw address is never persisted: only this prefix's HMAC-SHA256 is sent to DB.
export function normalizedIpPrefix(ip) {
  if (typeof ip !== 'string' || isIP(ip) === 0) return null;
  if (isIP(ip) === 4) return `v4:${ip.split('.').map((part) => String(Number(part))).join('.')}`;
  const words = ipv6Words(ip);
  if (words.length !== 8 || words.some((word) => !Number.isInteger(word) || word < 0 || word > 0xffff)) return null;
  if (words.slice(0, 5).every((word) => word === 0) && words[5] === 0xffff) {
    const a = (words[6] >> 8) & 255;
    const b = words[6] & 255;
    const c = (words[7] >> 8) & 255;
    const d = words[7] & 255;
    return `v4:${a}.${b}.${c}.${d}`;
  }
  return `v6-64:${words.slice(0, 4).map((word) => word.toString(16)).join(':')}`;
}

export function fingerprint(ip, secret) {
  const prefix = normalizedIpPrefix(ip);
  return prefix ? createHmac('sha256', secret).update(prefix, 'utf8').digest('hex') : null;
}

function configuredOrigin(raw) {
  if (!raw) return null;
  try {
    const parsed = new URL(raw);
    if (parsed.protocol !== 'https:' || parsed.origin !== raw || parsed.pathname !== '/' || parsed.search || parsed.hash) return null;
    return parsed.origin;
  } catch {
    return null;
  }
}

function validPayload(value) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  if (Object.keys(value).length !== FIELDS.size || Object.keys(value).some((key) => !FIELDS.has(key))) return false;
  return typeof value.p_store_slug === 'string' && /^[a-z0-9-]{1,120}$/i.test(value.p_store_slug)
    && typeof value.p_departure_id === 'string' && UUID.test(value.p_departure_id)
    && Number.isInteger(value.p_party_size) && value.p_party_size >= 1 && value.p_party_size <= 50
    && typeof value.p_contact_name === 'string' && value.p_contact_name.trim().length >= 1 && value.p_contact_name.trim().length <= 100
    && typeof value.p_contact_phone === 'string' && /^[0-9]{8,15}$/.test(value.p_contact_phone)
    && typeof value.p_idempotency_key === 'string' && UUID.test(value.p_idempotency_key);
}

async function readJson(request) {
  if ((request.headers.get('content-type') || '').split(';', 1)[0].trim().toLowerCase() !== 'application/json') {
    return { status: 415 };
  }
  const declared = Number(request.headers.get('content-length'));
  if (Number.isFinite(declared) && declared > MAX_BODY_BYTES) return { status: 413 };
  if (!request.body) return { status: 400 };
  const reader = request.body.getReader();
  const chunks = [];
  let size = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > MAX_BODY_BYTES) {
        await reader.cancel();
        return { status: 413 };
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  try {
    const payload = JSON.parse(new TextDecoder().decode(bytes));
    return validPayload(payload) ? { payload } : { status: 400 };
  } catch {
    return { status: 400 };
  }
}

async function postRpc(baseUrl, serviceKey, name, args) {
  const endpoint = new URL(`/rest/v1/rpc/${name}`, baseUrl);
  const response = await fetch(endpoint, {
    method: 'POST',
    headers: {
      apikey: serviceKey,
      // Modern sb_secret_ keys are not JWTs and must not be used as Bearer tokens.
      ...(serviceKey.startsWith('sb_secret_') ? {} : { Authorization: `Bearer ${serviceKey}` }),
      'Content-Type': 'application/json',
      Accept: 'application/json',
    },
    body: JSON.stringify(args),
    signal: AbortSignal.timeout(DB_TIMEOUT_MS),
  });
  const text = await response.text();
  let data = null;
  try { data = text ? JSON.parse(text) : null; } catch { /* fail closed */ }
  return { ok: response.ok, status: response.status, data };
}

export default async function tourReservation(request, context) {
  if (request.method !== 'POST') return json(405, { error: 'Método não permitido.' }, { Allow: 'POST' });

  const env = process.env;
  const origin = configuredOrigin(env.TOUR_ALLOWED_ORIGIN);
  const supabaseUrl = env.SUPABASE_URL;
  const serviceKey = env.SUPABASE_SERVICE_ROLE_KEY;
  const hmacSecret = env.TOUR_IP_HMAC_SECRET;
  let validSupabaseUrl = false;
  try {
    const parsed = new URL(supabaseUrl || '');
    validSupabaseUrl = parsed.protocol === 'https:' && !parsed.username && !parsed.password;
  } catch { /* fail closed */ }

  // context.ip is supplied by Netlify's Function runtime. Never read X-Forwarded-For,
  // Forwarded, X-Real-IP or any client-provided address header as a fallback.
  const trustedIp = context?.ip;
  if (!origin || !validSupabaseUrl || !serviceKey || !hmacSecret || Buffer.byteLength(hmacSecret, 'utf8') < 32
      || typeof trustedIp !== 'string' || isIP(trustedIp) === 0) {
    return json(503, { error: 'Canal seguro de solicitações ainda não está configurado.' });
  }
  if (request.headers.get('origin') !== origin) return json(403, { error: 'Origem não autorizada.' });

  const parsed = await readJson(request);
  if (parsed.status) return json(parsed.status, { error: parsed.status === 413 ? 'Solicitação muito grande.' : 'Solicitação inválida.' });
  const ipFingerprint = fingerprint(trustedIp, hmacSecret);
  if (!ipFingerprint) return json(503, { error: 'Não foi possível verificar a origem da solicitação.' });

  try {
    const limit = await postRpc(supabaseUrl, serviceKey, LIMIT_RPC, { p_ip_fingerprint: ipFingerprint });
    if (!limit.ok || !limit.data || typeof limit.data.allowed !== 'boolean') {
      return json(503, { error: 'Não foi possível validar o limite de solicitações. Tente novamente.' });
    }
    if (!limit.data.allowed) {
      const retry = Math.max(1, Math.min(600, Number(limit.data.retry_after_seconds) || 600));
      return json(429, { error: 'Muitas solicitações em sequência. Tente novamente mais tarde.' }, { 'Retry-After': String(retry) });
    }

    const result = await postRpc(supabaseUrl, serviceKey, WRITE_RPC, parsed.payload);
    if (!result.ok || result.data === null) {
      const message = result.data?.message;
      const status = SAFE_DB_ERRORS.get(message);
      if (status) return json(status, { error: message });
      return json(502, { error: 'Não foi possível processar a solicitação agora. Tente novamente.' });
    }
    return json(200, result.data);
  } catch {
    // Do not log IP, visitor payload, secret values, or database response bodies.
    return json(503, { error: 'Serviço de solicitações temporariamente indisponível.' });
  }
}
