// Temporary offline metadata check. Decodes only the JWT's non-secret payload; performs no network requests.
export default async (request) => {
  if (request.method !== 'GET') return new Response('', { status: 405, headers: { 'Allow': 'GET', 'Cache-Control': 'no-store' } });
  const key = process.env.BOOKING_PROD_SERVICE_ROLE_KEY || '';
  let claims = null;
  if (key.split('.').length === 3) {
    try { claims = JSON.parse(Buffer.from(key.split('.')[1], 'base64url').toString('utf8')); } catch {}
  }
  const ref = typeof claims?.ref === 'string' ? claims.ref : null;
  const role = typeof claims?.role === 'string' ? claims.role : null;
  return Response.json({ configured: Boolean(key), format: claims ? 'jwt' : (key ? 'opaque' : 'missing'), role, projectRefMatchesProduction: ref === 'ghwzufzxshigdglyqksj' }, { status: 200, headers: { 'Cache-Control': 'no-store' } });
};
