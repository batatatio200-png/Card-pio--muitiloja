import webpush from 'web-push';
import { timingSafeEqual } from 'node:crypto';

const json = (status, body) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });
const sameSecret = (provided, expected) => {
  if (!provided || !expected) return false;
  const a = Buffer.from(provided), b = Buffer.from(expected);
  return a.length === b.length && timingSafeEqual(a, b);
};

export default async (request) => {
  if (request.method !== 'POST') return json(405, { error: 'method_not_allowed' });
  const expected = process.env.PUSH_WEBHOOK_SECRET || '';
  const provided = String(request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
  if (!sameSecret(provided, expected)) return json(401, { error: 'unauthorized' });
  const vapidPublic = process.env.VAPID_PUBLIC_KEY || '';
  const vapidPrivate = process.env.VAPID_PRIVATE_KEY || '';
  if (!vapidPublic || !vapidPrivate) return json(503, { error: 'push_not_configured' });
  let input;
  try { input = await request.json(); } catch { return json(400, { error: 'invalid_json' }); }
  const sub = input?.subscription;
  const n = input?.notification;
  if (!sub?.endpoint?.startsWith('https://') || !sub?.keys?.p256dh || !sub?.keys?.auth || !n?.title || !n?.url) return json(400, { error: 'invalid_payload' });
  let target;
  try { target = new URL(n.url, 'https://tio-batata-cardapio.netlify.app'); } catch { return json(400, { error: 'invalid_target' }); }
  if (target.origin !== 'https://tio-batata-cardapio.netlify.app') return json(400, { error: 'invalid_target' });
  try {
    webpush.setVapidDetails(process.env.VAPID_SUBJECT || 'mailto:admtiobatata@gmail.com', vapidPublic, vapidPrivate);
    await webpush.sendNotification(sub, JSON.stringify({
      title: String(n.title).slice(0, 100), body: String(n.body || '').slice(0, 200),
      url: target.pathname + target.search, tag: String(n.tag || 'order-update').slice(0, 100),
      icon: '/pwa-icon-192.png'
    }), { TTL: 3600 });
    return new Response(null, { status: 204, headers: { 'cache-control': 'no-store' } });
  } catch (error) {
    if (error?.statusCode === 404 || error?.statusCode === 410) return new Response(null, { status: 204, headers: { 'cache-control': 'no-store' } });
    console.warn('Web Push delivery failed with status', Number(error?.statusCode) || 0);
    return json(502, { error: 'delivery_failed' });
  }
};
