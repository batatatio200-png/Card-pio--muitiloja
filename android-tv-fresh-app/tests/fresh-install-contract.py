from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
JAVA = ROOT / 'app/src/main/java/com/tiobatata/tv/fresh'

class FreshTvReplacementContract(unittest.TestCase):
    def test_distinct_tv_package_and_landscape_launcher(self):
        gradle = (ROOT / 'app/build.gradle.kts').read_text()
        manifest = (ROOT / 'app/src/main/AndroidManifest.xml').read_text()
        self.assertIn('applicationId = "com.tiobatata.tv.fresh"', gradle)
        self.assertIn('namespace = "com.tiobatata.tv.fresh"', gradle)
        self.assertIn('android:screenOrientation="landscape"', manifest)
        self.assertIn('android.software.leanback', manifest)
        self.assertIn('android.permission.INTERNET', manifest)

    def test_opens_only_existing_live_tio_batata_player_or_pairing_page(self):
        activity = (JAVA / 'MainActivity.java').read_text()
        self.assertIn('https://tio-batata-cardapio.netlify.app/tv-screen.html?terminal=d73d2010-5280-4967-8862-de74f028acc3&loja=tio-batata', activity)
        self.assertIn('https://tio-batata-cardapio.netlify.app/tv-pair.html', activity)
        self.assertIn('Parear novamente', activity)
        self.assertIn('putString("trusted_player_url", url)', activity)
        self.assertIn('isTrustedPlayerUrl(url)', activity)
        self.assertIn('TERMINAL_ID.equalsIgnoreCase(terminal)', activity)
        self.assertIn('"tio-batata".equals(store)', activity)
        self.assertNotIn('android_tv_programming_test', activity)
        self.assertNotIn('ejsiymcevzdxeefptvmq', activity)
        self.assertNotIn('ghwzufzxshigdglyqksj', activity)
        self.assertNotIn('get_store_tv_terminal_content', activity)

    def test_existing_player_webview_baseline_and_fail_closed_tls(self):
        activity = (JAVA / 'MainActivity.java').read_text()
        manifest = (ROOT / 'app/src/main/AndroidManifest.xml').read_text()
        for phrase in ('setJavaScriptEnabled(true)', 'setDomStorageEnabled(true)', 'setAllowFileAccess(false)',
                       'setAllowContentAccess(false)', 'MIXED_CONTENT_NEVER_ALLOW', 'handler.cancel()',
                       'setMediaPlaybackRequiresUserGesture(false)', 'isAllowedMainFrame(url)', 'isAllowedMedia(url)'):
            self.assertIn(phrase, activity)
        self.assertIn('android:usesCleartextTraffic="false"', manifest)
        self.assertIn('FLAG_KEEP_SCREEN_ON', activity)
        self.assertIn('SYSTEM_UI_FLAG_IMMERSIVE_STICKY', activity)

    def test_dpad_exit_and_opt_in_best_effort_boot(self):
        activity = (JAVA / 'MainActivity.java').read_text()
        receiver = (JAVA / 'BootReceiver.java').read_text()
        manifest = (ROOT / 'app/src/main/AndroidManifest.xml').read_text()
        self.assertIn('KEYCODE_MENU', activity)
        self.assertIn('KEYCODE_BACK', activity)
        self.assertIn('confirmExit()', activity)
        self.assertIn('RECEIVE_BOOT_COMPLETED', manifest)
        self.assertIn('android:name=".BootReceiver"', manifest)
        self.assertIn('PREF_AUTO_START, false', receiver)
        self.assertIn('ACTION_BOOT_COMPLETED', receiver)
        self.assertIn('startActivity(launch)', receiver)

if __name__ == '__main__':
    unittest.main(verbosity=2)
