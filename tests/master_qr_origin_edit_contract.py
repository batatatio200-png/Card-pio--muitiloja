from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
PANEL = (ROOT / 'platform-admin.html').read_text()

class MasterQrOriginEditContract(unittest.TestCase):
    def test_existing_origin_can_be_loaded_without_changing_its_public_key(self):
        self.assertIn("edit.textContent='Editar'", PANEL)
        self.assertIn("document.getElementById('qrKey').value=o.origin_key||''", PANEL)
        self.assertIn("document.getElementById('qrKey').readOnly=true", PANEL)
        for field in ('qrLabel', 'qrLat', 'qrLng', 'qrCity', 'qrNeighborhood'):
            self.assertIn(f"document.getElementById('{field}').value=", PANEL)
        self.assertIn("document.getElementById('qrActive').checked=!!o.is_active", PANEL)

    def test_clear_or_save_resets_edit_mode_without_implicit_database_write(self):
        self.assertIn('id="clearQrOrigin"', PANEL)
        self.assertIn("document.getElementById('clearQrOrigin').onclick=", PANEL)
        self.assertIn("document.getElementById('qrOriginForm').reset()", PANEL)
        self.assertIn("document.getElementById('qrKey').readOnly=false", PANEL)
        self.assertIn("partnerCall('save_store_qr_origin'", PANEL)

if __name__ == '__main__':
    unittest.main()
