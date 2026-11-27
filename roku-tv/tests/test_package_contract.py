from pathlib import Path
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]

class RokuPackageContract(unittest.TestCase):
    def test_required_channel_structure(self):
        for path in (ROOT / "manifest", ROOT / "source/main.brs", ROOT / "components/SignageScene.xml", ROOT / "components/SignageScene.brs"):
            self.assertTrue(path.is_file(), str(path))
        ET.parse(ROOT / "components/SignageScene.xml")

    def test_preview_is_local_and_does_not_touch_production(self):
        script = (ROOT / "components/SignageScene.brs").read_text()
        readme = (ROOT / "README.md").read_text()
        for marker in ("SEM CONEXÃO COM PRODUÇÃO", "não se conecta à loja", "não cria, altera ou consome licenças"):
            self.assertIn(marker, script + readme)
        self.assertNotIn("supabase.co", script.lower())
        self.assertNotIn("fetch(", script.lower())
        self.assertNotIn("insert", script.lower())
        self.assertNotIn("update", script.lower())
        self.assertNotIn("delete", script.lower())

    def test_remote_navigation_and_brand_asset(self):
        script = (ROOT / "components/SignageScene.brs").read_text()
        self.assertIn('key = "right"', script)
        self.assertIn('key = "left"', script)
        self.assertTrue((ROOT / "images/tio-batata-logo.png").is_file())
        manifest = (ROOT / "manifest").read_text()
        self.assertIn("title=Tio Batata TV Roku", manifest)
        readme = (ROOT / "README.md").read_text()
        self.assertIn("aplicativo/canal Roku próprio, separado do aplicativo Android", readme)
        self.assertIn("pacote instalável Roku", readme)
        self.assertIn("licença de outro aparelho", readme)
