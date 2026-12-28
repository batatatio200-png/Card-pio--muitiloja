// Only verified production hosts use production. Preview hosts use isolated TEST; other hosts fail closed.
// This script contains publishable client configuration, never a secret or service-role key.
(() => {
  const host = window.location.hostname.toLowerCase();
  const isPrivatePreview = /^deploy-preview-[0-9]+--tio-batata-cardapio\.netlify\.app$/.test(host);
  const isCloudflarePreview = /^[a-z0-9-]+\.cardapio-git-pwl\.pages\.dev$/.test(host);
  const isProduction = host === 'tio-batata-cardapio.netlify.app' || (host === 'cardapio-git-pwl.pages.dev' || host === 'cardapio.pwl.app.br');
  if (!isPrivatePreview && !isCloudflarePreview && !isProduction) { window.APP_CONFIG = null; return; }
  window.APP_CONFIG = (isPrivatePreview || isCloudflarePreview)
    ? { SUPABASE_URL: 'https://ejsiymcevzdxeefptvmq.supabase.co', SUPABASE_PUBLISHABLE_KEY: 'sb_publishable__tqSzPccUEuhSAvo63h_7w_dMS2-Q0X' }
    : { SUPABASE_URL: 'https://ghwzufzxshigdglyqksj.supabase.co', SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_3i0NByMY7XvAYirM30X8Lg_cbVbCT33' };
})();
