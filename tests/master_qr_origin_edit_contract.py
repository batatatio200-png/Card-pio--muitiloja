from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
PANEL = (ROOT / 'platform-admin.html').read_text()

class MasterQrOriginEditContract(unittest.TestCase):
    def test_existing_origin_can_be_loaded_without_changing_its_public_key(self):
        self.assertIn("edit.textContent='Editar'", PANEL)
        self.assertIn("document.getElementById('qrKey').value=o.origin_key||''", PANEL)
        self.assertIn("document.getElementById('qrKey').readOnly=true", PANEL)
        for field in ('qrLabel', 'qrLat', 'qrLng', 'qrCity', 'qrNeighborhood', 'qrStreet', 'qrNumber', 'qrState', 'qrPostcode'):
            self.assertIn(f"document.getElementById('{field}').value=", PANEL)
        self.assertIn("document.getElementById('qrActive').checked=!!o.is_active", PANEL)

    def test_save_matches_deployed_address_rpc_and_valid_html_pattern(self):
        self.assertIn('p_address:Object.fromEntries', PANEL)
        for key in ('street:', 'number:', 'state:', 'postcode:', "country:'BR'"):
            self.assertIn(key, PANEL)
        self.assertIn('id="qrKey" maxlength="50" pattern="[a-z0-9][a-z0-9\\-]{0,49}"', PANEL)

    def test_clear_or_save_resets_edit_mode_without_implicit_database_write(self):
        self.assertIn('id="clearQrOrigin"', PANEL)
        self.assertIn("document.getElementById('clearQrOrigin').onclick=", PANEL)
        self.assertIn("document.getElementById('qrOriginForm').reset()", PANEL)
        self.assertIn("document.getElementById('qrKey').readOnly=false", PANEL)
        self.assertIn("partnerCall('save_store_qr_origin'", PANEL)

if __name__ == '__main__':
    unittest.main()
