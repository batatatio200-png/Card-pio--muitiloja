"""Offline safeguards for the draft ADM editor; no network or database access."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]

class AdminCompositionGateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.editor = (ROOT / "tv-terminal-composition-admin.js").read_text()
        cls.config = (ROOT / "config.js").read_text()
        cls.admin = (ROOT / "admin.html").read_text()
        cls.sql = (ROOT / "supabase/drafts/062_terminal_layout_draft.sql").read_text()

    def test_feature_gate_is_explicitly_off_by_default(self):
        self.assertIn("tv_composition_enabled: false", self.config)
        self.assertIn("window.APP_CONFIG?.tv_composition_enabled === true", self.editor)
        self.assertIn("if(!featureOn())", self.editor)
        self.assertIn("disabled=true", self.editor)

    def test_adm_editor_is_loaded_once_and_uses_versioned_rpcs(self):
        self.assertEqual(self.admin.count("tv-terminal-composition-admin.js"), 1)
        self.assertIn("get_tv_terminal_composition_admin", self.editor)
        self.assertIn("save_tv_terminal_composition_admin", self.editor)
        self.assertIn("p_expected_version:version", self.editor)

    def test_queue_is_not_advertised_as_an_available_module(self):
        self.assertIn("Fila de pedidos indisponível nesta etapa", self.editor)
        self.assertNotIn("tvCompositionQueueOptIn", self.editor)
        self.assertNotIn("queue:'Fila'", self.editor)
        self.assertIn("p_layout->'queueEnabled' <> 'false'::jsonb", self.sql)

    def test_editor_does_not_claim_legacy_programming_was_replaced(self):
        self.assertIn("O editor não altera a programação legada.", self.editor)
        self.assertIn("RPC versionada indisponível", self.editor)
        self.assertIn("A versão no servidor não foi confirmada.", self.editor)

if __name__ == "__main__":
    unittest.main(verbosity=2)
