/* Pure layout helpers shared by the isolated TV composition lab and Node tests. */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.TVCompositionCore = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  const MIN = 8;
  const clamp = (value, min, max) => Math.min(max, Math.max(min, Number(value) || 0));
  function normalizeModule(input, index = 0, canvasAspect = 16 / 9) {
    const m = input && typeof input === 'object' ? input : {};
    const type = ['catalog', 'media', 'clock', 'text'].includes(m.type) ? m.type : 'text';
    let w = clamp(m.w ?? 28, MIN, 100), h = clamp(m.h ?? 28, MIN, 100);
    const ratio = Number(m.ratio) > 0 ? Number(m.ratio) : 16 / 9;
    canvasAspect = Number(canvasAspect) > 0 ? Number(canvasAspect) : 16 / 9;
    if (type === 'media' && m.lockRatio !== false) {
      if (m.lockedAxis === 'height') w = h * ratio / canvasAspect;
      else h = w * canvasAspect / ratio;
      const scale = Math.min(1, 100 / w, 100 / h);
      w *= scale; h *= scale;
    }
    w = Math.min(w, 100); h = Math.min(h, 100);
    return {
      id: String(m.id || `box-${index + 1}`).slice(0, 80), type,
      x: clamp(m.x ?? index * 3, 0, 100 - w), y: clamp(m.y ?? index * 3, 0, 100 - h), w, h,
      title: String(m.title || '').slice(0, 100), contentId: String(m.contentId || '').slice(0, 100),
      ratio, lockRatio: type === 'media' ? m.lockRatio !== false : false,
      lockedAxis: m.lockedAxis === 'height' ? 'height' : 'width', z: Math.floor(clamp(m.z ?? index + 1, 1, 1000))
    };
  }
  function normalizeLayout(layout, canvasAspect = 16 / 9) {
    const source = layout && typeof layout === 'object' ? layout : {};
    const modules = Array.isArray(source.modules) ? source.modules.slice(0, 30).map((m, i) => normalizeModule(m, i, canvasAspect)) : [];
    const ids = new Set();
    for (const m of modules) { if (ids.has(m.id)) throw new Error('IDs de módulos duplicados'); ids.add(m.id); }
    return { version: 1, modules };
  }
  function moveModule(module, x, y) {
    const m = normalizeModule(module);
    return { ...m, x: clamp(x, 0, 100 - m.w), y: clamp(y, 0, 100 - m.h) };
  }
  function resizeModule(module, w, h, anchor = 'se', canvasAspect = 16 / 9) {
    const m = normalizeModule(module, 0, canvasAspect);
    canvasAspect = Number(canvasAspect) > 0 ? Number(canvasAspect) : 16 / 9;
    w = clamp(w, MIN, 100); h = clamp(h, MIN, 100);
    if (m.type === 'media' && m.lockRatio) {
      const heightPerWidth = canvasAspect / m.ratio;
      if (Math.abs(w - m.w) >= Math.abs(h - m.h) / heightPerWidth) { h = w * heightPerWidth; m.lockedAxis = 'width'; }
      else { w = h / heightPerWidth; m.lockedAxis = 'height'; }
    }
    w = clamp(w, MIN, 100); h = clamp(h, MIN, 100);
    const x = anchor.includes('w') ? m.x + m.w - w : m.x;
    const y = anchor.includes('n') ? m.y + m.h - h : m.y;
    return { ...m, x: clamp(x, 0, 100 - w), y: clamp(y, 0, 100 - h), w, h };
  }
  function storageKey(storeId, screenId) {
    if (!/^demo-store-(alpha|beta)$/.test(String(storeId)) || !/^demo-screen-(landscape|portrait)$/.test(String(screenId))) throw new Error('Apenas IDs fictícios de demonstração são aceitos');
    return `tv-composition-lab:v1:${storeId}:${screenId}`;
  }
  function loadLayout(storage, storeId, screenId, canvasAspect = 16 / 9) {
    const raw = storage.getItem(storageKey(storeId, screenId));
    if (!raw) return { version: 1, modules: [] };
    try { return normalizeLayout(JSON.parse(raw), canvasAspect); } catch { return { version: 1, modules: [] }; }
  }
  function saveLayout(storage, storeId, screenId, layout, canvasAspect = 16 / 9) {
    const normalized = normalizeLayout(layout, canvasAspect);
    storage.setItem(storageKey(storeId, screenId), JSON.stringify(normalized));
    return normalized;
  }
  return { MIN, clamp, normalizeModule, normalizeLayout, moveModule, resizeModule, storageKey, loadLayout, saveLayout };
});
