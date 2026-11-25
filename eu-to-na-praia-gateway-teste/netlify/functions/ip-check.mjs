import { isIP } from 'node:net';
export default async (request, context) => {
  const ip = context?.ip;
  const sent = ['x-forwarded-for','forwarded','x-real-ip'].map(h => request.headers.get(h)).filter(Boolean);
  return Response.json({runtimeIpPresent: isIP(ip || '') !== 0, matchesForgedValue: sent.some(v => v.includes(ip) && Boolean(ip)), runtimeMatchesTestAddress: ip === '203.0.113.44' || ip === '198.51.100.77'}, {headers:{'Cache-Control':'no-store'}});
};
