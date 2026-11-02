'use strict';
const assert = require('node:assert/strict');
const { TerminalLayoutAdapter, validateLayout } = require('./tv-terminal-admin-adapter');
const valid = { version: 1, modules: [{ id: 'catalog-main', type: 'catalog', x: 0, y: 0, w: 55, h: 100, z: 1, title: 'Cardápio' }] };
function makeClient({ list = [], load = { version: 0, layout: { version: 1, modules: [] } }, save = { version: 1 }, failSave = null } = {}) {
  const calls = [];
  const client = {
    from(table) {
      calls.push(['from', table]);
      const query = {
        select(fields) { calls.push(['select', fields]); return this; },
        eq(key, value) { calls.push(['eq', key, value]); return this; },
        not(key, op, value) { calls.push(['not', key, op, value]); return this; },
        order(key, opts) { calls.push(['order', key, opts]); return Promise.resolve({ data: list, error: null }); }
      };
      return query;
    },
    async rpc(name, args) {
      calls.push(['rpc', name, args]);
      if (name === 'get_tv_terminal_composition_admin') return { data: load, error: null };
      if (failSave) return { data: null, error: failSave };
      return { data: save, error: null };
    }
  };
  return { client, calls };
}
(async () => {
  assert.throws(() => validateLayout({ ...valid, extra: true }), /inválida/);
  assert.throws(() => validateLayout({ version: 1, modules: [{ ...valid.modules[0], videoUrl: 'https://example.com/a.mp4' }] }), /campos não permitidos/);
  assert.throws(() => validateLayout({ version: 1, modules: [{ ...valid.modules[0], type: 'orders' }] }), /Tipo/);
  assert.throws(() => validateLayout({ version: 1, modules: [valid.modules[0], valid.modules[0]] }), /duplicado/);

  const fake = makeClient({ list: [{ id: 'terminal-1', paired_at: '2026-11-02T00:00:00Z', is_active: true }, { id: 'unpaired', paired_at: null, is_active: true }] });
  const adapter = new TerminalLayoutAdapter(fake.client, 'store-1');
  const terminals = await adapter.listTerminals();
  assert.equal(terminals.length, 1);
  assert.equal(fake.calls.some(c => c[0] === 'upsert' || c[0] === 'insert' || c[0] === 'update'), false);
  const initial = await adapter.selectTerminal('terminal-1');
  assert.equal(initial.version, 0);
  assert.equal(initial.dirty, false);
  const dirty = adapter.setLayout(valid);
  assert.equal(dirty.dirty, true);
  assert.equal((await adapter.save()).version, 1);
  assert.equal(adapter.snapshot().dirty, false);
  const saveCall = fake.calls.find(c => c[0] === 'rpc' && c[1] === 'save_tv_terminal_composition_admin');
  assert.equal(saveCall[2].p_expected_version, 0);
  assert.equal(saveCall[2].p_terminal_id, 'terminal-1');
  assert.equal(saveCall[2].p_layout.modules[0].type, 'catalog');

  const conflictFake = makeClient({ failSave: { code: '40001', message: 'conflict' } });
  const conflicted = new TerminalLayoutAdapter(conflictFake.client, 'store-1');
  await conflicted.selectTerminal('terminal-1');
  conflicted.setLayout(valid);
  await assert.rejects(() => conflicted.save(), err => err.isConflict === true && err.code === '40001');
  assert.equal(conflicted.snapshot().dirty, true, 'conflict must preserve unsaved edits');
  console.log('PASS: validation, terminal listing, select, unsaved edits, RPC save/version, conflict preservation; no direct writes');
})().catch(err => { console.error(err); process.exitCode = 1; });
