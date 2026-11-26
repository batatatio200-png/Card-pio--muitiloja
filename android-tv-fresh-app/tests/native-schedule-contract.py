from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "android-tv-fresh-app"
JAVA = APP / "app/src/main/java/com/tiobatata/tv/fresh"
DRAFT = ROOT / "supabase/drafts/062_tv_android_programming_read_contract.draft.sql"
CATALOG_DRAFT = ROOT / "supabase/drafts/customer_tv_schema_discovery.draft.sql"
CHECKLIST = APP / "SCHEMA-DISCOVERY-CHECKLIST.md"


class NativeProgrammingContract(unittest.TestCase):
    def test_design_draft_uses_verified_store_model_and_is_non_executable(self):
        text = DRAFT.read_text()
        for phrase in ("DRAFT ONLY", "NOT A MIGRATION", "store_tv_settings", "store_tv_playlist_items", "sort_order", "or schedule slots were found", "get_store_tv_terminal_content(uuid)"):
            self.assertIn(phrase, text)
        lines = [line for line in text.splitlines() if line.strip() and not line.lstrip().startswith("--")]
        self.assertEqual([], lines, "draft must remain comments only")

    def test_actual_catalog_findings_are_not_misreported_as_missing_tv_schema(self):
        text = CHECKLIST.read_text()
        for phrase in ("store_tv_settings", "store_tv_playlist_items", "store_tv_terminals", "store_tv_licenses", "No `customer_tv_*`", "not a scheduled screen/playlist graph", "same-store relation is enforced"):
            self.assertIn(phrase, text)
        self.assertIn("ejsiymcevzdxeefptvmq", text)
        self.assertIn("no write/deploy/device action", text)

    def test_discovery_sql_stays_select_only_and_names_test_project(self):
        text = CATALOG_DRAFT.read_text()
        self.assertIn("DRAFT ONLY", text)
        self.assertIn("ejsiymcevzdxeefptvmq", text)
        self.assertIn("store_tv_playlist_items", text)
        lines = [line for line in text.splitlines() if line.strip() and not line.lstrip().startswith("--")]
        self.assertEqual([], lines)

    def test_source_boundary_matches_verified_relations_but_accepts_no_identifier_auth(self):
        text = (JAVA / "StoreProgrammingSource.java").read_text()
        self.assertIn("store_tv_settings", text)
        self.assertIn("store_tv_playlist_items", text)
        self.assertIn("terminal UUID", text)
        self.assertIn("never authorization", text)
        self.assertNotIn("customer_tv_screens", text)
        self.assertNotIn("HttpURLConnection", text)
        for path in JAVA.glob("*.java"):
            code = path.read_text()
            self.assertNotIn("get_store_tv_terminal_content", code)
            self.assertNotIn("tv-screen.html", code)

    def test_legacy_uuid_rpc_is_not_used_by_native_source(self):
        legacy = (ROOT / "052_tv_terminal_license_runtime_check.sql").read_text()
        self.assertIn("get_store_tv_terminal_content(p_terminal_id uuid)", legacy)
        for path in JAVA.glob("*.java"):
            self.assertNotIn("get_store_tv_terminal_content", path.read_text())

    def test_verified_catalog_constraints_and_helpers_are_not_misused_as_client_api(self):
        text = " ".join(DRAFT.read_text().split())
        self.assertIn("store_tv_terminals(store_id,license_id)", text)
        self.assertIn("ON DELETE RESTRICT", text)
        self.assertIn("get_store_tv_terminal_content(uuid)", text)
        self.assertIn("EXECUTE anon+authenticated", text)
        self.assertIn("tv_device_minimal_content(uuid,uuid)", text)
        self.assertIn("not store_tv_playlist_items", text)
        self.assertIn("authenticated with DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE", text)
        self.assertIn("authenticated retains DELETE, INSERT, SELECT, UPDATE", text)
        self.assertIn("authenticated retains DELETE, INSERT, SELECT, UPDATE", text)
        self.assertIn("has TRUNCATE, REFERENCES, or TRIGGER", text)
        self.assertIn("No other privilege was changed", text)
        self.assertIn("Production project", text)
        self.assertIn("constrain TRUNCATE, so do not expose", text)

    def test_license_privilege_draft_records_only_the_test_revocation_and_readback(self):
        text = (ROOT / "supabase/drafts/063_store_tv_licenses_authenticated_least_privilege.draft.sql").read_text()
        self.assertIn("DRAFT ONLY", text)
        normalized = " ".join(text.split())
        self.assertIn("already applied manually only to TEST", normalized)
        self.assertIn("ejsiymcevzdxeefptvmq", text)
        self.assertIn("Production project ref ghwzufzxshigdglyqksj was not touched", normalized)
        revoke = "REVOKE TRUNCATE, REFERENCES, TRIGGER ON TABLE public.store_tv_licenses FROM authenticated;"
        self.assertEqual(1, text.count(revoke))
        self.assertIn("('DELETE', true)", text)
        self.assertIn("('INSERT', true)", text)
        self.assertIn("('SELECT', true)", text)
        self.assertIn("('UPDATE', true)", text)
        self.assertIn("('TRUNCATE', false)", text)
        self.assertIn("('REFERENCES', false)", text)
        self.assertIn("('TRIGGER', false)", text)
        executable = [line.strip() for line in text.splitlines() if line.strip() and not line.lstrip().startswith("--")]
        self.assertEqual(1, sum(line.startswith("REVOKE ") for line in executable))
        self.assertFalse(any(line.startswith("GRANT ") for line in executable))
        self.assertTrue(any(line.startswith("WITH expected(") for line in executable))

    def test_source_stays_fail_closed_without_server_contract(self):
        source = (JAVA / "UnconfiguredStoreProgrammingSource.java").read_text()
        self.assertIn("SECURE_READ_API_NOT_CONFIGURED", source)
        self.assertNotIn("HttpURLConnection", source)
        self.assertNotIn("https://", source)

    def test_future_schedule_resolver_is_disconnected_hypothetical_only(self):
        text = (JAVA / "ScheduleResolver.java").read_text()
        self.assertIn("does not authenticate devices", text)
        self.assertIn("UnconfiguredStoreProgrammingSource", text)
        self.assertNotIn("HttpURLConnection", text)
        self.assertNotIn("https://", text)
        source = (JAVA / "UnconfiguredStoreProgrammingSource.java").read_text()
        self.assertNotIn("ScheduleResolver", source)


if __name__ == "__main__":
    unittest.main(verbosity=2)
