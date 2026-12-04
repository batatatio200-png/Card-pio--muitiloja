import pathlib
import re
import unittest

REPO = pathlib.Path(__file__).resolve().parents[1]
EDGE = REPO / "supabase/edge-function-drafts"
SHARED = (EDGE / "_shared/idless-recovery-http.ts").read_text()
BEGIN = (EDGE / "tv-terminal-recovery-begin/index.ts").read_text()
STATUS = (EDGE / "tv-terminal-recovery-status/index.ts").read_text()
ADMIN = (EDGE / "tv-terminal-recovery-admin-approve/index.ts").read_text()

class EdgeContractTests(unittest.TestCase):
    def test_shared_transport_guards(self):
        self.assertIn("TV_RECOVERY_ALLOWED_ORIGIN", SHARED)
        self.assertIn("content-length", SHARED)
        self.assertIn("JSON_LIMIT = 2048", SHARED)
        self.assertIn("application/json", SHARED)
        self.assertIn("cf-connecting-ip", SHARED)
        self.assertNotIn("x-forwarded-for", SHARED.lower())
        self.assertIn("content-profile", SHARED)
        self.assertIn("tv_recovery_lab", SHARED)
        self.assertIn("'Cache-Control': 'no-store, private'", SHARED)
        self.assertNotRegex(SHARED, r"console\.(?:log|warn|error)")

    def test_begin_accepts_only_verifier_hash_and_never_client_terminal_or_secret(self):
        self.assertIn("hasExactKeys(input, ['verifier_hash'])", BEGIN)
        self.assertIn("p_verifier_hash: input.verifier_hash", BEGIN)
        self.assertIn("p_rate_key: rateKey", BEGIN)
        self.assertNotIn("input.terminal_id", BEGIN)
        self.assertNotIn("input.device_secret", BEGIN)
        self.assertIn("display_code", BEGIN)
        self.assertNotRegex(BEGIN, r"console\.(?:log|warn|error)")

    def test_status_proves_secret_in_post_body_before_returning_terminal_uuid(self):
        self.assertIn("hasExactKeys(input, ['challenge_id', 'device_secret'])", STATUS)
        self.assertIn("p_device_secret: input.device_secret", STATUS)
        self.assertIn("check_unbound_recovery_approved", STATUS)
        self.assertIn("{ approved: false }", STATUS)
        self.assertIn("terminal_id: row.terminal_id", STATUS)
        self.assertNotRegex(STATUS, r"console\.(?:log|warn|error)")
        self.assertNotRegex(STATUS, r"(?:searchParams|location\.(?:search|hash))")

    def test_admin_requires_supabase_auth_and_user_context_rpc(self):
        self.assertIn("req.headers.get('authorization')", ADMIN)
        self.assertIn("/auth/v1/user", ADMIN)
        self.assertIn("'approve_unbound_recovery'", ADMIN)
        self.assertIn("}, userJwt)", ADMIN)
        self.assertIn("hasExactKeys(input, ['terminal_id', 'display_code'])", ADMIN)
        self.assertIn("^\\d{10}$", ADMIN)
        self.assertNotRegex(ADMIN, r"console\.(?:log|warn|error)")
        # RPC approval is explicitly not executed with the service-role bearer.
        self.assertIn("authorization: `Bearer ${bearer}`", SHARED)
        self.assertNotIn("p_user_id", ADMIN)

    def test_all_secrets_stay_out_of_urls_and_logs(self):
        for src in (BEGIN, STATUS, ADMIN):
            self.assertNotRegex(src, r"console\.(?:log|warn|error)")
            self.assertNotRegex(src, r"new URL\([^\n]*(?:secret|code|jwt)")
            self.assertNotRegex(src, r"\?[^\n]*(?:secret|display_code|device_secret|jwt)")
            self.assertIn("catch {", src)
        self.assertIn("p_device_secret: input.device_secret", STATUS)
        self.assertNotIn("device_secret:", STATUS[STATUS.find("return reply(200, { approved: true"):])

if __name__ == "__main__":
    unittest.main()
