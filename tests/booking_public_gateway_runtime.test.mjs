import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import test from 'node:test';
import { makeBookingHandler, normalizedIpPrefix } from '../netlify/booking-gateway.mjs';

const secret = 'unit-test-hmac-secret-at-least-32-bytes';
const serviceKey = 'test-service-role-key-not-a-real-secret';
const originalEnv = { ...process.env };

test.before(() => {
  process.env.SUPABASE_URL = 'https://unit-test.supabase.co';
  process.env.SUPABASE_SERVICE_ROLE_KEY = serviceKey;
  process.env.BOOKING_IP_HMAC_SECRET = secret;
});

test.after(() => {
  process.env = originalEnv;
});

test('normalizes IPv4, groups IPv6 privacy addresses by /64, handles mapped IPv4', () => {
  assert.equal(normalizedIpPrefix('203.0.113.7'), 'v4:203.0.113.7');
  assert.equal(normalizedIpPrefix('2001:db8:abcd:12:1111:2222:3333:4444'), 'v6-64:2001:db8:abcd:12');
  assert.equal(normalizedIpPrefix('2001:db8:abcd:12:aaaa:bbbb:cccc:dddd'), 'v6-64:2001:db8:abcd:12');
  assert.equal(normalizedIpPrefix('::ffff:203.0.113.7'), 'v4:203.0.113.7');
  assert.equal(normalizedIpPrefix('not-an-ip'), null);
});

test('limits by trusted context.ip, ignores client-supplied forwarded-IP headers, then invokes appointment RPC', async (t) => {
  const originalFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = originalFetch; });
  const calls = [];
  globalThis.fetch = async (url, init) => {
    calls.push({ url: String(url), body: JSON.parse(init.body) });
    if (String(url).endsWith('/booking_public_ip_rate_limit')) return new Response(JSON.stringify({ allowed: true, retry_after_seconds: 0 }), { status: 200 });
    return new Response(JSON.stringify({ booking_id: 'test-id', status: 'requested', message: 'Pedido enviado.' }), { status: 200 });
  };
  const handler = makeBookingHandler('booking_public_request_appointment');
  const response = await handler(new Request('https://site.test/.netlify/functions/booking-appointment-request', {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-forwarded-for': '198.51.100.222', 'x-real-ip': '198.51.100.223' },
    body: JSON.stringify({ p_slug: 'demo', p_service_id: 'service-id', p_resource_id: null, p_local_date: '2026-11-25', p_local_time: '10:00:00', p_customer_name: 'Demo', p_customer_phone: '5511999999999', p_customer_email: null, p_customer_note: null }),
  }), { ip: '203.0.113.7' });
  assert.equal(response.status, 200);
  assert.equal(calls.length, 2);
  const expected = createHmac('sha256', secret).update('v4:203.0.113.7').digest('hex');
  assert.equal(calls[0].body.p_ip_fingerprint, expected);
  assert.equal(calls[1].url.endsWith('/booking_public_request_appointment'), true);
  assert.equal(calls[1].body.p_slug, 'demo');
});

test('denies rate-limited requests before calling a booking write', async (t) => {
  const originalFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = originalFetch; });
  const calls = [];
  globalThis.fetch = async (url) => {
    calls.push(String(url));
    return new Response(JSON.stringify({ allowed: false, retry_after_seconds: 73 }), { status: 200 });
  };
  const handler = makeBookingHandler('booking_public_request_stay');
  const response = await handler(new Request('https://site.test/.netlify/functions/booking-stay-request', {
    method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ p_slug: 'demo' }),
  }), { ip: '203.0.113.7' });
  assert.equal(response.status, 429);
  assert.equal(response.headers.get('retry-after'), '73');
  assert.equal(calls.length, 1);
  assert.equal(calls[0].endsWith('/booking_public_ip_rate_limit'), true);
});

test('fails closed when trusted IP context is missing and never calls Supabase', async (t) => {
  const originalFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = originalFetch; });
  let calls = 0;
  globalThis.fetch = async () => { calls += 1; throw new Error('unexpected call'); };
  const handler = makeBookingHandler('booking_public_request_stay');
  const response = await handler(new Request('https://site.test/.netlify/functions/booking-stay-request', {
    method: 'POST', headers: { 'content-type': 'application/json', 'x-forwarded-for': '203.0.113.7' }, body: JSON.stringify({ p_slug: 'demo' }),
  }), {});
  assert.equal(response.status, 503);
  assert.equal(calls, 0);
});

test('fails closed if the limiter cannot be confirmed', async (t) => {
  const originalFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = originalFetch; });
  let calls = 0;
  globalThis.fetch = async () => {
    calls += 1;
    return new Response('database unavailable', { status: 500 });
  };
  const handler = makeBookingHandler('booking_public_request_appointment');
  const response = await handler(new Request('https://site.test/.netlify/functions/booking-appointment-request', {
    method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ p_slug: 'demo' }),
  }), { ip: '203.0.113.7' });
  assert.equal(response.status, 503);
  assert.equal(calls, 1);
});
