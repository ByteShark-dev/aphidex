import unittest
import json
import sqlite3
import tarfile
import tempfile
from pathlib import Path
from unittest import mock

import update_engine


class UpdatePlanningTests(unittest.TestCase):
    def test_identical_indexed_snapshot_does_not_call_snapshot_writer(self):
        detected = {"stable_during_detection": True, "snapshot_matches_existing": True,
                    "snapshot_id": "cached-snapshot", "source_fingerprint": "source-fp",
                    "container_hashes_reused": 5, "container_bytes_read": 0}
        with mock.patch.object(update_engine, "detect_current", return_value=detected), \
                mock.patch.object(update_engine.phase2, "create_snapshot") as create:
            snapshot_id, metrics = update_engine._acquire_snapshot({}, Path("local-config.json"), "grounded1")
        self.assertEqual(snapshot_id, "cached-snapshot")
        self.assertTrue(metrics["snapshot_reused_without_reindex"])
        create.assert_not_called()

    def test_changed_container_invalidates_all_domains_conservatively(self):
        plan = update_engine.impact_plan({
            "container_changes": {"added": [], "removed": [], "changed": ["pakchunk0.utoc"]},
            "package_changes": {"added": [], "removed": []},
            "previous_snapshot_id": "old", "previous_build_id": "10",
            "build_unchanged": False, "mapping_unchanged": True,
        })
        self.assertEqual(plan["invalidation"], "conservative_domain_wide")
        self.assertEqual(set(plan["domains"].values()), {"run"})
        self.assertTrue(plan["build_changed"])
        self.assertEqual(plan["changed_container_count"], 1)

    def test_mapping_change_runs_engines_even_when_containers_match(self):
        plan = update_engine.impact_plan({
            "container_changes": {"added": [], "removed": [], "changed": []},
            "package_changes": {"added": [], "removed": []},
            "previous_snapshot_id": "old", "previous_build_id": "10",
            "build_unchanged": True, "mapping_unchanged": False,
            "mapping_compatibility": {"status": "verified"},
        })
        self.assertTrue(plan["mapping_changed"])
        self.assertFalse(plan["no_op"])
        self.assertEqual(set(plan["domains"].values()), {"run"})

    def test_changed_mapping_without_compatibility_blocks_engines(self):
        plan = update_engine.impact_plan({
            "container_changes": {"added": [], "removed": [], "changed": []},
            "package_changes": {"added": [], "removed": []},
            "previous_snapshot_id": "old", "previous_build_id": "10",
            "build_unchanged": True, "mapping_unchanged": False,
            "mapping_compatibility": {"status": "changed_mapping_requires_validation"},
        })
        self.assertTrue(plan["blocked"])
        self.assertFalse(plan["mapping_compatible"])
        self.assertEqual(set(plan["domains"].values()), {"blocked"})

    def test_build_metadata_only_change_does_not_reprocess_domains(self):
        plan = update_engine.impact_plan({
            "container_changes": {"added": [], "removed": [], "changed": []},
            "package_changes": {"added": [], "removed": []},
            "previous_snapshot_id": "old", "previous_build_id": "10",
            "build_unchanged": False, "mapping_unchanged": True,
        })
        self.assertTrue(plan["build_changed"])
        self.assertEqual(set(plan["domains"].values()), {"reuse"})
        self.assertFalse(plan["no_op"])
        self.assertEqual(plan["changed_container_count"], 0)

    def test_package_inventory_change_is_not_hidden_by_partial_graph(self):
        plan = update_engine.impact_plan({
            "container_changes": {"added": [], "removed": [], "changed": []},
            "package_changes": {"added": ["/Game/NewAsset"], "removed": []},
            "previous_snapshot_id": "old", "previous_build_id": "10",
            "build_unchanged": True, "mapping_unchanged": True,
        })
        self.assertFalse(plan["no_op"])
        self.assertEqual(set(plan["domains"].values()), {"run"})

    def test_first_snapshot_runs_engines(self):
        plan = update_engine.impact_plan({
            "container_changes": {"added": [], "removed": [], "changed": []},
            "package_changes": {"added": [], "removed": []},
            "previous_snapshot_id": None, "previous_build_id": None,
            "build_unchanged": False, "mapping_unchanged": False,
        })
        self.assertTrue(plan["baseline_missing"] if "baseline_missing" in plan else not plan["no_op"])
        self.assertFalse(plan["no_op"])
        self.assertEqual(set(plan["domains"].values()), {"run"})

    def test_semantic_diff_never_calls_missing_records_deletions_without_complete_scan(self):
        old = {"creature-1": {"health": 10}, "creature-2": {"health": 20}}
        current = {"creature-1": {"health": 12}, "creature-3": {"health": 30}}
        diff = update_engine.semantic_record_diff(old, current, complete=False)
        self.assertEqual(diff["new"], ["creature-3"])
        self.assertEqual(diff["modified"], [{"id": "creature-1", "fields": [{"field": "health", "change": "modified", "before": 10, "after": 12}]}])
        self.assertEqual(diff["removed_confirmed"], [])
        self.assertEqual(diff["not_found_unknown"], ["creature-2"])

    def test_complete_source_can_confirm_removal(self):
        diff = update_engine.semantic_record_diff({"old": {"x": 1}}, {}, complete=True)
        self.assertEqual(diff["removed_confirmed"], ["old"])
        self.assertEqual(diff["not_found_unknown"], [])

    def test_variant_markers_cover_raid_and_boss_records(self):
        self.assertTrue(update_engine._is_variant_record("BlackOxBeetleORC", {"data": {"id": "BlackOxBeetleORC"}}))
        self.assertTrue(update_engine._is_variant_record("BroodmotherPhase2", {"data": {"combatModifiers": ["phase"]}}))
        self.assertFalse(update_engine._is_variant_record("BlackOxBeetle", {"data": {"health": 100}}))

    def test_private_paths_are_removed_from_reports_without_touching_values(self):
        value = {"path": "/private/game/file", "status": "failed", "reason": "Mapping incompatible",
                 "nested": {"activePath": "/private/cache/image.png", "count": 3}}
        clean = update_engine._redact_local_paths(value)
        self.assertNotIn("path", clean)
        self.assertEqual(clean["status"], "failed")
        self.assertEqual(clean["reason"], "Mapping incompatible")
        self.assertEqual(clean["nested"], {"count": 3})
        self.assertEqual(update_engine._redact_local_paths({"reason": "/mnt/F/private/file"}),
                         {"reason": "<local-path>"})

    def test_candidate_summary_keeps_change_plan_and_staging_policy(self):
        package = {"schema": update_engine.UPDATE_SCHEMA, "run_id": "test", "status": "no_change",
                   "identity": {"game": "grounded2", "snapshot_id": "snap", "branch": "public_test_build", "build_id": "123"},
                   "plan": {"no_op": True}, "changes": {"semantic": {"entities": {"new": []}}},
                   "domains": {"data": {"status": "reused"}}, "pending_dependencies": {},
                   "validation": {"catalog_mutation": False}, "metrics": {}, "archive": {"status": "verified"}}
        summary = update_engine._candidate_summary(package)
        self.assertTrue(summary["plan"]["no_op"])
        self.assertFalse(summary["validation"]["catalog_mutation"])

    def test_snapshot_changes_cover_variant_rebalance_loot_translation_and_texture(self):
        db = sqlite3.connect(":memory:")
        db.row_factory = sqlite3.Row
        db.executescript("""
            CREATE TABLE snapshot_files(snapshot_id TEXT,relative_path TEXT,sha256 TEXT);
            CREATE TABLE snapshot_assets(snapshot_id TEXT,asset_path TEXT);
            CREATE TABLE graph_scan_state(snapshot_id TEXT,status TEXT);
            CREATE TABLE graph_edges(snapshot_id TEXT,source_package TEXT,target_path TEXT,resolution TEXT);
            CREATE TABLE data_engine_baselines(snapshot_id TEXT,game TEXT,category TEXT,entity_id TEXT,record_json TEXT,coverage_status TEXT,created_at TEXT);
            CREATE TABLE localization_texts(snapshot_id TEXT,identity_sha256 TEXT,requested_culture TEXT,resolved_text TEXT,resolution_status TEXT,source_package TEXT,field_path TEXT);
            CREATE TABLE graphics_assets(snapshot_id TEXT,asset_path TEXT,resource_type TEXT,entity_id TEXT,source_mip_sha256 TEXT,png_sha256 TEXT);
        """)
        def baseline(snapshot, category, entity, data):
            db.execute("INSERT INTO data_engine_baselines VALUES(?,?,?,?,?,?,?)",
                       (snapshot, "grounded2", category, entity, json.dumps({"data": data}), "complete", "now"))
        for snapshot in ("old", "new"):
            db.execute("INSERT INTO snapshot_files VALUES(?,?,?)", (snapshot, "chunk.utoc", "same"))
            db.execute("INSERT INTO snapshot_assets VALUES(?,?)", (snapshot, "/Game/Shared"))
        baseline("old", "creature", "Spider", {"health": 100})
        baseline("old", "creature", "SpiderORCRaid", {"health": 400})
        baseline("new", "creature", "Spider", {"health": 120})
        baseline("new", "creature", "SpiderORCRaid", {"health": 500})
        baseline("new", "creature", "MantisOGRR", {"health": 900})
        baseline("old", "loot", "Spider", {"quantity": 1})
        baseline("new", "loot", "Spider", {"quantity": 2})
        baseline("old", "weapons", "Club", {"damage": 100})
        baseline("new", "weapons", "Club", {"damage": 100})
        db.execute("INSERT INTO localization_texts VALUES('old','id1','en','Old','resolved','/Game/A','Name')")
        db.execute("INSERT INTO localization_texts VALUES('new','id1','en','New','resolved','/Game/A','Name')")
        db.execute("INSERT INTO localization_texts VALUES('new','id2','en','Added','resolved','/Game/B','Name')")
        db.execute("INSERT INTO graphics_assets VALUES('old','/Game/Card','creature-card','Spider','src-a','png-a')")
        db.execute("INSERT INTO graphics_assets VALUES('new','/Game/Card','creature-card','Spider','src-b','png-b')")
        changes = update_engine._snapshot_changes(db, "grounded2", "old", "new", {})
        self.assertEqual(changes["semantic"]["entities"]["modified"][0]["id"], "Spider")
        self.assertIn("SpiderORCRaid", [item["id"] for item in changes["semantic"]["variants"]["modified"]])
        self.assertIn("MantisOGRR", changes["semantic"]["variants"]["new"])
        self.assertEqual(changes["semantic"]["loot"]["modified"][0]["id"], "Spider")
        self.assertEqual(len(changes["localization"]["changed"]), 1)
        self.assertEqual(len(changes["localization"]["new"]), 1)
        self.assertEqual(changes["graphics"]["modified"][0]["after"], "png-b")
        self.assertEqual(changes["semantic"]["domains"]["weapons"]["modified"], [])
        db.close()

    def test_resume_stage_lookup_uses_latest_attempt_per_stage(self):
        db = sqlite3.connect(":memory:")
        db.row_factory = sqlite3.Row
        db.execute("CREATE TABLE update_stage_runs(run_id TEXT,stage TEXT,attempt INTEGER,status TEXT)")
        db.executemany("INSERT INTO update_stage_runs VALUES('r',?,?,?)", [
            ("data", 1, "completed"), ("graphics", 1, "partial"), ("graphics", 2, "running")])
        self.assertEqual(update_engine._run_started_stages(db, "r"), {"graphics": "running", "data": "completed"})
        db.close()

    def test_archive_failure_preserves_candidate_for_resume_or_retry(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            candidate = root / "candidate.json"
            candidate.write_text("{}", encoding="utf-8")
            result = update_engine._archive_candidate({"paths": {"graphicsArchiveRoot": str(root / "not-mounted")}},
                                                       candidate, "run", "grounded1", "local", "hash")
            self.assertEqual(result["status"], "pending")
            self.assertTrue(candidate.is_file())


if __name__ == "__main__":
    unittest.main()
