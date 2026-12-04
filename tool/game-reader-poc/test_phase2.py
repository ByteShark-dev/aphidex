import json
import sqlite3
import tempfile
import unittest
from pathlib import Path

import phase2


class SteamMetadataTests(unittest.TestCase):
    def test_nested_keyvalues_and_escaped_paths(self):
        value = phase2.parse_vdf('"libraryfolders" { "1" { "path" "D:\\\\SteamLibrary" "apps" { "2661300" "1" } } }')
        self.assertEqual(value["libraryfolders"]["1"]["path"], "D:\\SteamLibrary")
        self.assertEqual(value["libraryfolders"]["1"]["apps"]["2661300"], "1")

    def test_stable_branch_when_beta_key_is_absent_or_public(self):
        self.assertEqual(phase2.branch_for_manifest({}), "stable")
        self.assertEqual(phase2.branch_for_manifest({"UserConfig": {"BetaKey": "public"}}), "stable")

    def test_public_test_branch(self):
        self.assertEqual(phase2.branch_for_manifest({"UserConfig": {"BetaKey": "public_test_build"}}), "public_test_build")

    def test_unknown_beta_branch_fails_closed(self):
        with self.assertRaises(phase2.Phase2Error):
            phase2.branch_for_manifest({"UserConfig": {"BetaKey": "private_branch"}})

    def test_versioned_mapping_name_yields_engine_and_build(self):
        with tempfile.TemporaryDirectory() as tmp:
            mapping = Path(tmp) / "Augusta-5.7.4-3178075+++Augusta+release-0.6.0.0-5e627997.usmap"
            mapping.write_bytes(b"\xc40\x04\x00")
            value = phase2.mapping_metadata(mapping)
        self.assertEqual(value["engine"], "GAME_UE5_7")
        self.assertEqual(value["game_release"], "0.6.0.0")
        self.assertEqual(value["unreal_changelist"], "3178075")

    def test_branch_probe_uses_creature_table_equipment_and_newer_release(self):
        paths = [
            "Augusta/Content/Releases/Release_0_6_0/Blueprints/Creatures/Termites/BP_Termite_King_Bestiary.uasset",
            "Augusta/Content/_Dev/DataTables/DT_StatusEffects.uasset",
            "Augusta/Content/Releases/Release_0_6_0/Blueprints/Items/BP_Acorn_Armor.uasset",
            "Augusta/Content/Releases/Release_0_8/Dialogue/conversations.uasset",
        ]
        selected = phase2._probe_assets(paths, ["0.6.0", "0.8"], "0.6.0.0")
        self.assertEqual(len(selected), 4)
        self.assertTrue(any("DT_StatusEffects" in p for p in selected))
        self.assertTrue(any("conversations" in p for p in selected))


class ContentCacheTests(unittest.TestCase):
    def test_container_hash_is_reused_for_unchanged_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            container = root / "sample.utoc"
            container.write_bytes(b"unchanged test package header")
            db = phase2.init_db(root / "cache.sqlite")
            first, fingerprint_one, reused_one = phase2._hash_containers(db, root)
            db.commit()
            second, fingerprint_two, reused_two = phase2._hash_containers(db, root)
            db.commit()
            db.close()
            self.assertEqual(first[0]["sha256"], second[0]["sha256"])
            self.assertEqual(fingerprint_one, fingerprint_two)
            self.assertEqual(reused_one, 0)
            self.assertEqual(reused_two, 1)

    def test_branch_diff_preserves_independent_snapshots_and_reuse(self):
        with tempfile.TemporaryDirectory() as tmp:
            db_path = Path(tmp) / "snapshots.sqlite"
            db = phase2.init_db(db_path)
            values = [
                ("stable-001", "stable", "100", "stable-fp", "common", "stable-only"),
                ("test-001", "public_test_build", "200", "test-fp", "common", "test-only"),
            ]
            for sid, branch, build, fp, shared, extra in values:
                db.execute(
                    "INSERT INTO snapshots(snapshot_id,game,branch,build_id,content_releases,engine,mapping_sha256,manifest_sha256,source_fingerprint,created_at,last_seen) VALUES(?,?,?,?,?,?,?,?,?,?,?)",
                    (sid, "grounded2", branch, build, "[]", "GAME_UE5_7", "map", "manifest", fp, sid, sid),
                )
                db.executemany("INSERT INTO snapshot_assets(snapshot_id,asset_path) VALUES(?,?)", [(sid, shared), (sid, extra)])
                db.executemany("INSERT INTO snapshot_files(snapshot_id,relative_path,suffix,size,sha256) VALUES(?,?,?,?,?)", [(sid, "main.utoc", ".utoc", 10, "identical"), (sid, extra + ".ucas", ".ucas", 5, extra)])
            db.commit()
            db.close()
            result = phase2.compare_snapshots(db_path, "stable", "public_test_build")
            self.assertEqual(result["assets"]["common_paths"], 1)
            self.assertEqual(result["assets"]["left_only"], 1)
            self.assertEqual(result["assets"]["right_only"], 1)
            self.assertEqual(result["containers"]["identical_content_hashes_reusable"], 1)


if __name__ == "__main__":
    unittest.main()
