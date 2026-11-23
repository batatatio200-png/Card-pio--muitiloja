const assert = require('node:assert/strict');
const proximity = require('../partner-proximity-client.js');
assert.equal(typeof proximity.renderNearbySection, 'function');

(async () => {
  const context = proximity.readQrContext('?loja=tiobatata&mesa=7&origem=praia-bertioga');
  assert.equal(context.storeSlug, 'tiobatata');
  assert.equal(context.table, '7');
  assert.equal(context.originKey, 'praia-bertioga');

  let args;
  const fakeDb = { rpc: async (name, payload) => { args = { name, payload }; return { data: [{ partner_type: 'hosted_store' }], error: null }; } };
  const result = await proximity.loadNearby(fakeDb, '?loja=tiobatata&mesa=7&origem=praia-bertioga');
  assert.equal(result.partners.length, 1);
  assert.equal(result.context.table, '7', 'the QR table context must survive the RPC response merge');
  assert.equal(result.context.originKey, 'praia-bertioga');
  assert.equal(args.name, 'get_qr_nearby_partners');
  assert.equal(proximity.trackingPath('?loja=tiobatata&mesa=7&origem=praia-bertioga', 'synthetic-token'), 'track.html?token=synthetic-token&loja=tiobatata&mesa=7&origem=praia-bertioga');
  assert.equal(proximity.trackingPath('?loja=tiobatata&origem=bad%2Fpin', 'synthetic-token'), 'track.html?token=synthetic-token&loja=tiobatata&origem=bad%2Fpin', 'explicit malformed origin must stay explicit and fail closed on tracking');
  assert.equal(args.name, 'get_qr_nearby_partners');
  assert.deepEqual(args.payload, { p_store_slug: 'tiobatata', p_origin_key: 'praia-bertioga', p_radius_km: 25, p_limit: 12 });
  assert.equal(Object.keys(args.payload).some(key => /latitude|longitude|gps/i.test(key)), false);

  let calls = 0;
  const countDb = { rpc: async () => { calls += 1; return { data: [], error: null }; } };
  assert.equal((await proximity.loadNearby(countDb, '?loja=tiobatata&origem=bad%2Fpin')).partners.length, 0);
  assert.equal(calls, 0, 'malformed explicit QR origins must not fall back to the store default');
  assert.equal((await proximity.loadNearbyForStore(countDb, 'tiobatata', '')).partners.length, 0);
  assert.equal(calls, 0, 'empty explicit origins must fail closed');

  assert.equal(proximity.catalogPath({ partner_type: 'hosted_store', catalog_slug: 'partner-abc' }), '/web.html?loja=partner-abc');
  assert.equal(proximity.catalogPath({ partner_type: 'hosted_store', catalog_slug: '../private' }), null);
  assert.equal(proximity.externalDestination({ partner_type: 'external', destination_url: 'https://example.com/path' }), 'https://example.com/path');
  assert.equal(proximity.externalDestination({ partner_type: 'external', destination_url: 'javascript:alert(1)' }), null);
  console.log('partner proximity client tests passed');
})().catch(error => { console.error(error); process.exitCode = 1; });
