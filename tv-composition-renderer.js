/* Isolated TV composition renderer. No data fetching, storage, or production wiring. */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.TVCompositionRenderer = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  const TYPES = new Set(['catalog', 'image', 'video', 'clock', 'text', 'queue']);
  const MAX_MODULES = 30;
  const MAX_TEXT = 500;
  const DEFAULTS = Object.freeze({ background: '#101827', text: '#f5f7fa' });

  function validColor(value, fallback) {
    return typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value) ? value : fallback;
  }
  function safeText(value, max = MAX_TEXT) {
    return typeof value === 'string' ? value.slice(0, max) : '';
  }
  function safeHttpsUrl(value, hosts) {
    if (typeof value !== 'string' || value.length > 2048) return null;
    try {
      const u = new URL(value);
      if (u.protocol !== 'https:' || u.username || u.password || u.port) return null;
      const host = u.hostname.toLowerCase();
      if (!hosts.some(h => host === h || host.endsWith('.' + h))) return null;
      return u.href;
    } catch (_) { return null; }
  }
  function safeAssetUrl(value, assetHosts) {
    const allow = Array.isArray(assetHosts) ? assetHosts.map(x => String(x).toLowerCase()).filter(Boolean) : [];
    return safeHttpsUrl(value, allow);
  }
  function videoSource(value, videoHosts) {
    const allowed = Array.isArray(videoHosts) ? videoHosts.map(x => String(x).toLowerCase()).filter(Boolean) : [];
    const url = safeHttpsUrl(value, allowed);
    if (!url) return null;
    const u = new URL(url);
    if (u.hostname === 'youtu.be') {
      const id = u.pathname.split('/').filter(Boolean)[0];
      return /^[A-Za-z0-9_-]{11}$/.test(id || '') ? { kind: 'youtube', src: 'https://www.youtube-nocookie.com/embed/' + id } : null;
    }
    if (u.hostname === 'youtube.com' || u.hostname === 'www.youtube.com' || u.hostname === 'm.youtube.com') {
      const id = u.pathname === '/watch' ? u.searchParams.get('v') : (u.pathname.startsWith('/embed/') ? u.pathname.split('/')[2] : '');
      return /^[A-Za-z0-9_-]{11}$/.test(id || '') ? { kind: 'youtube', src: 'https://www.youtube-nocookie.com/embed/' + id } : null;
    }
    if (u.hostname === 'vimeo.com' || u.hostname === 'www.vimeo.com') {
      const id = u.pathname.split('/').filter(Boolean)[0];
      return /^\d{5,12}$/.test(id || '') ? { kind: 'vimeo', src: 'https://player.vimeo.com/video/' + id } : null;
    }
    if (!/\.(mp4|webm|ogv|ogg)(?:$)/i.test(u.pathname)) return null;
    return { kind: 'file', src: url };
  }
  function normalizedLayout(input) {
    if (!input || typeof input !== 'object' || !Array.isArray(input.modules) || input.modules.length > MAX_MODULES) return null;
    const ids = new Set();
    const modules = [];
    for (const item of input.modules) {
      if (!item || typeof item !== 'object' || !TYPES.has(item.type) || typeof item.id !== 'string' || !/^[\w-]{1,80}$/.test(item.id) || ids.has(item.id)) return null;
      ids.add(item.id);
      const nums = ['x', 'y', 'w', 'h'].map(k => item[k]);
      if (!nums.every(n => typeof n === 'number' && Number.isFinite(n)) || item.x < 0 || item.y < 0 || item.w < 8 || item.h < 8 || item.w > 100 || item.h > 100 || item.x + item.w > 100 || item.y + item.h > 100) return null;
      const z = item.z === undefined ? modules.length : item.z;
      if (!Number.isInteger(z) || z < 0 || z > 100) return null;
      const m = { id: item.id, type: item.type, x: item.x, y: item.y, w: item.w, h: item.h, z };
      if (['text', 'queue'].includes(m.type)) m.title = safeText(item.title, 80);
      if (m.type === 'text') m.text = safeText(item.text);
      if (m.type === 'image') {
        m.src = typeof item.src === 'string' ? item.src : '';
        m.fit = item.fit === 'cover' ? 'cover' : 'contain';
        m.alt = safeText(item.alt, 160);
      }
      if (m.type === 'video') { m.src = typeof item.src === 'string' ? item.src : ''; m.muted = item.muted !== false; m.controls = item.controls !== false; }
      modules.push(m);
    }
    return { version: 1, modules, background: validColor(input.background, DEFAULTS.background), textColor: validColor(input.textColor, DEFAULTS.text), queueEnabled: input.queueEnabled === true };
  }
  function makeElement(doc, tag, cls, text) {
    const node = doc.createElement(tag);
    if (cls) node.className = cls;
    if (text != null) node.textContent = text;
    return node;
  }
  function render(container, options) {
    const opts = options && typeof options === 'object' ? options : {};
    if (!container || !container.ownerDocument) throw new TypeError('Container DOM is required');
    const doc = container.ownerDocument;
    const layout = normalizedLayout(opts.layout);
    const enabled = layout && opts.enabled !== false;
    const data = opts.data && typeof opts.data === 'object' ? opts.data : {};
    const assets = Array.isArray(opts.assetHosts) ? opts.assetHosts : [];
    const videos = Array.isArray(opts.videoHosts) ? opts.videoHosts : [];
    const queueOptIn = opts.queueEnabled === true && layout.queueEnabled === true;
    const cleanup = [];
    container.replaceChildren();
    container.classList.add('tv-composition-viewport');
    container.style.cssText = 'position:relative;overflow:hidden;width:100%;height:100%;min-height:1px;contain:layout paint;';
    const fallback = () => {
      const note = makeElement(doc, 'div', 'tv-composition-fallback', 'A composição da TV não está disponível. Exibindo conteúdo padrão.');
      note.style.cssText = 'position:absolute;inset:0;display:grid;place-items:center;padding:2rem;text-align:center;background:#101827;color:#f5f7fa;font:600 1.2rem system-ui,sans-serif;';
      container.append(note);
    };
    if (!layout) { fallback(); return { ok: false, reason: 'invalid-layout', destroy() { container.replaceChildren(); } }; }
    if (!enabled) { fallback(); return { ok: false, reason: 'disabled', destroy() { container.replaceChildren(); } }; }
    container.style.backgroundColor = layout.background;
    container.style.color = layout.textColor;
    const updateTime = new Set();
    for (const m of layout.modules) {
      const box = makeElement(doc, 'section', 'tv-composition-module');
      box.dataset.moduleId = m.id;
      box.dataset.moduleType = m.type;
      box.setAttribute('aria-label', safeText(m.title || m.type, 100));
      box.style.cssText = `position:absolute;left:${m.x}%;top:${m.y}%;width:${m.w}%;height:${m.h}%;z-index:${m.z};overflow:hidden;box-sizing:border-box;`;
      if (m.type === 'catalog') {
        const list = makeElement(doc, 'div', 'tv-composition-catalog');
        list.style.cssText = 'width:100%;height:100%;overflow:hidden;display:grid;grid-template-columns:repeat(auto-fit,minmax(min(12rem,100%),1fr));align-content:start;gap:.5rem;padding:.5rem;box-sizing:border-box;font:16px system-ui,sans-serif;';
        const products = Array.isArray(data.products) ? data.products.slice(0, 100) : [];
        for (const p of products) {
          if (!p || typeof p !== 'object') continue;
          const card = makeElement(doc, 'div', 'tv-composition-product');
          card.style.cssText = 'padding:.55rem;border-radius:.5rem;background:#ffffff18;';
          const name = makeElement(doc, 'strong', '', safeText(p.name, 120));
          const price = makeElement(doc, 'span', '', safeText(String(p.price ?? ''), 40));
          price.style.cssText = 'display:block;margin-top:.25rem;';
          card.append(name, price);
          list.append(card);
        }
        if (!products.length) list.append(makeElement(doc, 'div', '', 'Cardápio indisponível no momento.'));
        box.append(list);
      } else if (m.type === 'image') {
        const src = safeAssetUrl(m.src, assets);
        if (!src) box.append(makeElement(doc, 'div', 'tv-composition-empty', 'Imagem indisponível'));
        else {
          const image = makeElement(doc, 'img'); image.src = src; image.alt = m.alt; image.loading = 'lazy';
          image.style.cssText = `width:100%;height:100%;object-fit:${m.fit};display:block;`;
          box.append(image);
        }
      } else if (m.type === 'video') {
        const src = videoSource(m.src, videos);
        if (!src) box.append(makeElement(doc, 'div', 'tv-composition-empty', 'Vídeo indisponível'));
        else {
          const wrapper = makeElement(doc, 'div'); wrapper.style.cssText = 'width:100%;height:100%;position:relative;background:#000;';
          let player;
          if (src.kind === 'file') {
            player = makeElement(doc, 'video'); player.src = src.src; player.loop = true; player.playsInline = true; player.autoplay = true; player.muted = m.muted !== false; player.controls = m.controls !== false; player.style.cssText = 'width:100%;height:100%;object-fit:contain;';
            if (player.muted) player.muted = true; // default is muted; user may opt out, subject to browser autoplay policy.
            const p = player.play(); if (p && typeof p.catch === 'function') p.catch(() => {});
          } else {
            player = makeElement(doc, 'iframe'); player.title = 'Vídeo'; player.src = src.src + '?autoplay=1&mute=' + (m.muted === false ? '0' : '1') + '&playsinline=1&controls=' + (m.controls === false ? '0' : '1');
            player.setAttribute('sandbox', 'allow-scripts allow-same-origin allow-presentation'); player.setAttribute('allow', 'autoplay; encrypted-media; picture-in-picture'); player.referrerPolicy = 'strict-origin-when-cross-origin';
            player.style.cssText = 'width:100%;height:100%;border:0;';
          }
          const sound = makeElement(doc, 'button', 'tv-composition-sound', 'Ativar som'); sound.type = 'button'; sound.setAttribute('aria-label', 'Ativar som do vídeo');
          sound.style.cssText = 'position:absolute;right:.6rem;bottom:.6rem;padding:.5rem .75rem;background:#111d;color:#fff;border:1px solid #fff8;border-radius:.35rem;cursor:pointer;';
          let isMuted = true;
          sound.addEventListener('click', () => {
            isMuted = !isMuted;
            if (player.tagName.toLowerCase() === 'video') { player.muted = isMuted; const p = player.play(); if (p && typeof p.catch === 'function') p.catch(() => {}); }
            else { player.src = src.src + '?autoplay=1&mute=' + (isMuted ? '1' : '0') + '&playsinline=1'; }
            sound.textContent = isMuted ? 'Ativar som' : 'Silenciar';
            sound.setAttribute('aria-label', isMuted ? 'Ativar som do vídeo' : 'Silenciar vídeo');
          });
          cleanup.push(() => { if (player.tagName.toLowerCase() === 'video') { player.pause(); player.removeAttribute('src'); player.load(); } else player.removeAttribute('src'); });
          // Sound starts muted; the explicit control is the only way to enable it.
          wrapper.append(player, sound); box.append(wrapper);
        }
      } else if (m.type === 'clock') {
        const clock = makeElement(doc, 'time', 'tv-composition-clock');
        clock.style.cssText = 'display:grid;place-items:center;width:100%;height:100%;font:800 clamp(1.5rem,5vw,5rem) system-ui,sans-serif;';
        const tick = () => { const now = new Date(); clock.dateTime = now.toISOString(); clock.textContent = new Intl.DateTimeFormat(opts.locale || 'pt-BR', { hour: '2-digit', minute: '2-digit' }).format(now); };
        tick(); updateTime.add(tick); box.append(clock);
      } else if (m.type === 'text') {
        const copy = makeElement(doc, 'div', 'tv-composition-text', m.text);
        copy.style.cssText = 'display:grid;place-items:center;width:100%;height:100%;padding:.75rem;box-sizing:border-box;text-align:center;overflow:hidden;overflow-wrap:anywhere;font:600 clamp(1rem,2.6vw,2.5rem) system-ui,sans-serif;'; box.append(copy);
      } else if (m.type === 'queue') {
        if (!queueOptIn) { box.append(makeElement(doc, 'div', 'tv-composition-empty', 'Fila de pedidos desativada')); }
        else {
          const queue = makeElement(doc, 'div', 'tv-composition-queue'); queue.style.cssText = 'width:100%;height:100%;overflow:hidden;padding:.6rem;box-sizing:border-box;font:16px system-ui,sans-serif;';
          queue.append(makeElement(doc, 'strong', '', safeText(m.title || 'Pedidos prontos', 80)));
          const orders = Array.isArray(data.queue) ? data.queue.slice(0, 30) : [];
          for (const o of orders) {
            if (!o || typeof o !== 'object') continue;
            const row = makeElement(doc, 'div', '', ''); row.style.cssText = 'padding:.4rem;margin-top:.35rem;background:#ffffff18;border-radius:.35rem;';
            row.textContent = 'Pedido #' + safeText(o.number, 20) + ' — ' + safeText(o.status, 50);
            queue.append(row);
          }
          if (!orders.length) queue.append(makeElement(doc, 'div', '', 'Fila indisponível no momento.'));
          box.append(queue);
        }
      }
      container.append(box);
    }
    const timer = updateTime.size ? setInterval(() => updateTime.forEach(fn => fn()), 1000) : null;
    let destroyed = false;
    return { ok: true, reason: null, destroy() { if (destroyed) return; destroyed = true; if (timer) clearInterval(timer); cleanup.forEach(fn => fn()); container.replaceChildren(); } };
  }
  return Object.freeze({ render, normalizedLayout, safeAssetUrl, videoSource });
});
