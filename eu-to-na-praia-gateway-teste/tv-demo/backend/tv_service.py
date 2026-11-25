"""SQLite reference backend for isolated synthetic Eu Tô Na Praia TV tests.

The caller MUST pass a principal resolved server-side from a verified session.
This module deliberately exposes no HTTP/session implementation and is not wired
into any deployed TV, store, or Supabase project.
"""
from __future__ import annotations

import json
import sqlite3
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Iterator

CANVAS = (1600, 900)
MAX_LAYOUT_MODULES = 30
MAX_MEDIA_BYTES = 10 * 1024 * 1024
MEDIA_MIMES = {
    "image/png", "image/jpeg", "image/webp", "video/mp4", "video/webm",
}
CONTENT_TYPES = {"image", "video", "experience", "client", "partner", "message"}

SCHEMA = """
PRAGMA foreign_keys=ON;
CREATE TABLE IF NOT EXISTS principals(
  user_id TEXT PRIMARY KEY, role TEXT NOT NULL CHECK(role IN ('master','store'))
);
CREATE TABLE IF NOT EXISTS stores(store_id TEXT PRIMARY KEY, display_name TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS memberships(
  user_id TEXT NOT NULL REFERENCES principals(user_id),
  store_id TEXT NOT NULL REFERENCES stores(store_id),
  role TEXT NOT NULL CHECK(role IN ('owner','admin')),
  PRIMARY KEY(user_id, store_id)
);
CREATE TABLE IF NOT EXISTS delegations(
  store_id TEXT NOT NULL REFERENCES stores(store_id),
  content_type TEXT NOT NULL CHECK(content_type IN ('image','video','experience','client','partner','message','layout')),
  granted_by TEXT NOT NULL REFERENCES principals(user_id),
  PRIMARY KEY(store_id, content_type)
);
CREATE TABLE IF NOT EXISTS delegation_audit(
  audit_id INTEGER PRIMARY KEY AUTOINCREMENT,
  store_id TEXT NOT NULL REFERENCES stores(store_id), content_type TEXT NOT NULL,
  actor_id TEXT NOT NULL REFERENCES principals(user_id), action TEXT NOT NULL CHECK(action IN ('grant','revoke')),
  at_utc TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS catalog_categories(
  store_id TEXT NOT NULL REFERENCES stores(store_id), category_id TEXT NOT NULL,
  name TEXT NOT NULL, sort_order INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY(store_id, category_id)
);
CREATE TABLE IF NOT EXISTS catalog_products(
  store_id TEXT NOT NULL, product_id TEXT NOT NULL, category_id TEXT NOT NULL,
  name TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', price_cents INTEGER NOT NULL CHECK(price_cents >= 0),
  sort_order INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY(store_id, product_id),
  FOREIGN KEY(store_id, category_id) REFERENCES catalog_categories(store_id, category_id)
);
CREATE TABLE IF NOT EXISTS content(
  content_id TEXT PRIMARY KEY, scope TEXT NOT NULL CHECK(scope IN ('platform','store')),
  store_id TEXT REFERENCES stores(store_id), content_type TEXT NOT NULL,
  title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '',
  media_mime TEXT, media_blob BLOB, active INTEGER NOT NULL DEFAULT 1,
  CHECK((scope='platform' AND store_id IS NULL) OR (scope='store' AND store_id IS NOT NULL)),
  CHECK((media_mime IS NULL AND media_blob IS NULL) OR (media_mime IS NOT NULL AND media_blob IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS content_scope_store_idx ON content(scope, store_id, active);
CREATE TABLE IF NOT EXISTS layouts(
  store_id TEXT PRIMARY KEY REFERENCES stores(store_id),
  layout_json TEXT NOT NULL, updated_by TEXT NOT NULL REFERENCES principals(user_id)
);
"""


class AccessDenied(PermissionError):
    pass


class InvalidInput(ValueError):
    pass


class TVService:
    """Tenant-checked application service using SQLite for local test persistence."""

    def __init__(self, db_path: str | Path):
        self.db_path = str(db_path)
        with self._db() as db:
            db.executescript(SCHEMA)

    @contextmanager
    def _db(self) -> Iterator[sqlite3.Connection]:
        db = sqlite3.connect(self.db_path)
        db.row_factory = sqlite3.Row
        db.execute("PRAGMA foreign_keys=ON")
        try:
            yield db
            db.commit()
        except Exception:
            db.rollback()
            raise
        finally:
            db.close()

    @staticmethod
    def _principal(db: sqlite3.Connection, user_id: str) -> sqlite3.Row:
        row = db.execute("SELECT * FROM principals WHERE user_id=?", (user_id,)).fetchone()
        if row is None:
            raise AccessDenied("unknown principal")
        return row

    @classmethod
    def _is_master(cls, db: sqlite3.Connection, user_id: str) -> bool:
        return cls._principal(db, user_id)["role"] == "master"

    @classmethod
    def _is_store_member(cls, db: sqlite3.Connection, user_id: str, store_id: str) -> bool:
        return db.execute("SELECT 1 FROM memberships WHERE user_id=? AND store_id=?", (user_id, store_id)).fetchone() is not None

    def seed_synthetic_fixtures(self) -> None:
        """Idempotent synthetic test data; never reads or writes another database."""
        rows = [
            ("test-master", "master"), ("store-a-user", "store"), ("store-b-user", "store"),
        ]
        with self._db() as db:
            db.executemany("INSERT OR IGNORE INTO principals VALUES (?,?)", rows)
            db.executemany("INSERT OR IGNORE INTO stores VALUES (?,?)", [("store-a", "Barraca Fictícia A"), ("store-b", "Quiosque Fictício B")])
            db.executemany("INSERT OR IGNORE INTO memberships VALUES (?,?,?)", [("store-a-user", "store-a", "owner"), ("store-b-user", "store-b", "owner")])
            db.executemany("INSERT OR IGNORE INTO catalog_categories VALUES (?,?,?,?)", [("store-a", "cat-a-1", "Petiscos", 1), ("store-b", "cat-b-1", "Bebidas", 1)])
            db.executemany("INSERT OR IGNORE INTO catalog_products VALUES (?,?,?,?,?,?,?)", [("store-a", "prod-a-1", "cat-a-1", "Pastel de queijo (teste)", "Produto sintético", 1700, 1), ("store-b", "prod-b-1", "cat-b-1", "Água (teste)", "Produto sintético", 500, 1)])

    def list_store_catalog(self, user_id: str, store_id: str) -> list[dict[str, Any]]:
        with self._db() as db:
            principal = self._principal(db, user_id)
            if principal["role"] != "master" and not self._is_store_member(db, user_id, store_id):
                raise AccessDenied("cross-store catalog access denied")
            cats = db.execute("SELECT category_id,name,sort_order FROM catalog_categories WHERE store_id=? ORDER BY sort_order,category_id", (store_id,)).fetchall()
            result = []
            for c in cats:
                products = db.execute("SELECT product_id,name,description,price_cents,sort_order FROM catalog_products WHERE store_id=? AND category_id=? ORDER BY sort_order,product_id", (store_id, c["category_id"])).fetchall()
                result.append({"id": c["category_id"], "name": c["name"], "products": [dict(p) for p in products]})
            return result

    def grant(self, user_id: str, store_id: str, content_type: str) -> None:
        if content_type not in CONTENT_TYPES | {"layout"}:
            raise InvalidInput("unsupported delegation scope")
        with self._db() as db:
            if not self._is_master(db, user_id):
                raise AccessDenied("only platform master may grant capabilities")
            db.execute("INSERT OR REPLACE INTO delegations(store_id,content_type,granted_by) VALUES (?,?,?)", (store_id, content_type, user_id))
            db.execute("INSERT INTO delegation_audit(store_id,content_type,actor_id,action) VALUES (?,?,?,'grant')", (store_id, content_type, user_id))

    def revoke(self, user_id: str, store_id: str, content_type: str) -> None:
        with self._db() as db:
            if not self._is_master(db, user_id):
                raise AccessDenied("only platform master may revoke capabilities")
            db.execute("DELETE FROM delegations WHERE store_id=? AND content_type=?", (store_id, content_type))
            db.execute("INSERT INTO delegation_audit(store_id,content_type,actor_id,action) VALUES (?,?,?,'revoke')", (store_id, content_type, user_id))
            # Revoke stops additional exceptional media/content from appearing in the TV program.
            db.execute("UPDATE content SET active=0 WHERE store_id=? AND content_type=?", (store_id, content_type))

    @staticmethod
    def _validate_media(mime: str, data: bytes) -> None:
        if mime not in MEDIA_MIMES or not data or len(data) > MAX_MEDIA_BYTES:
            raise InvalidInput("media type or size not permitted")
        signatures = {
            "image/png": data.startswith(b"\x89PNG\r\n\x1a\n"),
            "image/jpeg": data.startswith(b"\xff\xd8\xff"),
            "image/webp": len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP",
            "video/mp4": len(data) >= 12 and data[4:8] == b"ftyp",
            "video/webm": data.startswith(b"\x1a\x45\xdf\xa3"),
        }
        if not signatures[mime]:
            raise InvalidInput("media bytes do not match declared MIME type")

    def add_content(self, user_id: str, content_id: str, *, content_type: str, title: str,
                    description: str = "", store_id: str | None = None,
                    media_mime: str | None = None, media_bytes: bytes | None = None) -> None:
        if content_type not in CONTENT_TYPES or not title.strip() or len(title) > 140 or len(description) > 2000:
            raise InvalidInput("invalid content fields")
        if (media_mime is None) != (media_bytes is None):
            raise InvalidInput("MIME and bytes must be supplied together")
        if content_type in {"image", "video"} and media_bytes is None:
            raise InvalidInput("image/video items require an uploaded file")
        if content_type not in {"image", "video"} and media_bytes is not None:
            raise InvalidInput("uploads are only supported for image/video content")
        if media_bytes is not None:
            self._validate_media(media_mime or "", media_bytes)
            if content_type != ("video" if (media_mime or "").startswith("video/") else "image"):
                raise InvalidInput("media type must match content type")
        with self._db() as db:
            master = self._is_master(db, user_id)
            if store_id is None:
                if not master:
                    raise AccessDenied("store users cannot publish platform-wide content")
                scope = "platform"
            else:
                if not master:
                    if not self._is_store_member(db, user_id, store_id):
                        raise AccessDenied("cross-store content access denied")
                    granted = db.execute("SELECT 1 FROM delegations WHERE store_id=? AND content_type=?", (store_id, content_type)).fetchone()
                    if granted is None:
                        raise AccessDenied("store lacks explicit delegation for this content type")
                scope = "store"
            db.execute("INSERT INTO content(content_id,scope,store_id,content_type,title,description,media_mime,media_blob) VALUES (?,?,?,?,?,?,?,?)",
                       (content_id, scope, store_id, content_type, title.strip(), description, media_mime, media_bytes))

    def save_layout(self, user_id: str, store_id: str, modules: list[dict[str, Any]]) -> None:
        with self._db() as db:
            master = self._is_master(db, user_id)
            delegated_layout = db.execute("SELECT 1 FROM delegations WHERE store_id=? AND content_type='layout'", (store_id,)).fetchone() is not None
            if not master and (not self._is_store_member(db, user_id, store_id) or not delegated_layout):
                raise AccessDenied("layout control is master-only unless explicitly delegated")
            if not isinstance(modules, list) or len(modules) > MAX_LAYOUT_MODULES:
                raise InvalidInput("invalid layout module list")
            checked = []
            for m in modules:
                if not isinstance(m, dict) or not isinstance(m.get("id"), str):
                    raise InvalidInput("each module needs a stable id")
                source_kind, source_id = m.get("source_kind"), m.get("source_id")
                if source_kind not in {"catalog_category", "catalog_product", "content", "clock"}:
                    raise InvalidInput("module must point to an existing catalog/content source or clock")
                if source_kind != "clock" and not isinstance(source_id, str):
                    raise InvalidInput("module needs a source identifier")
                if source_kind == "catalog_category" and db.execute("SELECT 1 FROM catalog_categories WHERE store_id=? AND category_id=?", (store_id, source_id)).fetchone() is None:
                    raise InvalidInput("catalog category must exist in this store")
                if source_kind == "catalog_product" and db.execute("SELECT 1 FROM catalog_products WHERE store_id=? AND product_id=?", (store_id, source_id)).fetchone() is None:
                    raise InvalidInput("catalog product must exist in this store")
                if source_kind == "content" and db.execute("SELECT 1 FROM content WHERE content_id=? AND active=1 AND (scope='platform' OR store_id=?)", (source_id, store_id)).fetchone() is None:
                    raise InvalidInput("content module must reference active platform or this-store content")
                vals = [m.get(k) for k in ("x", "y", "w", "h")]
                if any(not isinstance(v, (int, float)) or isinstance(v, bool) for v in vals):
                    raise InvalidInput("module geometry must be numeric")
                x, y, w, h = vals
                if w <= 0 or h <= 0 or x < 0 or y < 0 or x + w > CANVAS[0] or y + h > CANVAS[1]:
                    raise InvalidInput("module must remain within the 1600x900 TV canvas")
                checked.append({"id": m["id"], "source_kind": source_kind, "source_id": source_id, "x": x, "y": y, "w": w, "h": h})
            layout = json.dumps({"version": 1, "canvas": list(CANVAS), "modules": checked}, separators=(",", ":"))
            db.execute("INSERT INTO layouts(store_id,layout_json,updated_by) VALUES (?,?,?) ON CONFLICT(store_id) DO UPDATE SET layout_json=excluded.layout_json,updated_by=excluded.updated_by", (store_id, layout, user_id))

    def get_layout(self, user_id: str, store_id: str) -> dict[str, Any] | None:
        with self._db() as db:
            principal = self._principal(db, user_id)
            if principal["role"] != "master" and not self._is_store_member(db, user_id, store_id):
                raise AccessDenied("cross-store layout access denied")
            row = db.execute("SELECT layout_json FROM layouts WHERE store_id=?", (store_id,)).fetchone()
            return json.loads(row[0]) if row else None

    def get_media(self, user_id: str, content_id: str) -> tuple[str, bytes]:
        with self._db() as db:
            principal = self._principal(db, user_id)
            row = db.execute("SELECT scope,store_id,media_mime,media_blob FROM content WHERE content_id=? AND active=1", (content_id,)).fetchone()
            if row is None or row["media_blob"] is None:
                raise AccessDenied("media not found or inactive")
            if row["scope"] == "store" and principal["role"] != "master" and not self._is_store_member(db, user_id, row["store_id"]):
                raise AccessDenied("cross-store media access denied")
            return row["media_mime"], bytes(row["media_blob"])

    def get_visible_content(self, user_id: str, store_id: str) -> list[dict[str, Any]]:
        with self._db() as db:
            principal = self._principal(db, user_id)
            if principal["role"] != "master" and not self._is_store_member(db, user_id, store_id):
                raise AccessDenied("cross-store content access denied")
            rows = db.execute("SELECT content_id,scope,store_id,content_type,title,description,media_mime,length(media_blob) AS media_bytes FROM content WHERE active=1 AND (scope='platform' OR store_id=?) ORDER BY scope,content_id", (store_id,)).fetchall()
            return [dict(r) for r in rows]
