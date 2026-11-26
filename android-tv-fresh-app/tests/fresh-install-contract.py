from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
JAVA = ROOT / 'app/src/main/java/com/tiobatata/tv/fresh'


class ReplacementAppContract(unittest.TestCase):
    def test_distinct_installable_package_and_landscape_launcher(self):
        gradle = (ROOT / 'app/build.gradle.kts').read_text()
        manifest = (ROOT / 'app/src/main/AndroidManifest.xml').read_text()
        self.assertIn('applicationId = "com.tiobatata.tv.fresh"', gradle)
        self.assertIn('namespace = "com.tiobatata.tv.fresh"', gradle)
        self.assertIn('android:screenOrientation="landscape"', manifest)
        self.assertIn('android:name="android.intent.category.LEANBACK_LAUNCHER"', manifest)

    def test_uses_existing_pair_route_and_persists_only_a_valid_paired_route(self):
        source = (JAVA / 'MainActivity.java').read_text()
        self.assertIn('ORIGIN + "/tv-pair.html"', source)
        self.assertIn('"/tv-screen.html".equals(uri.getRawPath())', source)
        self.assertIn('getString(PREF_PLAYER_URL, null)', source)
        self.assertIn('isTrustedPlayerUrl(saved) ? saved : null', source)
        self.assertIn('putString(PREF_PLAYER_URL, url)', source)
        self.assertIn('"/tv-screen.html".equals(uri.getRawPath())', source)
        self.assertIn('return !isTrustedUrl(url) && (request.isForMainFrame() || !isAllowedEmbeddedMedia(url));', source)
        self.assertIn('values.containsKey("terminal")', source)
        self.assertIn('values.containsKey("loja")', source)
        self.assertIn('UUID.fromString(terminal)', source)
        self.assertNotIn('STORE_SLUG', source)
        self.assertNotIn('terminal=123', source)
        self.assertNotIn('ejsiymcevzdxeefptvmq', source)
        self.assertNotIn('android_tv_programming_test', source)

    def test_exact_origin_navigation_and_webview_tls_hardening(self):
        source = (JAVA / 'MainActivity.java').read_text()
        manifest = (ROOT / 'app/src/main/AndroidManifest.xml').read_text()
        for item in ('HOST.equalsIgnoreCase(uri.getHost())', '"https".equalsIgnoreCase(uri.getScheme())',
                     'uri.getRawUserInfo() == null', 'uri.getRawFragment() == null',
                     'settings.setJavaScriptEnabled(true)', 'settings.setDomStorageEnabled(true)',
                     'settings.setAllowFileAccess(false)', 'settings.setAllowContentAccess(false)',
                     'WebSettings.MIXED_CONTENT_NEVER_ALLOW', 'handler.cancel()'):
            self.assertIn(item, source)
        self.assertIn('android:usesCleartextTraffic="false"', manifest)

    def test_tv_controls_and_opt_in_boot(self):
        source = (JAVA / 'MainActivity.java').read_text()
        receiver = (JAVA / 'BootReceiver.java').read_text()
        manifest = (ROOT / 'app/src/main/AndroidManifest.xml').read_text()
        for item in ('FLAG_KEEP_SCREEN_ON', 'SYSTEM_UI_FLAG_IMMERSIVE_STICKY', 'KEYCODE_MENU',
                     'confirmExit()', 'Abrir pareamento', 'PREF_AUTO_START, false'):
            self.assertIn(item, source)
        self.assertIn('ACTION_BOOT_COMPLETED', receiver)
        self.assertIn('PREF_AUTO_START, false', receiver)
        self.assertIn('android.permission.RECEIVE_BOOT_COMPLETED', manifest)


if __name__ == '__main__':
    unittest.main(verbosity=2)
