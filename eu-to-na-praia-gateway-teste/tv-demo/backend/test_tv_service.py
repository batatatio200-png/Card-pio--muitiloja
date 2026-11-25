import tempfile
import unittest
from pathlib import Path

from tv_service import AccessDenied, InvalidInput, TVService


# Minimal PNG-signature fixture only. It is never uploaded to a public service.
PNG_FIXTURE = b"\x89PNG\r\n\x1a\n" + b"synthetic-test-payload"


class TVServiceIsolationTests(unittest.TestCase):
    def setUp(self):
        self.tempdir = tempfile.TemporaryDirectory()
        self.db_path = Path(self.tempdir.name) / "eutnp-tv-test.sqlite3"
        self.service = TVService(self.db_path)
        self.service.seed_synthetic_fixtures()

    def tearDown(self):
        self.tempdir.cleanup()

    def test_catalog_is_read_in_existing_category_structure(self):
        catalog = self.service.list_store_catalog("store-a-user", "store-a")
        self.assertEqual([c["name"] for c in catalog], ["Petiscos"])
        self.assertEqual([p["name"] for p in catalog[0]["products"]], ["Pastel de queijo (teste)"])
        self.assertEqual(catalog[0]["products"][0]["price_cents"], 1700)

    def test_cross_store_catalog_and_content_are_denied(self):
        with self.assertRaises(AccessDenied):
            self.service.list_store_catalog("store-a-user", "store-b")
        with self.assertRaises(AccessDenied):
            self.service.get_visible_content("store-a-user", "store-b")

    def test_store_cannot_create_global_content_or_grant_itself(self):
        with self.assertRaises(AccessDenied):
            self.service.add_content("store-a-user", "forged-global", content_type="message", title="forged")
        with self.assertRaises(AccessDenied):
            self.service.grant("store-a-user", "store-a", "video")
        with self.assertRaises(AccessDenied):
            self.service.save_layout("store-a-user", "store-a", [])

    def test_explicit_delegation_enables_scoped_upload_and_revocation_disables_it(self):
        with self.assertRaises(AccessDenied):
            self.service.add_content("store-a-user", "image-a", content_type="image", title="Test image", store_id="store-a", media_mime="image/png", media_bytes=PNG_FIXTURE)
        self.service.grant("test-master", "store-a", "image")
        self.service.add_content("store-a-user", "image-a", content_type="image", title="Test image", store_id="store-a", media_mime="image/png", media_bytes=PNG_FIXTURE)
        visible = self.service.get_visible_content("store-a-user", "store-a")
        self.assertIn("image-a", [c["content_id"] for c in visible])
        self.assertNotIn("image-a", [c["content_id"] for c in self.service.get_visible_content("store-b-user", "store-b")])
        with self.assertRaises(AccessDenied):
            self.service.get_media("store-b-user", "image-a")
        self.assertEqual(self.service.get_media("store-a-user", "image-a")[0], "image/png")
        self.service.revoke("test-master", "store-a", "image")
        with self.assertRaises(AccessDenied):
            self.service.get_media("store-a-user", "image-a")
        with self.service._db() as db:
            audit = [row[0] for row in db.execute("SELECT action FROM delegation_audit ORDER BY audit_id")]
        self.assertEqual(audit, ["grant", "revoke"])
        self.assertNotIn("image-a", [c["content_id"] for c in self.service.get_visible_content("store-a-user", "store-a")])
        with self.assertRaises(AccessDenied):
            self.service.add_content("store-a-user", "image-b", content_type="image", title="Another", store_id="store-a", media_mime="image/png", media_bytes=PNG_FIXTURE)

    def test_upload_rejects_mime_spoof_and_large_file(self):
        self.service.grant("test-master", "store-a", "image")
        with self.assertRaises(InvalidInput):
            self.service.add_content("store-a-user", "spoof", content_type="image", title="Spoof", store_id="store-a", media_mime="image/png", media_bytes=b"not png")
        with self.assertRaises(InvalidInput):
            self.service.add_content("test-master", "too-large", content_type="image", title="Large", media_mime="image/png", media_bytes=b"\x89PNG\r\n\x1a\n" + b"x" * (10 * 1024 * 1024))

    def test_master_layout_is_positioned_on_16_by_9_canvas_and_persists(self):
        self.service.add_content("test-master", "welcome", content_type="message", title="Bem-vindo")
        modules = [
            {"id": "catalog-petiscos", "source_kind": "catalog_category", "source_id": "cat-a-1", "x": 0, "y": 0, "w": 800, "h": 900},
            {"id": "welcome", "source_kind": "content", "source_id": "welcome", "x": 800, "y": 0, "w": 800, "h": 450},
            {"id": "clock", "source_kind": "clock", "source_id": None, "x": 800, "y": 450, "w": 800, "h": 450},
        ]
        self.service.save_layout("test-master", "store-a", modules)
        # Re-open the SQLite file to prove this state is durable, not in-memory localStorage.
        reopened = TVService(self.db_path)
        layout = reopened.get_layout("store-a-user", "store-a")
        self.assertEqual(layout["canvas"], [1600, 900])
        self.assertEqual(layout["modules"][0]["source_kind"], "catalog_category")
        with self.assertRaises(InvalidInput):
            reopened.save_layout("test-master", "store-a", [{"id": "offscreen", "source_kind": "clock", "source_id": None, "x": 1500, "y": 800, "w": 300, "h": 200}])
        with self.assertRaises(InvalidInput):
            reopened.save_layout("test-master", "store-a", [{"id": "foreign-product", "source_kind": "catalog_product", "source_id": "prod-b-1", "x": 0, "y": 0, "w": 100, "h": 100}])


if __name__ == "__main__":
    unittest.main(verbosity=2)
