import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
HELPER = (ROOT / 'tv-terminal-recovery-admin-ui.js').read_text()
ADMIN = (ROOT / 'admin.html').read_text()


class RecoveryAdminUiSecurityContract(unittest.TestCase):
    def test_endpoint_and_authenticated_post_contract(self):
        self.assertIn("'/functions/v1/tv-terminal-recovery-admin-approve'", HELPER)
        self.assertIn("method: 'POST'", HELPER)
        self.assertIn("'Authorization': 'Bearer ' + accessToken", HELPER)
        self.assertIn("JSON.stringify({ terminal_id: String(terminalId), display_code: displayCode })", HELPER)
        self.assertNotIn('store_id:', HELPER)

    def test_only_store_owner_or_admin_can_approve(self):
        self.assertRegex(HELPER, r"role === 'owner' \|\| role === 'admin'")
        self.assertIn("select('store_id,role').eq('user_id',u.id)", ADMIN)
        self.assertIn("storeMemberships.find(m=>m.store_id===storeId)?.role", ADMIN)

    def test_terminal_selector_uses_only_scoped_existing_paired_terminals(self):
        self.assertIn("from('store_tv_terminals')", ADMIN)
        self.assertIn(".eq('store_id',storeId)", ADMIN)
        self.assertIn('renderTvRecoveryAdminUi(data||[],storeId)', ADMIN)
        self.assertIn('row.is_active === true && Boolean(row.paired_at)', HELPER)
        self.assertIn('allowedTerminalIds.map(String).includes(String(terminalId))', HELPER)
        self.assertIn('currentStoreId !== loadedStoreId', HELPER)

    def test_code_and_physical_tv_confirmation_are_required(self):
        self.assertIn(r"/^\d{10}$/.test(value)", HELPER)
        self.assertIn('physicalTvConfirmed !== true', HELPER)
        self.assertIn('maxlength="10"', ADMIN)
        self.assertIn('pattern="[0-9]{10}"', ADMIN)
        self.assertIn('tvRecoveryPhysicalConfirm', ADMIN)
        self.assertIn("window.confirm('Confirme que o código digitado está sendo exibido agora na TV física selecionada.')", ADMIN)

    def test_generic_boolean_response_and_no_diagnostics(self):
        self.assertIn('typeof payload.approved !== \'boolean\'', HELPER)
        self.assertIn('return { approved: payload.approved }', HELPER)
        self.assertNotIn('console.', HELPER)
        self.assertNotIn('console.', ADMIN)

    def test_no_recovery_code_or_token_persistence(self):
        # Scope the check to the recovery request path: admin.html has unrelated
        # URL state for password recovery and TV pairing. The displayCode value
        # is intentionally allowed in the authenticated POST body above.
        recovery_handler = ADMIN.split(
            "document.getElementById('approveTvRecovery').addEventListener('click',", 1
        )[1].split("});async function loadTvTerminals()", 1)[0]
        forbidden_sinks = (
            'localStorage', 'sessionStorage', 'location.hash', 'location.search',
            'location.href', 'URLSearchParams', 'history.pushState',
            'history.replaceState', 'console.'
        )
        for source in (HELPER, recovery_handler):
            for forbidden in forbidden_sinks:
                self.assertNotIn(forbidden, source)
        self.assertIn(
            "body: JSON.stringify({ terminal_id: String(terminalId), display_code: displayCode })",
            HELPER
        )

    def test_control_is_admin_only_and_accessible(self):
        self.assertIn('<section id="tvRecoveryAdmin" class="tvRecoveryAdmin hidden"', ADMIN)
        self.assertIn('role="status" aria-live="polite"', ADMIN)
        self.assertIn('id="approveTvRecovery"', ADMIN)
        self.assertIn('src="tv-terminal-recovery-admin-ui.js"', ADMIN)


if __name__ == '__main__':
    unittest.main(verbosity=2)
