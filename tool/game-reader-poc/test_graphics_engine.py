from __future__ import annotations

import hashlib
import sqlite3
import struct
import tempfile
import unittest
import zlib
from pathlib import Path

import graphics_engine as engine


def chunk(kind: bytes, payload: bytes) -> bytes:
    return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload) & 0xFFFFFFFF)


def png_rgba(pixel: bytes = b"\x12\x34\x56\x80") -> bytes:
    raw = b"\x00" + pixel
    return (engine.PNG_SIGNATURE
            + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


class GraphicsEngineTests(unittest.TestCase):
    def test_classifies_game_ui_paths_as_candidates(self) -> None:
        self.assertIn("creature-card", engine.classify_asset("Maine/Content/Blueprints/Items/Icons/CreatureCards/T_UI_Tier0_Aphid.uasset"))
        self.assertIn("gold-card", engine.classify_asset("Augusta/Content/Blueprints/Items/Icons/CreatureCards/Gold/T_UI_Tier0_Aphid_G.uasset"))
        self.assertIn("map", engine.classify_asset("Maine/Content/UI/Images/MapIcons/MapData/T_UI_MapData_Oak.uasset"))
        self.assertEqual(engine.classify_asset("Maine/Content/Audio/CreatureCardSfx.uasset"), set())

    def test_png_validator_checks_dimensions_crc_and_alpha(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "sample.png"
            path.write_bytes(png_rgba())
            result = engine.validate_png(path)
            self.assertEqual((result["width"], result["height"]), (1, 1))
            self.assertEqual(result["alphaPixels"], 1)
            damaged = bytearray(path.read_bytes())
            damaged[-5] ^= 1
            path.write_bytes(damaged)
            with self.assertRaisesRegex(ValueError, "CRC"):
                engine.validate_png(path)

    def test_asset_paths_reject_traversal(self) -> None:
        self.assertEqual(engine._safe_asset_path("Maine/Content/UI/Icon.uasset"), "Maine/Content/UI/Icon.uasset")
        with self.assertRaisesRegex(ValueError, "relative"):
            engine._safe_asset_path("../outside.uasset")
        with self.assertRaisesRegex(ValueError, "relative"):
            engine._safe_asset_path("/Game/Content/Icon.uasset")

    def _archive_fixture(self, root: Path, evict: bool = False) -> tuple[sqlite3.Connection, sqlite3.Row, Path, Path]:
        db = sqlite3.connect(":memory:")
        db.row_factory = sqlite3.Row
        db.execute("CREATE TABLE snapshots(snapshot_id TEXT, game TEXT, branch TEXT, build_id TEXT, last_seen TEXT)")
        db.execute("INSERT INTO snapshots VALUES('snapshot-a','grounded1','local','test-build','now')")
        snapshot = db.execute("SELECT * FROM snapshots").fetchone()
        db.execute("""CREATE TABLE graphics_assets (
            snapshot_id TEXT,game TEXT,asset_path TEXT,entity_id TEXT,resource_type TEXT,
            source_mip_sha256 TEXT,decoded_rgba_sha256 TEXT,png_sha256 TEXT,width INTEGER,height INTEGER,mip_count INTEGER,
            alpha_pixels INTEGER,source_pixel_format TEXT,decoded_pixel_format TEXT,decoder_version TEXT,
            validation_status TEXT,active_path TEXT,archived_path TEXT,metadata_path TEXT,metadata_json TEXT,created_at TEXT,
            PRIMARY KEY(snapshot_id,asset_path,entity_id,resource_type,decoder_version))""")
        db.execute("CREATE TABLE graphics_archive_runs(archive_id TEXT,game TEXT,snapshot_id TEXT,archive_path TEXT,archive_sha256 TEXT,file_count INTEGER,bytes INTEGER,evicted_count INTEGER,status TEXT,created_at TEXT,verified_at TEXT)")
        png = root / "image.png"
        metadata = root / "image.png.json"
        png.write_bytes(png_rgba())
        metadata.write_text('{"source":"fixture"}', encoding="utf-8")
        db.execute("INSERT INTO graphics_assets VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (
            "snapshot-a", "grounded1", "Maine/Content/Icon.uasset", "", "item-icon", "source", "rgba",
            hashlib.sha256(png.read_bytes()).hexdigest(), 1, 1, 1, 1, "PF_DXT5", "PF_R8G8B8A8",
            engine.DECODER_VERSION, "validated", str(png), None, str(metadata), "{}", "now"))
        db.commit()
        return db, snapshot, png, metadata

    def test_archive_verifies_and_restores_without_eviction_by_default(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            db, snapshot, png, metadata = self._archive_fixture(root)
            original_hash = hashlib.sha256(png.read_bytes()).hexdigest()
            archived = engine.archive_outputs(db, snapshot, root / "hdd")
            self.assertEqual(archived["status"], "verified")
            self.assertEqual(archived["files"], 2)
            self.assertTrue(png.exists())
            restored = engine.restore_archive(Path(archived["archive"]), root / "restore-scratch")
            self.assertEqual(restored["restoredFiles"], 2)
            restored_png = Path(restored["destination"]) / "images" / png.name
            self.assertEqual(hashlib.sha256(restored_png.read_bytes()).hexdigest(), original_hash)
            self.assertTrue(metadata.exists())
            db.close()

    def test_archive_evicts_only_when_explicitly_requested(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            db, snapshot, png, metadata = self._archive_fixture(root)
            result = engine.archive_outputs(db, snapshot, root / "hdd", evict=True)
            self.assertEqual(result["evictedFiles"], 2)
            self.assertFalse(png.exists())
            self.assertFalse(metadata.exists())
            record = db.execute("SELECT active_path,archived_path FROM graphics_assets").fetchone()
            self.assertIsNone(record["active_path"])
            self.assertEqual(record["archived_path"], result["archive"])
            db.close()

    def test_sqlite_backup_uses_online_backup_api_and_checks_copy(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source = root / "active.sqlite"
            db = sqlite3.connect(source)
            db.execute("CREATE TABLE sample(value TEXT)")
            db.execute("INSERT INTO sample VALUES('consistent')")
            db.commit()
            db.close()
            result = engine.backup_active_database({
                "phase2": {"databasePath": str(source)},
                "paths": {"graphicsArchiveRoot": str(root / "archive")},
            })
            copied = sqlite3.connect(result["archivePath"])
            self.assertEqual(copied.execute("SELECT value FROM sample").fetchone()[0], "consistent")
            self.assertEqual(copied.execute("PRAGMA integrity_check").fetchone()[0], "ok")
            copied.close()

    def test_graphics_record_keeps_indexed_snapshot_path(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            db, snapshot, png, metadata = self._archive_fixture(Path(temp))
            db.execute("DELETE FROM graphics_assets")
            result = {
                "package": "Content/UI/Icon.uasset", "indexedAsset": "Maine/Content/UI/Icon.uasset",
                "resourceType": "item-icon", "pngSha256": hashlib.sha256(png.read_bytes()).hexdigest(),
                "width": 1, "height": 1, "mipCount": 1, "alphaPixels": 1,
                "sourcePixelFormat": "PF_DXT5", "decodedPixelFormat": "PF_R8G8B8A8",
                "activePath": str(png), "metadataPath": str(metadata), "validation": {"width": 1},
            }
            engine.record_result(db, snapshot, result)
            self.assertEqual(db.execute("SELECT asset_path FROM graphics_assets").fetchone()[0],
                             "Maine/Content/UI/Icon.uasset")
            db.close()


if __name__ == "__main__":
    unittest.main()
