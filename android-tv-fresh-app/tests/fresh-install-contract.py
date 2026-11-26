from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
JAVA = ROOT / 'app/src/main/java/com/tiobatata/tv/fresh'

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
        text = (JAVA / 'MainActivity.java').read_text()
        self.assertIn('Programação indisponível', text)
        self.assertIn('Nenhum terminal', text)
        for forbidden in ('SharedPreferences', 'get_store_tv_terminal_content', 'tv-screen.html', 'HttpURLConnection', 'Supabase'):
            self.assertNotIn(forbidden, text)

    def test_adapter_is_a_narrow_boundary_without_terminal_or_url_inputs(self):
        text = (JAVA / 'StoreProgrammingSource.java').read_text()
        self.assertIn('void load(Callback callback)', text)
        self.assertIn('onLoaded(StoreProgramming programming)', text)
        self.assertIn('SECURE_READ_API_NOT_CONFIGURED', text)
        for forbidden in ('terminalId', 'terminal_id', 'String url', 'HttpURLConnection', 'get_store_tv_terminal_content'):
            self.assertNotIn(forbidden, text)

    def test_default_adapter_returns_blocked_not_network_or_fake_content(self):
        text = (JAVA / 'UnconfiguredStoreProgrammingSource.java').read_text()
        self.assertIn('onUnavailable(Failure.SECURE_READ_API_NOT_CONFIGURED)', text)
        for forbidden in ('HttpURLConnection', 'https://', 'Supabase', 'get_store_tv_terminal_content'):
            self.assertNotIn(forbidden, text)

    def test_presentation_model_is_local_immutable_and_bounds_slide_duration(self):
        text = (JAVA / 'StoreProgramming.java').read_text()
        self.assertIn('not a backend wire format', text)
        self.assertIn('Collections.unmodifiableList', text)
        self.assertIn('displaySeconds < 5 || displaySeconds > 300', text)

if __name__ == '__main__':
    unittest.main(verbosity=2)
