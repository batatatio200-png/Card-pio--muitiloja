import { isIP } from 'node:net';
import { createHmac } from 'node:crypto';

const MAX_BODY_BYTES = 12 * 1024;
const DB_TIMEOUT_MS = 8000;
const COMMON_HEADERS = {
  'Content-Type': 'application/json; charset=utf-8',
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
};

const REQUEST_FIELDS = {
  'booking_public_request_appointment': new Set([
    'p_slug', 'p_service_id', 'p_resource_id', 'p_local_date', 'p_local_time',
    'p_customer_name', 'p_customer_phone', 'p_customer_email', 'p_customer_note',
  ]),
  'booking_public_request_stay': new Set([
    'p_slug', 'p_service_id', 'p_resource_id', 'p_check_in', 'p_check_out',
    'p_guest_count', 'p_customer_name', 'p_customer_phone', 'p_customer_email', 'p_customer_note',
  ]),
};

const SAFE_DB_MESSAGES = new Set([
  'Estabelecimento não encontrado.',
  'A agenda pública ainda não está ativa.',
  'Serviço de agendamento indisponível.',
  'Dados do pedido de horário inválidos.',
  'Informe um telefone válido.',
  'E-mail inválido.',
  'Escolha um profissional ou recurso para este serviço.',
  'O recurso não está associado a este serviço.',
  'Muitos pedidos de horário em sequência; fale diretamente com o estabelecimento.',
  'Esse horário acabou de ficar indisponível; escolha outro.',
  'Hospedagem não encontrada.',
  'A consulta pública ainda não está ativa.',
  'Hospedagem ou tipo de unidade indisponível.',
  'Dados do pedido inválidos.',
  'Período fora da janela de consulta.',
  'Quantidade de hóspedes inválida.',
  'Unidade indisponível para este tipo de estadia.',
  'Esta unidade acabou de ficar indisponível; escolha outra.',
  'Muitos pedidos em sequência; fale diretamente com a hospedagem.',
]);

function jsonResponse(status, body, extraHeaders = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...COMMON_HEADERS, ...extraHeaders },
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

// Group IPv6 privacy addresses by /64 so address rotation inside one delegated
// prefix does not defeat the limiter. IPv4-mapped IPv6 becomes the equivalent v4.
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

function fingerprintFor(ip, secret) {
  const prefix = normalizedIpPrefix(ip);
  if (!prefix) return null;
  return createHmac('sha256', secret).update(prefix, 'utf8').digest('hex');
}

async function readBody(request, allowedFields) {
  const declaredLength = Number(request.headers.get('content-length'));
  if (Number.isFinite(declaredLength) && declaredLength > MAX_BODY_BYTES) return { error: 'Corpo da solicitação muito grande.', status: 413 };
  if (!request.body) return { error: 'Solicitação inválida.', status: 400 };
  const reader = request.body.getReader();
  const chunks = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > MAX_BODY_BYTES) {
        await reader.cancel();
        return { error: 'Corpo da solicitação muito grande.', status: 413 };
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  let body;
  try {
    body = JSON.parse(new TextDecoder().decode(bytes));
  } catch {
    return { error: 'Solicitação inválida.', status: 400 };
  }
  if (!body || typeof body !== 'object' || Array.isArray(body)) return { error: 'Solicitação inválida.', status: 400 };
  if (Object.keys(body).some((key) => !allowedFields.has(key))) return { error: 'Solicitação inválida.', status: 400 };
  return { body };
}

async function postRpc(supabaseUrl, serviceKey, name, args) {
  const base = new URL(supabaseUrl);
  if (base.protocol !== 'https:') throw new Error('Supabase URL must use HTTPS');
  const endpoint = new URL(`/rest/v1/rpc/${name}`, base);
  const response = await fetch(endpoint, {
    method: 'POST',
    headers: {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`,
      'Content-Type': 'application/json',
      Accept: 'application/json',
    },
    body: JSON.stringify(args),
    signal: AbortSignal.timeout(DB_TIMEOUT_MS),
  });
  const text = await response.text();
  let data = null;
  try { data = text ? JSON.parse(text) : null; } catch { /* fail closed below */ }
  return { response, data };
}

export function makeBookingHandler(requestRpcName) {
  const allowedFields = REQUEST_FIELDS[requestRpcName];
  if (!allowedFields) throw new Error('Unsupported booking gateway route');

  return async function bookingGateway(request, context) {
    if (request.method !== 'POST') {
      return jsonResponse(405, { error: 'Método não permitido.' }, { Allow: 'POST' });
    }
    const ip = request.headers.get('cf-connecting-ip');
    const env = context?.env || {};
    const supabaseUrl = env.SUPABASE_URL || 'https://ghwzufzxshigdglyqksj.supabase.co';
    const serviceKey = env.SUPABASE_SERVICE_ROLE_KEY;
    const hmacSecret = env.BOOKING_IP_HMAC_SECRET;
    const anonKey = env.SUPABASE_PUBLISHABLE_KEY || env.SUPABASE_ANON_KEY || 'sb_publishable_3i0NByMY7XvAYirM30X8Lg_cbVbCT33';
    const useSecure = !!(serviceKey && hmacSecret && new TextEncoder().encode(hmacSecret).length >= 32);
    const rpcKey = useSecure ? serviceKey : anonKey;
    if (!ip || !supabaseUrl || !rpcKey) {
      return jsonResponse(503, { error: 'Canal de pedidos indisponível no momento.' });
    }
    const fingerprint = useSecure ? fingerprintFor(ip, hmacSecret) : ('anon:' + normalizedIpPrefix(ip));
    if (!fingerprint) return jsonResponse(503, { error: 'Não foi possível verificar a origem da solicitação.' });

    const contentType = (request.headers.get('content-type') || '').split(';', 1)[0].trim().toLowerCase();
    if (contentType !== 'application/json') {
      return jsonResponse(415, { error: 'Formato da solicitação inválido.' });
    }
    let parsed;
    try {
      parsed = await readBody(request, allowedFields);
    } catch {
      return jsonResponse(400, { error: 'Solicitação inválida.' });
    }
    if (parsed.error) return jsonResponse(parsed.status, { error: parsed.error });

    try {
      if (useSecure) {
        const limit = await postRpc(supabaseUrl, rpcKey, 'booking_public_ip_rate_limit', {
          p_ip_fingerprint: fingerprint,
        });
        if (!limit.response.ok || !limit.data || typeof limit.data.allowed !== 'boolean') {
          return jsonResponse(503, { error: 'Não foi possível validar o limite de solicitações. Tente novamente.' });
        }
        if (!limit.data.allowed) {
          const retryAfter = Math.max(1, Math.min(600, Number(limit.data.retry_after_seconds) || 600));
          return jsonResponse(429, { error: 'Muitos pedidos em sequência. Tente novamente mais tarde.' }, { 'Retry-After': String(retryAfter) });
        }
      }

      const result = await postRpc(supabaseUrl, rpcKey, requestRpcName, parsed.body);
      if (!result.response.ok || result.data === null) {
        const message = result.data?.message;
        if (result.response.status >= 400 && result.response.status < 500 && SAFE_DB_MESSAGES.has(message)) {
          return jsonResponse(result.response.status, { error: message });
        }
        return jsonResponse(502, { error: 'Não foi possível processar o pedido agora. Tente novamente.' });
      }
      return jsonResponse(200, result.data);
    } catch {
      // Deliberately do not log IP, customer payload, secrets, or database response bodies.
      return jsonResponse(503, { error: 'Serviço de pedidos temporariamente indisponível.' });
    }
  };
}

