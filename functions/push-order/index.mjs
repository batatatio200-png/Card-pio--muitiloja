export async function onRequestPost(context) {
  const { request, env } = context;
  const json = (status, body) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });
  if (request.method !== 'POST') return json(405, { error: 'method_not_allowed' });
  const expected = env?.PUSH_WEBHOOK_SECRET || '';
  const provided = String(request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
  if (!expected || !provided || provided.length !== expected.length) return json(401, { error: 'unauthorized' });
  let diff = 0; for (let i=0;i<expected.length;i++) diff |= expected.charCodeAt(i) ^ provided.charCodeAt(i);
  if (diff !== 0) return json(401, { error: 'unauthorized' });
  if (!env?.VAPID_PUBLIC_KEY || !env?.VAPID_PRIVATE_KEY) return json(503, { error: 'push_not_configured' });
  let input; try { input = await request.json(); } catch { return json(400, { error: 'invalid_json' }); }
  const sub = input?.subscription; const n = input?.notification;
  if (!sub?.endpoint?.startsWith('https://') || !sub?.keys?.p256dh || !sub?.keys?.auth || !n?.title || !n?.url) return json(400, { error: 'invalid_payload' });
  let target; try { target = new URL(n.url, 'https://tio-batata-cardapio.netlify.app'); } catch { return json(400, { error: 'invalid_target' }); }
  if (target.origin !== 'https://tio-batata-cardapio.netlify.app') return json(400, { error: 'invalid_target' });
  return json(503, { error: 'push_not_configured' });
}
