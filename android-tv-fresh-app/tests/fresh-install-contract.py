from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
JAVA = ROOT / 'app/src/main/java/com/tiobatata/tv/fresh'

class FreshInstallContract(unittest.TestCase):
    def test_unique_package_and_build_config(self):
        text = (ROOT / 'app/build.gradle.kts').read_text()
        self.assertIn('applicationId = "com.tiobatata.tv.fresh"', text)
        self.assertIn('namespace = "com.tiobatata.tv.fresh"', text)

    def test_leanback_entry_without_runtime_permissions_and_phone_portrait_lock(self):
        text = (ROOT / 'app/src/main/AndroidManifest.xml').read_text()
        self.assertIn('android.software.leanback', text)
        self.assertIn('android.intent.category.LEANBACK_LAUNCHER', text)
        self.assertNotIn('<uses-permission', text)
        self.assertNotIn('screenOrientation', text)

    def test_local_demo_has_real_selection_controls_and_no_backend_path(self):
        text = (JAVA / 'MainActivity.java').read_text()
        for feature in ('DEMO LOCAL', 'Anterior', 'Próximo', 'Reproduzir', 'Pausar', 'showItem', 'setOnClickListener', 'postDelayed', 'DEMONSTRAÇÃO', 'Conteúdo fictício'):
            self.assertIn(feature, text)
        self.assertIn('text("Tio Batata TV"', text)
        self.assertIn('new DemoItem[]', text)
        self.assertGreaterEqual(text.count('new DemoItem('), 4)
        for forbidden in ('SharedPreferences', 'get_store_tv_terminal_content', 'tv-screen.html', 'HttpURLConnection', 'https://', 'Supabase', 'device_verifier_hash'):
            self.assertNotIn(forbidden, text)
        manifest = (ROOT / 'app/src/main/AndroidManifest.xml').read_text()
        self.assertNotIn('<uses-permission', manifest)

    def test_readme_labels_demo_and_describes_download(self):
        text = (ROOT / 'README.md').read_text()
        self.assertIn('offline DEMO APK', text)
        self.assertIn('fresh-android-tv-debug-untested', text)
        self.assertIn('real store programming', text)
        self.assertIn('device_verifier_hash', text)
        self.assertIn('Package ID remains `com.tiobatata.tv.fresh`', text)

    def test_screen_stays_fail_closed_without_demo_data_being_live_programming(self):
        text = (JAVA / 'MainActivity.java').read_text()
        self.assertIn('Fully offline interaction demo', text)
        self.assertNotIn('UnconfiguredStoreProgrammingSource', text)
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
