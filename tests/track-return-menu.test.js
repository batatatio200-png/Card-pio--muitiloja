const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync(new URL('../track.html', `file://${__dirname}/`), 'utf8');
const start = html.indexOf('function setReturnToMenu(');
const end = html.indexOf('\n    async function refresh()', start);
assert.notEqual(start, -1, 'return-to-menu function exists');
assert.notEqual(end, -1, 'return-to-menu function boundary exists');
const source = html.slice(start, end);

function run({search, slug, receipt} = {}) {
  const classes = new Set(['hidden']);
  const hintClasses = new Set(['hidden']);
  const link = {
    classList: { add: x => classes.add(x), remove: x => classes.delete(x) },
    removeAttribute(name) { delete this[name]; },
  };
  const hint = { classList: { add: x => hintClasses.add(x), remove: x => hintClasses.delete(x) } };
  const context = vm.createContext({
    URL,
    URLSearchParams,
    location: { origin: 'https://shop.example', search: search || '' },
    document: { getElementById(id) { return id === 'returnToMenu' ? link : hint; } },
  });
  vm.runInContext(source, context);
  context.setReturnToMenu(slug, receipt);
  return { link, classes, hintClasses };
}

test('regular order opens only the store menu in a separate tab; valid QR origin remains', () => {
  const { link, classes, hintClasses } = run({
    search: '?token=tracking-secret&origem=Praia-01',
    slug: 'Tio-Batata',
    receipt: { fulfillment: 'delivery' },
  });
  const u = new URL(link.href);
  assert.equal(u.pathname, '/web.html');
  assert.equal(u.searchParams.get('loja'), 'tio-batata');
  assert.equal(u.searchParams.get('origem'), 'praia-01');
  assert.equal(u.searchParams.has('token'), false);
  assert.equal(u.searchParams.has('comanda'), false);
  assert.equal(link.target, '_blank');
  assert.equal(link.rel, 'noopener noreferrer');
  assert.equal(classes.has('hidden'), false);
  assert.equal(hintClasses.has('hidden'), false);
});

test('table order preserves its table number from the receipt, not a bearer token', () => {
  const { link } = run({
    search: '?origem=quiosque-7&comanda=private-session-key&token=track-key',
    slug: 'loja-demo',
    receipt: { fulfillment: 'table', table_number: '12' },
  });
  const u = new URL(link.href);
  assert.equal(u.searchParams.get('mesa'), '12');
  assert.equal(u.searchParams.get('origem'), 'quiosque-7');
  assert.equal(u.searchParams.has('comanda'), false);
  assert.equal(u.searchParams.has('token'), false);
});

test('avulsa comanda return never forwards its restricted session token', () => {
  const { link } = run({
    search: '?comanda=secret-session&token=order-token',
    slug: 'loja-demo',
    receipt: { fulfillment: 'pickup' },
  });
  const u = new URL(link.href);
  assert.equal(u.searchParams.get('loja'), 'loja-demo');
  assert.equal(u.searchParams.has('comanda'), false);
  assert.equal(u.searchParams.has('token'), false);
  assert.equal(u.searchParams.has('mesa'), false);
});

test('invalid QR origin is dropped and invalid store slug hides the link', () => {
  const result = run({ search: '?origem=bad_key', slug: 'bad/slug' });
  assert.equal(result.classes.has('hidden'), true);
  assert.equal(result.hintClasses.has('hidden'), true);
  assert.equal(result.link.href, undefined);
  const validSlug = run({ search: '?origem=bad_key', slug: 'valid-store' });
  assert.equal(new URL(validSlug.link.href).searchParams.has('origem'), false);
});
