/* Pure layout helpers shared by the isolated TV composition lab and Node tests. */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.TVCompositionCore = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  const MIN = 8;
  const clamp = (value, min, max) => Math.min(max, Math.max(min, Number(value) || 0));
  function safeVideoUrl(value) {
    let url;
    try { url = new URL(String(value || '').trim()); } catch { return null; }
    if (url.protocol !== 'https:') return null;
    const host = url.hostname.toLowerCase().replace(/^www\./, '');
    if (['youtu.be', 'youtube.com', 'm.youtube.com', 'youtube-nocookie.com'].includes(host)) {
      let id = '';
      if (host === 'youtu.be') id = url.pathname.split('/').filter(Boolean)[0] || '';
      else if (url.pathname === '/watch') id = url.searchParams.get('v') || '';
      else id = url.pathname.match(/^\/(?:embed|shorts)\/([A-Za-z0-9_-]{11})/)?.[1] || '';
      return /^[A-Za-z0-9_-]{11}$/.test(id) ? `https://www.youtube-nocookie.com/embed/${id}` : null;
    }
    return /\.(mp4|webm|ogv|ogg)$/i.test(url.pathname) ? url.href : null;
  }
  function normalizeModule(input, index = 0, canvasAspect = 16 / 9) {
    const m = input && typeof input === 'object' ? input : {};
    const type = ['catalog', 'media', 'video', 'clock', 'text', 'orders'].includes(m.type) ? m.type : 'text';
    let w = clamp(m.w ?? 28, MIN, 100), h = clamp(m.h ?? 28, MIN, 100);
    const ratio = Number(m.ratio) > 0 ? Number(m.ratio) : 16 / 9;
    canvasAspect = Number(canvasAspect) > 0 ? Number(canvasAspect) : 16 / 9;
    if (type === 'media' && m.lockRatio !== false) {
      const heightPerWidth = canvasAspect / ratio;
      if (m.lockedAxis === 'height') w = h / heightPerWidth;
      else h = w * heightPerWidth;
      const scale = Math.min(1, 100 / w, 100 / h);
      w *= scale; h *= scale;
    }
    w = Math.min(w, 100); h = Math.min(h, 100);
    const videoUrl = type === 'video' ? (safeVideoUrl(m.videoUrl) || '') : '';
    return {
      id: String(m.id || `box-${index + 1}`).slice(0, 80), type,
      x: clamp(m.x ?? index * 3, 0, 100 - w), y: clamp(m.y ?? index * 3, 0, 100 - h), w, h,
      title: String(m.title || '').slice(0, 100), contentId: String(m.contentId || '').slice(0, 100),
      ratio, lockRatio: type === 'media' ? m.lockRatio !== false : false,
      lockedAxis: m.lockedAxis === 'height' ? 'height' : 'width',
      videoUrl, videoMuted: m.videoMuted !== false, mediaFit: m.mediaFit === 'cover' ? 'cover' : 'contain',
      z: Math.floor(clamp(m.z ?? index + 1, 1, 1000))
    };
  }
  function normalizeLayout(layout, canvasAspect = 16 / 9) {
    const source = layout && typeof layout === 'object' ? layout : {};
    const modules = Array.isArray(source.modules) ? source.modules.slice(0, 30).map((m, i) => normalizeModule(m, i, canvasAspect)) : [];
    const ids = new Set();
    for (const m of modules) { if (ids.has(m.id)) throw new Error('IDs de módulos duplicados'); ids.add(m.id); }
    return { version: 1, modules };
  }
  function moveModule(module, x, y, canvasAspect = 16 / 9) {
    const m = normalizeModule(module, 0, canvasAspect);
    return { ...m, x: clamp(x, 0, 100 - m.w), y: clamp(y, 0, 100 - m.h) };
  }
  function resizeModule(module, w, h, anchor = 'se', canvasAspect = 16 / 9, preferredAxis = null) {
    const m = normalizeModule(module, 0, canvasAspect);
    canvasAspect = Number(canvasAspect) > 0 ? Number(canvasAspect) : 16 / 9;
    w = clamp(w, MIN, 100); h = clamp(h, MIN, 100);
    if (m.type === 'media' && m.lockRatio) {
      const heightPerWidth = canvasAspect / m.ratio;
      const axis = preferredAxis === 'height' || preferredAxis === 'width'
        ? preferredAxis : (Math.abs(w - m.w) >= Math.abs(h - m.h) / heightPerWidth ? 'width' : 'height');
      m.lockedAxis = axis;
      const minWidth = Math.max(MIN, MIN / heightPerWidth);
      const maxWidth = Math.min(100, 100 / heightPerWidth);
      w = clamp(axis === 'width' ? w : h / heightPerWidth, minWidth, maxWidth);
      h = w * heightPerWidth;
    } else {
      w = clamp(w, MIN, 100); h = clamp(h, MIN, 100);
    }
    const x = anchor.includes('w') ? m.x + m.w - w : m.x;
    const y = anchor.includes('n') ? m.y + m.h - h : m.y;
    return { ...m, x: clamp(x, 0, 100 - w), y: clamp(y, 0, 100 - h), w, h };
  }
  function dimensionBounds(module, key, canvasAspect = 16 / 9) {
    const m = normalizeModule(module, 0, canvasAspect);
    if ((key === 'w' || key === 'h') && m.type === 'media' && m.lockRatio) {
      const factor = canvasAspect / m.ratio;
      if (key === 'w') return { min: Math.max(MIN, MIN / factor), max: Math.min(100, 100 / factor) };
      return { min: Math.max(MIN, MIN * factor), max: Math.min(100, 100 * factor) };
    }
    if (key === 'w' || key === 'h') return { min: MIN, max: 100 };
    if (key === 'x') return { min: 0, max: 100 - m.w };
    if (key === 'y') return { min: 0, max: 100 - m.h };
    throw new Error('Dimensão inválida');
  }
  function resizeDimension(module, key, value, canvasAspect = 16 / 9) {
    const m = normalizeModule(module, 0, canvasAspect);
    if (key === 'w') return resizeModule(m, value, m.h, 'se', canvasAspect, 'width');
    if (key === 'h') return resizeModule(m, m.w, value, 'se', canvasAspect, 'height');
    throw new Error('A dimensão deve ser w ou h');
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
  return { MIN, clamp, safeVideoUrl, normalizeModule, normalizeLayout, moveModule, resizeModule, resizeDimension, dimensionBounds, storageKey, loadLayout, saveLayout };
});
