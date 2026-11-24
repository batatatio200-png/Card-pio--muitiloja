// Production is the default. Only Netlify's exact PR-preview hosts use the isolated TEST project.
// This script contains publishable client configuration, never a secret or service-role key.
(() => {
  const host = window.location.hostname.toLowerCase();
  const isPrivatePreview = /^deploy-preview-[0-9]+--tio-batata-cardapio\.netlify\.app$/.test(host);
  window.APP_CONFIG = isPrivatePreview
    ? { SUPABASE_URL: 'https://ejsiymcevzdxeefptvmq.supabase.co', SUPABASE_PUBLISHABLE_KEY: 'sb_publishable__tqSzPccUEuhSAvo63h_7w_dMS2-Q0X' }
    : { SUPABASE_URL: 'https://ghwzufzxshigdglyqksj.supabase.co', SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_3i0NByMY7XvAYirM30X8Lg_cbVbCT33' };
})();
