from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
JAVA = ROOT / 'app/src/main/java/com/tiobatata/tv/fresh'
PLAYER = ROOT / 'app/src/main/assets/test-player.html'
TEST_REF = 'ejsiymcevzdxeefptvmq'
PROD_REF = 'ghwzufzxshigdglyqksj'

class FreshInstallContract(unittest.TestCase):
    def test_unique_package_and_build_config(self):
        text = (ROOT / 'app/build.gradle.kts').read_text()
        self.assertIn('applicationId = "com.tiobatata.tv.fresh"', text)
        self.assertIn('namespace = "com.tiobatata.tv.fresh"', text)

    def test_network_is_https_only_and_app_has_no_production_player_url(self):
        manifest = (ROOT / 'app/src/main/AndroidManifest.xml').read_text()
        activity = (JAVA / 'MainActivity.java').read_text()
        self.assertIn('android.permission.INTERNET', manifest)
        self.assertIn('android:usesCleartextTraffic="false"', manifest)
        self.assertIn(TEST_REF, activity)
        self.assertNotIn(PROD_REF, activity)
        self.assertNotIn('tio-batata-cardapio.netlify.app', activity)
        self.assertIn('MIXED_CONTENT_NEVER_ALLOW', activity)
        self.assertIn('handler.cancel()', activity)
        self.assertIn('return request.isForMainFrame()', activity)

    def test_boot_launch_is_opt_in_and_remote_can_exit(self):
        manifest = (ROOT / 'app/src/main/AndroidManifest.xml').read_text()
        activity = (JAVA / 'MainActivity.java').read_text()
        receiver = (JAVA / 'BootReceiver.java').read_text()
        self.assertIn('android.permission.RECEIVE_BOOT_COMPLETED', manifest)
        self.assertIn('android:name=".BootReceiver"', manifest)
        self.assertIn('android:exported="false"', manifest)
        self.assertIn('PREF_AUTO_START, false', receiver)
        self.assertIn('ACTION_BOOT_COMPLETED', receiver)
        self.assertIn('auto_start_after_boot', activity)
        self.assertIn('KEYCODE_MENU', activity)
        self.assertIn('onBackPressed()', activity)
        self.assertIn('confirmExit()', activity)
        self.assertIn('Android TV blocked the optional TEST app boot launch', receiver)

    def test_test_fixture_player_is_pinned_to_test_and_read_only(self):
        text = PLAYER.read_text()
        self.assertIn(f'https://{TEST_REF}.supabase.co/rest/v1/android_tv_programming_test', text)
        self.assertIn("method:'GET'", text)
        self.assertIn("headers:{apikey:key,Authorization:'Bearer '+key", text)
        self.assertIn('title.startsWith(\'TESTE \')', text)
        self.assertIn("includes('fict')", text)
        self.assertIn('order=sort_order.asc', text)
        self.assertNotIn(PROD_REF, text)
        for forbidden in ('POST', 'PATCH', 'DELETE', 'service_role', 'get_store_tv_terminal_content', 'store_tv_terminals'):
            self.assertNotIn(forbidden, text)

    def test_test_player_never_requests_unrestricted_media_hosts(self):
        text = PLAYER.read_text()
        self.assertIn('https://placehold.co', text)
        self.assertIn('connect-src https://ejsiymcevzdxeefptvmq.supabase.co', text)
        self.assertIn('img-src https://placehold.co data:', text)
        self.assertIn('referrerPolicy=', text)

    def test_legacy_production_player_and_insecure_terminal_rpc_are_not_used(self):
        combined = (JAVA / 'MainActivity.java').read_text() + PLAYER.read_text()
        for forbidden in ('tv-screen.html', 'tv-pair.html', 'get_store_tv_terminal_content', 'SharedPreferences("terminal"', 'DEFAULT_STORE_SLUG', 'ghwzufzxshigdglyqksj'):
            self.assertNotIn(forbidden, combined)

    def test_webview_loads_only_bundled_test_player_with_test_origin(self):
        text = (JAVA / 'MainActivity.java').read_text()
        self.assertIn('readAsset("test-player.html")', text)
        self.assertIn('loadDataWithBaseURL(TEST_ORIGIN', text)
        self.assertIn('settings.setAllowFileAccess(false)', text)
        self.assertIn('settings.setAllowContentAccess(false)', text)
        self.assertNotIn('loadUrl(', text)

if __name__ == '__main__':
    unittest.main(verbosity=2)
