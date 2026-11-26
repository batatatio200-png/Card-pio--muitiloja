from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "android-tv-fresh-app"
JAVA = APP / "app/src/main/java/com/tiobatata/tv/fresh"
DRAFT = ROOT / "supabase/drafts/062_tv_android_programming_read_contract.draft.sql"
CATALOG_DRAFT = ROOT / "supabase/drafts/customer_tv_schema_discovery.draft.sql"
CHECKLIST = APP / "SCHEMA-DISCOVERY-CHECKLIST.md"

class NativeProgrammingContract(unittest.TestCase):
    def test_design_draft_is_non_executable(self):
        text = DRAFT.read_text()
        for phrase in ("DRAFT ONLY", "NOT A MIGRATION", "store_tv_settings", "store_tv_playlist_items", "sort_order", "or schedule slots were found", "get_store_tv_terminal_content(uuid)"):
            self.assertIn(phrase, text)
        lines = [line for line in text.splitlines() if line.strip() and not line.lstrip().startswith("--")]
        self.assertEqual([], lines, "draft must remain comments only")

    def test_catalog_findings_and_select_only_drafts_remain_documented(self):
        checklist = CHECKLIST.read_text()
        for phrase in ("store_tv_settings", "store_tv_playlist_items", "store_tv_terminals", "store_tv_licenses", "No `customer_tv_*`", "not a scheduled screen/playlist graph", "same-store relation is enforced", "no write/deploy/device action"):
            self.assertIn(phrase, checklist)
        self.assertIn("ejsiymcevzdxeefptvmq", checklist)
        catalog = CATALOG_DRAFT.read_text()
        self.assertIn("DRAFT ONLY", catalog)
        self.assertIn("ejsiymcevzdxeefptvmq", catalog)
        self.assertIn("store_tv_playlist_items", catalog)
        self.assertEqual([], [line for line in catalog.splitlines() if line.strip() and not line.lstrip().startswith("--")])

    def test_native_host_is_pinned_to_the_existing_active_terminal(self):
        activity = (JAVA / "MainActivity.java").read_text()
        self.assertIn("tv-screen.html?terminal=d73d2010-5280-4967-8862-de74f028acc3&loja=tio-batata", activity)
        self.assertIn("tv-pair.html", activity)
        self.assertIn("isTrustedPlayerUrl", activity)
        self.assertNotIn("get_store_tv_terminal_content", activity)

    def test_other_native_source_does_not_treat_terminal_uuid_as_authentication(self):
        for path in JAVA.glob("*.java"):
            code = path.read_text()
            self.assertNotIn("get_store_tv_terminal_content", code)
            if path.name != "MainActivity.java":
                self.assertNotIn("tv-screen.html", code)

    def test_legacy_rpc_is_documented_but_not_called_by_java(self):
        legacy = (ROOT / "052_tv_terminal_license_runtime_check.sql").read_text()
        self.assertIn("get_store_tv_terminal_content(p_terminal_id uuid)", legacy)
        for path in JAVA.glob("*.java"):
            self.assertNotIn("get_store_tv_terminal_content", path.read_text())

    def test_future_native_read_source_stays_unconfigured(self):
        source = (JAVA / "UnconfiguredStoreProgrammingSource.java").read_text()
        self.assertIn("SECURE_READ_API_NOT_CONFIGURED", source)
        self.assertNotIn("HttpURLConnection", source)
        self.assertNotIn("https://", source)

    def test_schedule_resolver_stays_hypothetical_and_disconnected(self):
        text = (JAVA / "ScheduleResolver.java").read_text()
        self.assertIn("does not authenticate devices", text)
        self.assertIn("UnconfiguredStoreProgrammingSource", text)
        self.assertNotIn("HttpURLConnection", text)
        self.assertNotIn("https://", text)
        self.assertNotIn("ScheduleResolver", (JAVA / "UnconfiguredStoreProgrammingSource.java").read_text())

if __name__ == "__main__":
    unittest.main(verbosity=2)
