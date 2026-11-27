from pathlib import Path
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]

class RokuPackageContract(unittest.TestCase):
    def test_required_channel_structure(self):
        for path in (ROOT / "manifest", ROOT / "source/main.brs", ROOT / "components/ApiTask.xml", ROOT / "components/ApiTask.brs", ROOT / "components/SignageScene.xml", ROOT / "components/SignageScene.brs"):
            self.assertTrue(path.is_file(), str(path))
        ET.parse(ROOT / "components/SignageScene.xml")
        ET.parse(ROOT / "components/ApiTask.xml")

    def test_pairing_uses_test_backend_and_never_production(self):
        scene = (ROOT / "components/SignageScene.brs").read_text()
        task = (ROOT / "components/ApiTask.brs").read_text()
        readme = (ROOT / "README.md").read_text()
        migration = (ROOT / "supabase/migrations/20261127050000_roku_secure_pairing_and_orders.sql").read_text()
        self.assertIn("create_roku_tv_pairing_request", scene)
        self.assertIn("get_roku_tv_terminal_content", scene)
        self.assertIn("get_roku_tv_order_notifications", scene)
        self.assertIn("ejsiymcevzdxeefptvmq.supabase.co", task)
        self.assertNotIn("ghwzufzxshigdglyqksj.supabase.co", task)
        self.assertIn("Supabase TEST", readme)
        self.assertIn("ainda não foi aplicada nem validada", readme)
        self.assertNotIn("ghwzufzxshigdglyqksj.supabase.co", task)
        self.assertIn("confirmação do dono no ADM", readme)
        self.assertIn('method = "POST"', task)
        self.assertIn('transfer.GetToString()', task)
        self.assertIn('"loadCustomItems"', scene)
        self.assertIn('"loadCards"', scene)
        self.assertIn('"verifyLicense"', scene)
        self.assertIn('"mp4"', scene)
        self.assertIn('"store_tv_playlist_media?select=', scene)
        self.assertIn('"store_tv_media?select=', scene)
        self.assertNotIn('rpc/get_tv_order_notifications', scene)
        self.assertNotIn('rpc/get_store_tv_terminal_content', scene)
        self.assertIn('p_device_token', scene)
        self.assertIn('roRegistrySection', scene)
        self.assertIn('firstName(order.first_name)', scene)
        self.assertNotIn('order.phone', scene)
        self.assertNotIn('order.address', scene)
        self.assertIn('m.slidesSinceOrders >= 3', scene)
        self.assertIn('settingEnabled("show_order_notifications", false)', scene)
        self.assertIn('device_verifier_hash=encode(extensions.digest(p_device_token', migration)
        self.assertIn("v_device_token:=encode(extensions.gen_random_bytes(32),'hex')", migration)
        self.assertIn("'device_token',v_device_token", migration)
        self.assertIn('IF v_store_id IS NULL THEN RAISE EXCEPTION', migration)
        self.assertNotIn('device_token text NOT NULL', migration)
        self.assertNotIn('select * from public.orders', migration.lower())
        self.assertNotIn('.ToStr()', task)
        self.assertNotIn('.ToStr()', scene)
        self.assertNotIn("issue_store_tv_addon_license", scene + task)
        self.assertNotIn("deactivate_store_tv_terminal", scene + task)

    def test_pairing_code_is_one_time_and_expires(self):
        scene = (ROOT / "components/SignageScene.brs").read_text()
        self.assertIn('m.pairTimer.duration = 2.5', scene)
        self.assertIn('m.pollCount >= 118', scene)
        self.assertIn('OK', scene)
        self.assertIn('createPairingRequest()', scene)

    def test_remote_navigation_and_brand_asset(self):
        script = (ROOT / "components/SignageScene.brs").read_text()
        self.assertIn('key = "right"', script)
        self.assertIn('key = "left"', script)
        self.assertTrue((ROOT / "images/tio-batata-logo.png").is_file())
        manifest = (ROOT / "manifest").read_text()
        self.assertIn("title=Tio Batata TV Roku", manifest)
        readme = (ROOT / "README.md").read_text()
        self.assertIn("Canal Roku próprio", readme)
        self.assertIn("pacote Roku", readme)
        self.assertIn("aplicativo Android", readme)
        self.assertIn("Supabase TEST", readme)
