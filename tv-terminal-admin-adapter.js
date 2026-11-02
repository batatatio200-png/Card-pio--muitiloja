/* Isolated ADM adapter for terminal layouts. No direct table writes; server RPC only. */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.TVTerminalAdminAdapter = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  const ALLOWED_TYPES = new Set(['catalog', 'clock', 'text']);
  const KEYS = new Set(['id', 'type', 'x', 'y', 'w', 'h', 'z', 'title']);

  function validateLayout(layout) {
    if (!layout || typeof layout !== 'object' || Array.isArray(layout) || layout.version !== 1 || !Array.isArray(layout.modules) || layout.modules.length > 30) {
      throw new Error('Composição inválida: esperado version 1 e até 30 módulos.');
    }
    const ids = new Set();
    for (const m of layout.modules) {
      if (!m || typeof m !== 'object' || Array.isArray(m) || Object.keys(m).some(k => !KEYS.has(k))) throw new Error('Módulo contém campos não permitidos.');
      if (Object.keys(m).length !== KEYS.size || [...KEYS].some(k => !Object.hasOwn(m, k))) throw new Error('Módulo incompleto.');
      if (typeof m.id !== 'string' || !/^[A-Za-z0-9_-]{1,80}$/.test(m.id) || ids.has(m.id)) throw new Error('ID inválido ou duplicado.');
      ids.add(m.id);
      if (!ALLOWED_TYPES.has(m.type) || typeof m.title !== 'string' || m.title.length > 100) throw new Error('Tipo ou título de módulo inválido.');
      for (const k of ['x', 'y', 'w', 'h', 'z']) if (typeof m[k] !== 'number' || !Number.isFinite(m[k]) || m[k] < 0 || m[k] > 1000) throw new Error('Dimensão inválida.');
      if (m.w < 8 || m.h < 8 || m.w > 100 || m.h > 100 || m.x + m.w > 100 || m.y + m.h > 100 || m.z < 1 || m.z > 1000 || !Number.isInteger(m.z)) throw new Error('Posição ou dimensão fora dos limites.');
    }
    return JSON.parse(JSON.stringify(layout));
  }
  function unwrap(result) {
    if (result?.error) {
      const e = new Error(result.error.message || 'Falha na operação de composição.');
      e.code = result.error.code;
      if (e.code === '40001') e.isConflict = true;
      throw e;
    }
    return result?.data;
  }
  class TerminalLayoutAdapter {
    constructor(client, storeId) {
      if (!client || typeof client.from !== 'function' || typeof client.rpc !== 'function') throw new Error('Cliente Supabase inválido.');
      if (!storeId) throw new Error('Loja não informada.');
      this.client = client;
      this.storeId = storeId;
      this.terminal = null;
      this.version = null;
      this.savedLayout = null;
      this.layout = null;
      this.dirty = false;
    }
    async listTerminals() {
      const result = await this.client.from('store_tv_terminals')
        .select('id,terminal_name,paired_at,last_seen_at,created_at,is_active')
        .eq('store_id', this.storeId).eq('is_active', true).not('paired_at', 'is', null)
        .order('created_at', { ascending: true });
      const rows = unwrap(result) || [];
      return rows.filter(t => t && t.id && t.paired_at);
    }
    async selectTerminal(terminalId) {
      if (!terminalId) throw new Error('Selecione um terminal.');
      const result = unwrap(await this.client.rpc('get_tv_terminal_composition_admin', { p_terminal_id: terminalId }));
      if (!result || !Number.isInteger(Number(result.version)) || Number(result.version) < 0) throw new Error('Resposta de composição inválida.');
      const layout = validateLayout(result.layout);
      this.terminal = { id: terminalId };
      this.version = Number(result.version);
      this.layout = layout;
      this.savedLayout = JSON.stringify(layout);
      this.dirty = false;
      return this.snapshot();
    }
    setLayout(layout) {
      if (!this.terminal) throw new Error('Selecione um terminal antes de editar.');
      this.layout = validateLayout(layout);
      this.dirty = JSON.stringify(this.layout) !== this.savedLayout;
      return this.snapshot();
    }
    snapshot() {
      return { terminal: this.terminal ? { ...this.terminal } : null, version: this.version, layout: this.layout ? JSON.parse(JSON.stringify(this.layout)) : null, dirty: this.dirty };
    }
    async save() {
      if (!this.terminal) throw new Error('Nenhum terminal selecionado.');
      if (!this.dirty) return { ...this.snapshot(), saved: false };
      const payload = validateLayout(this.layout);
      const data = unwrap(await this.client.rpc('save_tv_terminal_composition_admin', {
        p_terminal_id: this.terminal.id,
        p_expected_version: this.version,
        p_layout: payload
      }));
      if (!data || !Number.isInteger(Number(data.version)) || Number(data.version) <= this.version) throw new Error('Resposta de salvamento inválida.');
      this.version = Number(data.version);
      this.savedLayout = JSON.stringify(payload);
      this.dirty = false;
      return { ...this.snapshot(), saved: true, updated_at: data.updated_at || null };
    }
  }
  return { validateLayout, TerminalLayoutAdapter };
});
