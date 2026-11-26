from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parent
ADMIN = (ROOT / 'admin-main.html').read_text() if (ROOT / 'admin-main.html').exists() else (ROOT.parent / 'admin.html').read_text()
TV_PAIR = (ROOT / 'tv-pair-main.html').read_text() if (ROOT / 'tv-pair-main.html').exists() else (ROOT.parent / 'tv-pair.html').read_text()

class TvPairingQrHashTests(unittest.TestCase):
    def test_this_pr_preview_uses_isolated_test_backend(self):
        config = (ROOT / 'config.js').read_text() if (ROOT / 'config.js').exists() else (ROOT.parent / 'config.js').read_text()
        self.assertIn('deploy-preview-171--tio-batata-cardapio.netlify.app', config)
        self.assertIn('https://ejsiymcevzdxeefptvmq.supabase.co', config)
        test_branch = config.split('const tvPreviewHost', 1)[1].split('window.APP_CONFIG =', 1)[0]
        self.assertIn('deploy-preview-171--tio-batata-cardapio.netlify.app', test_branch)

    def test_scanner_extracts_token_from_qr_fragment(self):
        match = re.search(r'function tokenFromQr\(raw\)\{.*?\}(?=async function pairTvToken)', ADMIN)
        self.assertIsNotNone(match)
        parser = match.group(0)
        self.assertIn('new URL(raw,location.href)', parser)
        self.assertIn('u.hash.replace(/^#/', parser)
        self.assertIn("new URLSearchParams(hash)", parser)
        self.assertIn("hp.get('tv_pair')||hp.get('token')", parser)
        self.assertIn("valid(m?.[1])", parser)

    def test_scanner_has_native_and_cross_browser_qr_readers(self):
        self.assertIn("if('BarcodeDetector'in window)", ADMIN)
        self.assertIn('https://cdn.jsdelivr.net/npm/jsqr@1.4.0/dist/jsQR.js', ADMIN)
        self.assertIn("window.jsQR(frame.data,frame.width,frame.height,{inversionAttempts:'attemptBoth'})", ADMIN)
        self.assertIn('navigator.mediaDevices?.getUserMedia', ADMIN)
        self.assertIn(' digite o código exibido na TV', ADMIN)

    def test_pairing_screen_is_centered_without_vertical_overflow(self):
        self.assertIn('display:flex;flex-direction:column;justify-content:flex-start', TV_PAIR)
        self.assertIn('.wrap{width:min(700px,100%);text-align:center;margin:auto}', TV_PAIR)
        self.assertIn('width:min(280px,72vw,42svh)', TV_PAIR)
        self.assertIn('@media(max-height:620px)', TV_PAIR)
        self.assertIn('object-fit:contain', TV_PAIR)

    def test_generated_tv_qr_and_scanner_share_hash_contract(self):
        self.assertIn("adminUrl.hash='tv_pair='+encodeURIComponent(data.token)", TV_PAIR)
        self.assertIn('const incomingPair=new URLSearchParams(location.search).get("tv_pair")||new URLSearchParams(location.hash.replace(/^#/,"")).get("tv_pair")', ADMIN)

    def test_success_removes_pair_token_from_url_history(self):
        self.assertIn("cleanPairUrl.searchParams.delete('tv_pair');cleanPairUrl.hash='';history.replaceState", ADMIN)

    def test_rpc_only_runs_after_valid_token_and_store_admin_confirm(self):
        pair = ADMIN.split('async function pairTvToken(raw)', 1)[1].split("document.getElementById('pairTvTerminal').onclick", 1)[0]
        self.assertIn('const token=tokenFromQr(raw)', pair)
        self.assertIn("if(!currentStore)", pair)
        self.assertIn("if(!confirm('Vincular este terminal à loja '+currentStore.name+'?'))return false", pair)
        self.assertIn("sb.rpc('complete_store_tv_terminal_pairing'", pair)

if __name__ == '__main__':
    unittest.main(verbosity=2)
