from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "android-tv-fresh-app"
JAVA = APP / "app/src/main/java/com/tiobatata/tv/fresh"
DRAFT = ROOT / "supabase/drafts/062_tv_android_programming_read_contract.draft.sql"
CATALOG_DRAFT = ROOT / "supabase/drafts/customer_tv_schema_discovery.draft.sql"
CHECKLIST = APP / "SCHEMA-DISCOVERY-CHECKLIST.md"


class NativeScheduleContract(unittest.TestCase):
    def test_draft_is_design_only_and_documents_actual_schema_gap(self):
        text = DRAFT.read_text()
        self.assertIn("DRAFT ONLY", text)
        self.assertIn("NOT AN APPLIED MIGRATION", text)
        self.assertIn("customer_tv_screens", text)
        self.assertIn("do not define those schedule tables", text)
        self.assertIn("store_tv_licenses.status", text)
        self.assertIn("no expiry column", text)
        executable = [line for line in text.splitlines() if line.strip() and not line.lstrip().startswith("--")]
        self.assertEqual([], executable, "design draft must not become runnable SQL")

    def test_schema_discovery_pack_is_select_only_and_matches_observed_project_refs(self):
        text = CATALOG_DRAFT.read_text()
        self.assertIn("DRAFT ONLY", text)
        self.assertIn("ejsiymcevzdxeefptvmq", text)
        self.assertIn("ghwzufzxshigdglyqksj", text)
        self.assertIn("information_schema.columns", text)
        self.assertIn("pg_catalog.pg_policies", text)
        self.assertIn("pg_catalog.pg_proc", text)
        self.assertIn("pg_catalog.pg_class", text)
        self.assertIn("0 rows", text)
        executable = [line for line in text.splitlines() if line.strip() and not line.lstrip().startswith("--")]
        self.assertEqual([], executable, "discovery/migration draft must contain comments only")

    def test_operator_checklist_keeps_test_and_production_refs_distinct(self):
        text = CHECKLIST.read_text()
        self.assertIn("ejsiymcevzdxeefptvmq", text)
        self.assertIn("ghwzufzxshigdglyqksj", text)
        self.assertIn("TEST-only", text)
        self.assertIn("main Production", text)
        self.assertIn("explicit authorization", text)
        self.assertIn("no fabricated DDL", text)

    def test_legacy_uuid_rpc_is_not_device_proof_and_native_boundary_never_calls_it(self):
        legacy = (ROOT / "052_tv_terminal_license_runtime_check.sql").read_text()
        self.assertIn("get_store_tv_terminal_content(p_terminal_id uuid)", legacy)
        self.assertIn("GRANT EXECUTE ON FUNCTION public.get_store_tv_terminal_content(uuid) TO anon,authenticated", legacy)
        for path in JAVA.glob("*.java"):
            text = path.read_text()
            self.assertNotIn("get_store_tv_terminal_content", text)
            self.assertNotIn("tv-screen.html", text)

    def test_native_resolver_enforces_server_verified_entitlement_and_binding(self):
        text = (JAVA / "ScheduleResolver.java").read_text()
        for guard in (
            "DEVICE_PROOF_NOT_VERIFIED", "CHALLENGE_EXPIRED_OR_REPLAYED",
            "TERMINAL_NOT_PAIRED_OR_INACTIVE", "LICENSE_NOT_ACTIVE_OR_EXPIRED",
            "DEVICE_KEY_REVOKED_OR_EXPIRED", "SCREEN_NOT_ASSIGNED_OR_INACTIVE",
            "STORE_BINDING_MISMATCH", "AMBIGUOUS_ACTIVE_SCHEDULE", "EMPTY_SCHEDULE", "EMPTY_PROGRAM",
        ):
            self.assertIn(guard, text)
        self.assertIn("prefers one matching active scheduled slot", text)
        self.assertIn("fail-closed", text)
        self.assertNotIn("HttpURLConnection", text)
        self.assertNotIn("https://", text)
        self.assertNotIn("terminalId", text)
        self.assertNotIn("storeSlug", text)

    def test_jvm_behavior_tests_cover_schedule_empty_revocation_and_expiry(self):
        text = (APP / "app/src/test/java/com/tiobatata/tv/fresh/ScheduleResolverTest.java").read_text()
        for test_name in (
            "usesMatchingScheduledPlaylistBeforeFallbackLink",
            "withoutMatchingSlotUsesFirstActiveLinkedPlaylistAsWebPlayerDoes",
            "overlappingActiveSlotsFailClosed",
            "rejectsMissingDeviceProofAndExpiredOrReplayedChallenge",
            "rejectsUnpairedRevokedAndExpiredEntitlements",
            "rejectsScreenRevocationAndCrossStoreBinding",
            "emptyScheduleAndEmptyProgramClearOldContent",
            "missingOrInactiveSelectedPlaylistIsNotSilentlyReplaced",
        ):
            self.assertIn(test_name, text)

    def test_source_stays_unconfigured_and_draft_will_trigger_android_ci(self):
        source = (JAVA / "UnconfiguredStoreProgrammingSource.java").read_text()
        self.assertIn("SECURE_READ_API_NOT_CONFIGURED", source)
        self.assertNotIn("HttpURLConnection", source)
        workflow = (ROOT / ".github/workflows/android-tv-fresh-shell.yml").read_text()
        self.assertIn("supabase/drafts/062_tv_android_programming_read_contract.draft.sql", workflow)
        self.assertIn("supabase/drafts/customer_tv_schema_discovery.draft.sql", workflow)
        self.assertIn("SCHEMA-DISCOVERY-CHECKLIST.md", workflow)
        self.assertIn(":app:testDebugUnitTest", workflow)
        self.assertIn("native-schedule-contract.py", workflow)


if __name__ == "__main__":
    unittest.main(verbosity=2)
