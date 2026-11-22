// TEST-ONLY staging config for draft PR #66; never merge into production.
window.APP_CONFIG = {
  SUPABASE_URL: "https://ejsiymcevzdxeefptvmq.supabase.co",
  SUPABASE_PUBLISHABLE_KEY: "sb_publishable__tqSzPccUEuhSAvo63h_7w_dMS2-Q0X",
  DEFAULT_STORE_SLUG: "preview-reservas-teste",
  TEST_ONLY: true
};

// This warning is intentionally part of the isolated test config only.
(function installTestOnlyBanner() {
  if (!window.APP_CONFIG || window.APP_CONFIG.TEST_ONLY !== true) return;
  function showBanner() {
    if (document.getElementById('test-only-staging-banner')) return;
    var style = document.createElement('style');
    style.textContent = '#test-only-staging-banner{position:fixed;inset:0 0 auto;z-index:2147483647;background:#7f1d1d;color:#fff;border-bottom:3px solid #fbbf24;padding:9px 14px;text-align:center;font:800 14px/1.35 system-ui,sans-serif;letter-spacing:.02em;box-shadow:0 2px 10px #0005}body{padding-top:46px!important}@media(max-width:520px){#test-only-staging-banner{font-size:12px;padding:8px 10px}body{padding-top:48px!important}}';
    document.head.appendChild(style);
    var banner = document.createElement('div');
    banner.id = 'test-only-staging-banner';
    banner.setAttribute('role', 'status');
    banner.textContent = 'TEST-ONLY • PRÉVIA ISOLADA — Banco de teste; pode estar indisponível. Não use dados reais, não faça pedidos nem pagamentos.';
    document.body.prepend(banner);
  }
  if (document.body) showBanner();
  else document.addEventListener('DOMContentLoaded', showBanner, { once: true });
})();
