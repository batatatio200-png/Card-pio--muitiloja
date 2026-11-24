// Temporary, read-only TEST-project isolation diagnostic for PR #140. Remove before final deploy.
export default async (request) => {
  if (request.method !== 'GET') return new Response('', { status: 405, headers: { 'Allow': 'GET', 'Cache-Control': 'no-store' } });
  const rawUrl = process.env.SUPABASE_URL || '';
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY || '';
  let testProject = false;
  try { testProject = new URL(rawUrl).hostname === 'ejsiymcevzdxeefptvmq.supabase.co'; } catch {}
  if (!testProject || !key) return Response.json({ testProject, configured: Boolean(rawUrl && key), authenticated: false }, { status: 200, headers: { 'Cache-Control': 'no-store' } });
  try {
    const response = await fetch(`${rawUrl.replace(/\/$/, '')}/rest/v1/booking_settings?select=store_id&limit=0`, {
      method: 'GET', headers: { apikey: key, Authorization: `Bearer ${key}` }
    });
    return Response.json({ testProject, configured: true, authenticated: response.ok, httpStatus: response.status, bookingSchemaReady: response.ok }, { status: 200, headers: { 'Cache-Control': 'no-store' } });
  } catch {
    return Response.json({ testProject, configured: true, authenticated: false, networkError: true }, { status: 200, headers: { 'Cache-Control': 'no-store' } });
  }
};
