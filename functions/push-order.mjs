import { buildPushPayload } from '@block65/webcrypto-web-push';
import { timingSafeEqual } from 'node:crypto';

const json = (status, body) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });
const sameSecret = (provided, expected) => {
  if (!provided || !expected) return false;
  const a = Buffer.from(provided), b = Buffer.from(expected);
  return a.length === b.length && timingSafeEqual(a, b);
};

export async function onRequestPost({ request, env }) {
  const provided = String(request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
  if (!sameSecret(provided, env.PUSH_WEBHOOK_SECRET || '')) return json(401, { error: 'unauthorized' });
  if (!env.VAPID_PUBLIC_KEY || !env.VAPID_PRIVATE_KEY) return json(503, { error: 'push_not_configured' });
  let input;
  try { input = await request.json(); } catch { return json(400, { error: 'invalid_json' }); }
  const sub = input?.subscription, n = input?.notification;
  if (typeof sub?.endpoint !== 'string' || !sub.endpoint.startsWith('https://') || !sub?.keys?.p256dh || !sub?.keys?.auth || !n?.title || !n?.url) return json(400, { error: 'invalid_payload' });
  let target;
  try { target = new URL(n.url, 'https://tio-batata-cardapio.netlify.app'); } catch { return json(400, { error: 'invalid_target' }); }
  if (!['https://tio-batata-cardapio.netlify.app', 'https://cardapio.pwl.app.br', 'https://cardapio-git-pwl.pages.dev'].includes(target.origin) && !(target.protocol === 'https:' && /^[a-z0-9-]+\.cardapio-git-pwl\.pages\.dev$/.test(target.hostname) && !target.port)) return json(400, { error: 'invalid_target' });
  try {
    const payload = await buildPushPayload({
      data: JSON.stringify({
        title: String(n.title).slice(0, 100), body: String(n.body || '').slice(0, 200),
        url: target.pathname + target.search, tag: String(n.tag || 'order-update').slice(0, 100),
        icon: '/pwa-icon-192.png',
      }),
      options: { ttl: 3600 },
    }, sub, {
      subject: env.VAPID_SUBJECT || 'mailto:admtiobatata@gmail.com',
      publicKey: env.VAPID_PUBLIC_KEY,
      privateKey: env.VAPID_PRIVATE_KEY,
    });
    const response = await fetch(sub.endpoint, { ...payload, redirect: 'error', signal: AbortSignal.timeout(8000) });
    if (response.status === 404 || response.status === 410 || response.ok) return new Response(null, { status: 204, headers: { 'cache-control': 'no-store' } });
    console.warn('Web Push delivery failed with status', Number(response.status) || 0);
    return json(502, { error: 'delivery_failed' });
  } catch {
    return json(502, { error: 'delivery_failed' });
  }
}
