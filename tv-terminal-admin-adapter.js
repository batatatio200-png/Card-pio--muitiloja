/* Isolated per-terminal ADM adapter. The only permitted writes are the allowlisted RPC. */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.TVTerminalAdminAdapterV2 = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  const TYPES = new Set(['catalog', 'clock', 'text']);
  const KEYS = new Set(['id', 'type', 'x', 'y', 'w', 'h', 'z', 'title']);
  const LOAD_RPC = 'get_tv_terminal_composition_admin';
  const SAVE_RPC = 'save_tv_terminal_composition_admin';
  const clone = value => JSON.parse(JSON.stringify(value));
  const emptyLayout = () => ({ version: 1, modules: [] });

  function parseFiniteNumber(value, previous, label = 'Value') {
    if (typeof value !== 'string' || value.trim() === '') throw new Error(`${label} is required.`);
    const parsed = Number(value);
    if (!Number.isFinite(parsed)) throw new Error(`${label} must be finite.`);
    return parsed;
  }
  function validateLayout(layout) {
    if (!layout || typeof layout !== 'object' || Array.isArray(layout) || layout.version !== 1 || !Array.isArray(layout.modules) || layout.modules.length > 30 || Object.keys(layout).some(k => !['version', 'modules'].includes(k))) throw new Error('Invalid composition.');
    const ids = new Set();
    for (const m of layout.modules) {
      if (!m || typeof m !== 'object' || Array.isArray(m) || Object.keys(m).some(k => !KEYS.has(k)) || Object.keys(m).length !== KEYS.size || [...KEYS].some(k => !Object.hasOwn(m, k))) throw new Error('Module fields are incomplete or not allowed.');
      if (typeof m.id !== 'string' || !/^[A-Za-z0-9_-]{1,80}$/.test(m.id) || ids.has(m.id)) throw new Error('Module ID is invalid or duplicated.');
      ids.add(m.id);
      if (!TYPES.has(m.type) || typeof m.title !== 'string' || m.title.length > 100) throw new Error('Module type or title is invalid.');
      for (const k of ['x', 'y', 'w', 'h', 'z']) if (typeof m[k] !== 'number' || !Number.isFinite(m[k]) || m[k] < 0 || m[k] > 1000) throw new Error('Position or dimensions are invalid.');
      if (m.w < 8 || m.h < 8 || m.w > 100 || m.h > 100 || m.x + m.w > 100 || m.y + m.h > 100 || m.z < 1 || m.z > 1000 || !Number.isInteger(m.z)) throw new Error('Position or dimensions are out of range.');
    }
    return clone(layout);
  }
  function unwrap(result) {
    if (!result || result.error) {
      const error = new Error(result?.error?.message || 'Request failed.');
      error.code = result?.error?.code;
      error.isConflict = error.code === '40001';
      throw error;
    }
    return result.data;
  }
  class TerminalLayoutAdapter {
    constructor(client, storeId, getCurrentStoreId = () => storeId) {
      if (!client || typeof client.from !== 'function' || typeof client.rpc !== 'function') throw new Error('Invalid Supabase client.');
      if (!storeId) throw new Error('Store is required.');
      this.client = client;
      this.storeId = String(storeId);
      this.getCurrentStoreId = getCurrentStoreId;
      this.terminal = null;
      this.version = null;
      this.layout = null;
      this.savedLayout = null;
      this.dirty = false;
      this.selectionGeneration = 0;
      this.editGeneration = 0;
      this.saving = false;
    }
    assertStore() {
      if (String(this.getCurrentStoreId() || '') !== this.storeId) throw new Error('Store changed; reload the editor before continuing.');
    }
    async listTerminals() {
      this.assertStore();
      const storeId = this.storeId;
      const result = await this.client.from('store_tv_terminals')
        .select('id,terminal_name,paired_at,last_seen_at,created_at,is_active')
        .eq('store_id', storeId).eq('is_active', true).not('paired_at', 'is', null)
        .order('created_at', { ascending: true });
      this.assertStore();
      return (unwrap(result) || []).filter(row => row && row.id && row.paired_at && row.is_active !== false);
    }
    async selectTerminal(terminalId) {
      this.assertStore();
      if (!terminalId) throw new Error('Select a terminal.');
      if (this.saving) throw new Error('Wait for the current save to finish before switching terminals.');
      const generation = ++this.selectionGeneration;
      const storeId = this.storeId;
      const data = unwrap(await this.client.rpc(LOAD_RPC, { p_terminal_id: terminalId }));
      this.assertStore();
      if (generation !== this.selectionGeneration) return { stale: true, ...this.snapshot() };
      if (!data || !Number.isInteger(Number(data.version)) || Number(data.version) < 0) throw new Error('Invalid composition response.');
      const layout = validateLayout(data.layout);
      this.terminal = { id: String(terminalId), storeId };
      this.version = Number(data.version);
      this.layout = layout;
      this.savedLayout = JSON.stringify(layout);
      this.dirty = false;
      this.editGeneration++;
      return this.snapshot();
    }
    cancelPendingSelection() { this.selectionGeneration++; }
    setLayout(layout) {
      this.assertStore();
      if (!this.terminal) throw new Error('Select a terminal before editing.');
      if (this.terminal.storeId !== this.storeId) throw new Error('Selected terminal belongs to a different store.');
      this.layout = validateLayout(layout);
      this.editGeneration++;
      this.dirty = JSON.stringify(this.layout) !== this.savedLayout;
      return this.snapshot();
    }
    snapshot() {
      return { terminal: this.terminal ? { ...this.terminal } : null, version: this.version, layout: this.layout ? clone(this.layout) : null, dirty: this.dirty, saving: this.saving };
    }
    async save() {
      this.assertStore();
      if (!this.terminal || !this.layout) throw new Error('No terminal selected.');
      if (this.saving) throw new Error('A save is already in progress.');
      if (!this.dirty) return { ...this.snapshot(), saved: false };
      const terminal = { ...this.terminal };
      const expectedVersion = this.version;
      const editGeneration = this.editGeneration;
      const payload = validateLayout(this.layout);
      this.saving = true;
      try {
        const data = unwrap(await this.client.rpc(SAVE_RPC, {
          p_terminal_id: terminal.id,
          p_expected_version: expectedVersion,
          p_layout: payload
        }));
        this.assertStore();
        if (this.terminal?.id !== terminal.id || this.terminal?.storeId !== terminal.storeId) throw new Error('Selection changed while save was in progress; reload before continuing.');
        if (!data || !Number.isInteger(Number(data.version)) || Number(data.version) <= expectedVersion) throw new Error('Invalid save response.');
        this.version = Number(data.version);
        this.savedLayout = JSON.stringify(payload);
        // Edits made after the request started remain dirty and are never marked saved.
        this.dirty = this.editGeneration !== editGeneration || JSON.stringify(this.layout) !== this.savedLayout;
        return { ...this.snapshot(), saved: true, updated_at: data.updated_at || null };
      } finally { this.saving = false; }
    }
    async reloadDiscardingDraft() {
      if (!this.terminal) throw new Error('No terminal selected.');
      const id = this.terminal.id;
      return this.selectTerminal(id);
    }
  }
  return { TerminalLayoutAdapter, validateLayout, emptyLayout, parseFiniteNumber, LOAD_RPC, SAVE_RPC };
});