/* Isolated PR preview uses the dedicated TV integration TEST project.
   Cloudflare branch previews and designated Netlify previews use TEST; stable production hosts remain unchanged. */
const tvPreviewHost = location.hostname.toLowerCase()==="batatatio200-png.github.io" || /^[a-z0-9-]+\.cardapio-git-pwl\.pages\.dev$/.test(location.hostname.toLowerCase()) || ["deploy-preview-155--tio-batata-cardapio.netlify.app","deploy-preview-156--tio-batata-cardapio.netlify.app","deploy-preview-157--tio-batata-cardapio.netlify.app","deploy-preview-158--tio-batata-cardapio.netlify.app","deploy-preview-159--tio-batata-cardapio.netlify.app","deploy-preview-160--tio-batata-cardapio.netlify.app","deploy-preview-161--tio-batata-cardapio.netlify.app","deploy-preview-162--tio-batata-cardapio.netlify.app","deploy-preview-163--tio-batata-cardapio.netlify.app","deploy-preview-164--tio-batata-cardapio.netlify.app","deploy-preview-165--tio-batata-cardapio.netlify.app","deploy-preview-166--tio-batata-cardapio.netlify.app","deploy-preview-167--tio-batata-cardapio.netlify.app","deploy-preview-168--tio-batata-cardapio.netlify.app","deploy-preview-169--tio-batata-cardapio.netlify.app","deploy-preview-171--tio-batata-cardapio.netlify.app","deploy-preview-172--tio-batata-cardapio.netlify.app","deploy-preview-191--tio-batata-cardapio.netlify.app"].includes(location.hostname);
window.APP_CONFIG = tvPreviewHost ? {
  VAPID_PUBLIC_KEY: /^[a-z0-9-]+\.cardapio-git-pwl\.pages\.dev$/.test(location.hostname.toLowerCase()) ? "BGFGRPflBPR7_PwLvmH-t4H23zST50lRzStcw3kN_QBWUJysPvt3-clkZstnZO1s-KbkMfkMa4eOPN-RmK5eg2Q" : "BIFsQh6wYl90mvpRUtJVlxtmSUhepXd_XsGXSdJ9JYymPE_ZvulwZW-PonJZEi4-S25N-An_4yLGp7gFaboqtME",
  SUPABASE_URL: "https://ejsiymcevzdxeefptvmq.supabase.co",
  SUPABASE_PUBLISHABLE_KEY: "sb_publishable__tqSzPccUEuhSAvo63h_7w_dMS2-Q0X",
  DEFAULT_STORE_SLUG: "tv-media-test"
} : {
  VAPID_PUBLIC_KEY: "BJEmwFsJjbXTppssonKN04XOsBPiz69MC0xZdvacizyb7wbjuVc0D5eV7iBfXWgGdJP9tXIjvlgvqYE5E1MpdKU",
  SUPABASE_URL: "https://ghwzufzxshigdglyqksj.supabase.co",
  SUPABASE_PUBLISHABLE_KEY: "sb_publishable_3i0NByMY7XvAYirM30X8Lg_cbVbCT33",
  DEFAULT_STORE_SLUG: "tio-batata"
};
