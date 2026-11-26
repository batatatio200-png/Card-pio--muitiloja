from pathlib import Path
import unittest
ROOT = Path(__file__).resolve().parents[1]

class FreshInstallContract(unittest.TestCase):
    def test_unique_package_and_build_config(self):
        text = (ROOT / 'app/build.gradle.kts').read_text()
        self.assertIn('applicationId = "com.tiobatata.tv.fresh"', text)
        self.assertIn('namespace = "com.tiobatata.tv.fresh"', text)

    def test_leanback_entry_without_runtime_permissions(self):
        text = (ROOT / 'app/src/main/AndroidManifest.xml').read_text()
        self.assertIn('android.software.leanback', text)
        self.assertIn('android.intent.category.LEANBACK_LAUNCHER', text)
        self.assertNotIn('<uses-permission', text)

    def test_screen_fails_closed_and_has_no_old_app_or_network_path(self):
        text = (ROOT / 'app/src/main/java/com/tiobatata/tv/fresh/MainActivity.java').read_text()
        self.assertIn('Reprodução indisponível', text)
        self.assertIn('não importa dados do app antigo', text)
        for forbidden in ('SharedPreferences', 'get_store_tv_terminal_content', 'tv-screen.html', 'HttpURLConnection', 'Supabase'):
            self.assertNotIn(forbidden, text)

if __name__ == '__main__':
    unittest.main(verbosity=2)
