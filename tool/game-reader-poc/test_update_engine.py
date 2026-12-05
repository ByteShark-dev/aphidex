import unittest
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
        })
        self.assertTrue(plan["mapping_changed"])
        self.assertFalse(plan["no_op"])
        self.assertEqual(set(plan["domains"].values()), {"run"})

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


if __name__ == "__main__":
    unittest.main()
