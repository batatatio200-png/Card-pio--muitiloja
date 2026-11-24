"""Static contract guard for the draft wristband SQL; not a PostgreSQL security test."""
from pathlib import Path
import re
import unittest

SQL = (Path(__file__).resolve().parents[1] / "supabase" / "064_wristband_private_core.sql").read_text()


def function_source(name: str) -> str:
    match = re.search(
        rf"create or replace function public\.{re.escape(name)}\b(.*?\n\$\$;)",
        SQL,
        flags=re.IGNORECASE | re.DOTALL,
    )
    if not match:
        raise AssertionError(f"Missing SQL function: {name}")
    return match.group(0)


class WristbandMigrationContract(unittest.TestCase):
    def test_private_tables_have_rls_and_no_direct_client_grants(self):
        self.assertIn("create schema if not exists wristband_private", SQL)
        self.assertIn("alter table wristband_private.guardian_accounts force row level security", SQL)
        self.assertIn("alter table wristband_private.child_profiles force row level security", SQL)
        self.assertIn("alter table wristband_private.qr_rate_bucket force row level security", SQL)
        self.assertIn("revoke all on all tables in schema wristband_private from public, anon, authenticated", SQL)

    def test_account_is_tenant_anchored_and_scan_switches_are_explicit(self):
        self.assertIn("store_id uuid not null references public.stores(id)", SQL)
        self.assertIn("show_child_name boolean not null default false", SQL)
        self.assertIn("show_meeting_point boolean not null default false", SQL)
        self.assertIn("show_first_name boolean not null default false", SQL)
        self.assertIn("public.store_members sm", SQL)
        self.assertIn("sm.role in ('owner','admin')", SQL)

    def test_profile_cap_is_locked_and_qr_secret_only_persisted_as_hash(self):
        create = function_source("wristband_create_profile")
        self.assertLess(create.index("for update"), create.index("count(*)"))
        self.assertIn(") >= 2", create)
        self.assertIn("extensions.gen_random_bytes(32)", create)
        self.assertIn("extensions.digest(convert_to(v_secret,'UTF8'),'sha256')", create)
        self.assertIn("return query select v_id, v_secret", create)

    def test_anonymous_scan_never_returns_phone_or_unapproved_fields(self):
        resolve = function_source("wristband_resolve_qr")
        signature = resolve.split("language plpgsql", 1)[0]
        self.assertNotIn("phone", signature.lower())
        self.assertNotIn("guardian_phone", resolve.lower())
        self.assertIn("case when cp.show_child_name", resolve)
        self.assertIn("case when cp.show_meeting_point", resolve)
        self.assertIn("case when ga.show_first_name", resolve)
        self.assertIn("s.is_published and s.approval_status='approved'", resolve)
        self.assertIn("v_hits > 30", resolve)

    def test_rotation_revocation_and_rpc_execute_grants_are_present(self):
        rotate = function_source("wristband_rotate_qr")
        revoke = function_source("wristband_revoke_qr")
        self.assertIn("qr_token_sha256=extensions.digest", rotate)
        self.assertIn("qr_token_sha256=null, qr_active=false", revoke)
        self.assertIn("to authenticated", SQL)
        self.assertIn("wristband_resolve_qr(text) to anon, authenticated", SQL)
        self.assertIn("from public, anon, authenticated", SQL)


if __name__ == "__main__":
    unittest.main()
