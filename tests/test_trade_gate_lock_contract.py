import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SQL = (ROOT / "supabase/drafts/079_trade_gate_lock_only.draft.sql").read_text().lower()


class GateLockContract(unittest.TestCase):
    def test_admission_check_holds_shared_lock_until_transaction_end(self):
        check = SQL.split("create or replace function public.trade_platform_assert_feature", 1)[1]
        check = check.split("$$;", 1)[0]
        self.assertIn("for share", check)
        self.assertIn("trade_platform_controls", check)
        self.assertIn("v_enabled is distinct from true", check)

    def test_insert_and_claim_triggers_use_locking_assertion(self):
        guard = SQL.split("create or replace function public.trade_guard_platform_feature", 1)[1]
        guard = guard.split("$$;", 1)[0]
        self.assertIn("perform public.trade_platform_assert_feature(v_feature)", guard)
        self.assertNotIn("trade_platform_feature_enabled(v_feature)", guard)
        self.assertIn("old.status = 'approved' and new.status = 'claimed'", guard)

    def test_locking_assertion_is_not_client_callable(self):
        self.assertIn("revoke all on function public.trade_platform_assert_feature(text)", SQL)
        self.assertIn("from public, anon, authenticated", SQL)

    def test_payment_and_reconciliation_paths_are_not_gated(self):
        self.assertNotIn("store_trade_payments", SQL)
        self.assertNotIn("store_trade_invites set status = 'revoked'", SQL)


if __name__ == "__main__":
    unittest.main()
