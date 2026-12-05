import json
import sqlite3
import tempfile
import unittest
from unittest import mock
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
    def test_reader_inventory_uses_requested_game_profile(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            install = root / "Maine"
            scratch = root / "scratch"
            install.mkdir()
            scratch.mkdir()
            mapping = root / "maine.usmap"
            mapping.write_bytes(b"map")
            config = {
                "paths": {"grounded1Install": str(install)},
                "readerProfiles": {
                    "g1": {"installationPathKey": "grounded1Install", "archiveRelativePath": "Content/Paks", "mappingPath": str(mapping), "engine": "GAME_UE4_27", "scratchRoot": str(scratch)},
                    "g2": {"installationPathKey": "grounded2Install", "archiveRelativePath": "Content/Paks", "mappingPath": str(mapping), "engine": "GAME_UE5_7", "scratchRoot": str(scratch)},
                },
            }
            seen = {}
            def fake_run(profile, command):
                seen["profile"] = command[command.index("--profile") + 1]
                output = scratch / command[command.index("--out") + 1]
                output.write_text("Maine/Content/Blueprints/BP_Test.uasset\n", encoding="utf-8")
                return type("Result", (), {"returncode": 0})()
            with mock.patch.object(phase2, "_run_reader", side_effect=fake_run):
                paths = phase2._inventory(config, install, "Content/Paks", mapping, "g1", "GAME_UE4_27")
            self.assertEqual(seen["profile"], "g1")
            self.assertEqual(paths, ["Maine/Content/Blueprints/BP_Test.uasset"])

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

    def test_semantic_diff_detects_object_property_row_and_reference_changes(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = phase2.init_db(Path(tmp) / "diff.sqlite")
            for sid, build in (("before", "100"), ("after", "101")):
                db.execute(
                    "INSERT INTO snapshots(snapshot_id,game,branch,build_id,content_releases,engine,mapping_sha256,manifest_sha256,source_fingerprint,created_at,last_seen) VALUES(?,?,?,?,?,?,?,?,?,?,?)",
                    (sid, "grounded2", "public_test_build", build, "[]", "GAME_UE5_7", "map", "manifest", sid, sid, sid),
                )
                db.execute("INSERT INTO snapshot_assets VALUES(?,?)", (sid, "Test/BP_Creature.uasset"))
                db.execute("INSERT INTO graph_scan_state VALUES(?,?,?,?,?,?,?)", (sid, "/Game/Test/BP_Creature", "scanned", "semantic", phase2.GRAPH_SCHEMA, sid, None))
            node = "/Game/Test/BP_Creature.BP_Creature_C"
            for sid, digest in (("before", "object-a"), ("after", "object-b")):
                db.execute("INSERT INTO graph_nodes VALUES(?,?,?,?,?,?,?,?,?)", (sid, node, "/Game/Test/BP_Creature", "BP_Creature_C", "object", "BlueprintGeneratedClass", "ClassPath", "SuperPath", digest))
                table_package = "/Game/Test/DT_StatusEffects"
                table_node = table_package + ".DT_StatusEffects"
                db.execute("INSERT INTO snapshot_assets VALUES(?,?)", (sid, "Test/DT_StatusEffects.uasset"))
                db.execute("INSERT INTO graph_scan_state VALUES(?,?,?,?,?,?,?)", (sid, table_package, "scanned", "table-semantic", phase2.GRAPH_SCHEMA, sid, None))
                db.execute("INSERT INTO graph_nodes VALUES(?,?,?,?,?,?,?,?,?)", (sid, table_node, table_package, "DT_StatusEffects", "object", "DataTable", "", "", "unchanged-object-digest"))
            db.executemany("INSERT INTO graph_properties VALUES(?,?,?,?,?)", [
                ("before", node, "Health", "Integer", "10"), ("before", node, "RemovedField", "String", "old"),
                ("after", node, "Health", "Integer", "11"), ("after", node, "AddedField", "String", "new"),
            ])
            db.executemany("INSERT INTO graph_rows VALUES(?,?,?,?,?)", [
                ("before", table_node, "Spiderling", "semantic_runtime_object", "row-a"), ("after", table_node, "Spiderling", "semantic_runtime_object", "row-b"),
            ])
            db.execute("INSERT INTO graph_edges VALUES(?,?,?,?,?,?,?,?,?)", ("before", "edge-old", node, "/Game/Test/BP_Creature", "/Game/Test/OldLoot", "OldLoot", "Loot", "serialized_object_reference_unclassified", "package_path_candidate"))
            db.execute("INSERT INTO graph_edges VALUES(?,?,?,?,?,?,?,?,?)", ("after", "edge-new", node, "/Game/Test/BP_Creature", "/Game/Test/NewLoot", "NewLoot", "Loot", "serialized_object_reference_unclassified", "package_path_candidate"))
            db.commit()
            db.close()
            result = phase2.semantic_diff(Path(tmp) / "diff.sqlite", "before", "after")
            self.assertEqual(result["objects"]["counts"]["modified"], 1)
            self.assertIn((node, "Health"), [tuple(x) for x in result["properties"]["modified"]])
            self.assertIn((node, "AddedField"), [tuple(x) for x in result["properties"]["added"]])
            self.assertIn((node, "RemovedField"), [tuple(x) for x in result["properties"]["removed"]])
            self.assertEqual(result["data_table_rows"]["counts"]["modified"], 1)
            self.assertEqual(result["references"]["counts"], {"added": 1, "removed": 1})

    def test_reverse_walk_handles_cycles_and_respects_depth_limit(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "graph.sqlite"
            db = phase2.init_db(path)
            db.execute("INSERT INTO snapshots(snapshot_id,game,branch,build_id,content_releases,engine,mapping_sha256,manifest_sha256,source_fingerprint,created_at,last_seen) VALUES(?,?,?,?,?,?,?,?,?,?,?)", ("graph", "grounded2", "public_test_build", "1", "[]", "GAME_UE5_7", "map", "manifest", "fp", "now", "now"))
            edges = [("A", "B"), ("B", "C"), ("C", "A")]
            for i, (source, target) in enumerate(edges):
                db.execute("INSERT INTO graph_edges VALUES(?,?,?,?,?,?,?,?,?)", ("graph", str(i), source, source, target, target, "Ref", "test", "package_path_candidate"))
            db.commit()
            db.close()
            forward = phase2.graph_query(path, "graph", "A", depth=5)
            reverse = phase2.graph_query(path, "impact", "A", depth=5)
            self.assertEqual(set(forward["results"]), {"B", "C"})
            self.assertEqual(set(reverse["results"]), {"B", "C"})

    def test_same_branch_new_build_reuses_graph_only_for_identical_source_and_mapping(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = phase2.init_db(Path(tmp) / "reuse.sqlite")
            for sid, build, fingerprint, mapping, engine in (("build-100", "100", "same-fp", "same-map", "GAME_UE5_7"), ("build-101", "101", "same-fp", "same-map", "GAME_UE5_7"), ("build-102", "102", "changed-fp", "same-map", "GAME_UE5_7"), ("build-103", "103", "same-fp", "changed-map", "GAME_UE5_7"), ("build-104", "104", "same-fp", "same-map", "GAME_UE4_27")):
                db.execute("INSERT INTO snapshots(snapshot_id,game,branch,build_id,content_releases,engine,mapping_sha256,manifest_sha256,source_fingerprint,created_at,last_seen) VALUES(?,?,?,?,?,?,?,?,?,?,?)", (sid, "grounded2", "public_test_build", build, "[]", engine, mapping, "manifest", fingerprint, sid, sid))
            db.execute("INSERT INTO graph_scan_state VALUES(?,?,?,?,?,?,?)", ("build-100", "/Game/Creature", "scanned", "digest", phase2.GRAPH_SCHEMA, "now", None))
            db.execute("INSERT INTO graph_query_cache VALUES(?,?,?,?,?,?)", ("build-100", "/Game/Creature", 1, 50, phase2.GRAPH_SCHEMA, '{"root":"/Game/Creature"}'))
            phase2.reuse_graph_cache(db, "build-100", "build-101")
            phase2.reuse_graph_cache(db, "build-100", "build-102")
            phase2.reuse_graph_cache(db, "build-100", "build-103")
            phase2.reuse_graph_cache(db, "build-100", "build-104")
            db.commit()
            copied = db.execute("SELECT COUNT(*) FROM graph_scan_state WHERE snapshot_id='build-101'").fetchone()[0]
            wrong_copy = db.execute("SELECT COUNT(*) FROM graph_scan_state WHERE snapshot_id='build-102'").fetchone()[0]
            wrong_mapping_copy = db.execute("SELECT COUNT(*) FROM graph_scan_state WHERE snapshot_id='build-103'").fetchone()[0]
            wrong_engine_copy = db.execute("SELECT COUNT(*) FROM graph_scan_state WHERE snapshot_id='build-104'").fetchone()[0]
            cache_copied = db.execute("SELECT COUNT(*) FROM graph_query_cache WHERE snapshot_id='build-101'").fetchone()[0]
            self.assertEqual(copied, 1)
            self.assertEqual(wrong_copy, 0)
            self.assertEqual(wrong_mapping_copy, 0)
            self.assertEqual(wrong_engine_copy, 0)
            self.assertEqual(cache_copied, 1)
            db.close()

    def test_package_path_normalization_matches_provider_and_snapshot_paths(self):
        self.assertEqual(phase2._canonical_graph_package("Augusta/Content/Releases/Test/Creature.uasset"), "/Game/Releases/Test/Creature")
        self.assertEqual(phase2._canonical_graph_package("/Game/Releases/Test/Creature.umap"), "/Game/Releases/Test/Creature")
        self.assertEqual(phase2._canonical_query_root("/Game/Releases/Test/Creature.uasset"), "/Game/Releases/Test/Creature")
        self.assertEqual(phase2._canonical_query_root("Releases/Test/Creature"), "/Game/Releases/Test/Creature")

    def test_reader_schema_change_invalidates_graph_cache_but_preserves_snapshots(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "schema.sqlite"
            db = phase2.init_db(path)
            db.execute("INSERT INTO snapshots(snapshot_id,game,branch,build_id,content_releases,engine,mapping_sha256,manifest_sha256,source_fingerprint,created_at,last_seen) VALUES(?,?,?,?,?,?,?,?,?,?,?)", ("keep", "grounded2", "public_test_build", "1", "[]", "GAME_UE5_7", "map", "manifest", "fp", "now", "now"))
            db.execute("INSERT INTO graph_scan_state VALUES(?,?,?,?,?,?,?)", ("keep", "/Game/Old", "scanned", "digest", phase2.GRAPH_SCHEMA, "now", None))
            db.execute("UPDATE graph_schema_meta SET value='old-schema' WHERE key='schema'")
            db.commit(); db.close()
            db = phase2.init_db(path)
            self.assertEqual(db.execute("SELECT COUNT(*) FROM graph_scan_state").fetchone()[0], 0)
            self.assertEqual(db.execute("SELECT COUNT(*) FROM snapshots WHERE snapshot_id='keep'").fetchone()[0], 1)
            db.close()

    def test_graph_query_cache_compacts_payload_without_deleting_graph_facts(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "compact.sqlite"
            db = phase2.init_db(path)
            db.execute("INSERT INTO snapshots(snapshot_id,game,branch,build_id,content_releases,engine,mapping_sha256,manifest_sha256,source_fingerprint,created_at,last_seen) VALUES(?,?,?,?,?,?,?,?,?,?,?)", ("compact", "grounded2", "public_test_build", "1", "[]", "GAME_UE5_7", "map", "manifest", "fp", "now", "now"))
            db.execute("INSERT INTO graph_nodes VALUES(?,?,?,?,?,?,?,?,?)", ("compact", "node", "/Game/Package", "Object", "object", "Class", "", "", "digest"))
            db.execute("INSERT INTO graph_query_cache VALUES(?,?,?,?,?,?)", ("compact", "/Game/Package", 1, 10, phase2.GRAPH_SCHEMA, json.dumps({"root":"/Game/Package","nodes":[{"kind":"package","package":"/Game/Package"}],"edges":[{"source":"node"}],"truncated":False,"unresolvedCount":0})))
            db.commit(); db.close()
            db = phase2.init_db(path)
            db.close()
            db = sqlite3.connect(path)
            db.row_factory = sqlite3.Row
            cached = json.loads(db.execute("SELECT result_json FROM graph_query_cache WHERE snapshot_id='compact'").fetchone()[0])
            self.assertEqual(cached["node_count"], 1)
            self.assertEqual(cached["edge_count"], 1)
            self.assertNotIn("nodes", cached)
            self.assertEqual(db.execute("SELECT COUNT(*) FROM graph_nodes WHERE snapshot_id='compact'").fetchone()[0], 1)
            db.close()

    def test_same_route_without_both_graph_scans_is_reported_unknown_not_unchanged(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "unknown.sqlite"
            db = phase2.init_db(path)
            for sid, build in (("before", "100"), ("after", "101")):
                db.execute("INSERT INTO snapshots(snapshot_id,game,branch,build_id,content_releases,engine,mapping_sha256,manifest_sha256,source_fingerprint,created_at,last_seen) VALUES(?,?,?,?,?,?,?,?,?,?,?)", (sid, "grounded2", "public_test_build", build, "[]", "GAME_UE5_7", "map", "manifest", sid, sid, sid))
                db.execute("INSERT INTO snapshot_assets VALUES(?,?)", (sid, "same/path.uasset"))
            node = "/Game/same/path.Object"
            db.execute("INSERT INTO graph_scan_state VALUES(?,?,?,?,?,?,?)", ("before", "/Game/same/path", "scanned", "before-hash", phase2.GRAPH_SCHEMA, "now", None))
            db.execute("INSERT INTO graph_nodes VALUES(?,?,?,?,?,?,?,?,?)", ("before", node, "/Game/same/path", "Object", "object", "Class", "", "", "old"))
            db.commit(); db.close()
            result = phase2.semantic_diff(path, "before", "after")
            self.assertEqual(result["objects"]["counts"]["modified"], 0)
            self.assertEqual(result["objects"]["counts"]["removed"], 0)
            self.assertEqual(result["packages"]["common_unscanned_or_uncompared"], 1)

    def test_search_cached_inspect_unresolved_and_graphml_queries(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "query.sqlite"
            db = phase2.init_db(path)
            db.execute("INSERT INTO snapshots(snapshot_id,game,branch,build_id,content_releases,engine,mapping_sha256,manifest_sha256,source_fingerprint,created_at,last_seen) VALUES(?,?,?,?,?,?,?,?,?,?,?)", ("query", "grounded2", "public_test_build", "1", "[]", "GAME_UE5_7", "map", "manifest", "fp", "now", "now"))
            node = "/Game/Creature.BP_Creature"
            db.execute("INSERT INTO graph_nodes VALUES(?,?,?,?,?,?,?,?,?)", ("query", node, "/Game/Creature", "BP_Creature", "object", "BlueprintGeneratedClass", "", "", "digest"))
            db.execute("INSERT INTO graph_properties VALUES(?,?,?,?,?)", ("query", node, "Health", "Integer", "value"))
            db.execute("INSERT INTO graph_edges VALUES(?,?,?,?,?,?,?,?,?)", ("query", "edge", node, "/Game/Creature", "/Game/Unknown", "Unknown", "Target", "serialized_object_reference_unclassified", "package_path_candidate"))
            db.commit(); db.close()
            search = phase2.graph_query(path, "search", "Creature")
            inspected = phase2.graph_query(path, "inspect", node)
            unresolved = phase2.graph_query(path, "unresolved")
            graphml = phase2.graph_query(path, "graph", "/Game/Unknown", reverse=True, output_format="graphml")
            self.assertEqual(search["results"][0]["path"], node)
            self.assertEqual(inspected["properties"][0]["property_name"], "Health")
            self.assertEqual(unresolved["pending_or_unresolved"], 1)
            self.assertTrue(graphml.startswith("<?xml"))

    def test_failed_package_read_does_not_leave_partial_objects_or_edges(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = phase2.init_db(Path(tmp) / "failure.sqlite")
            db.execute("INSERT INTO snapshots(snapshot_id,game,branch,build_id,content_releases,engine,mapping_sha256,manifest_sha256,source_fingerprint,created_at,last_seen) VALUES(?,?,?,?,?,?,?,?,?,?,?)", ("failure", "grounded2", "public_test_build", "1", "[]", "GAME_UE5_7", "map", "manifest", "fp", "now", "now"))
            result = {"root": "/Game/Bad", "nodes": [
                {"kind": "object", "path": "/Game/Bad.Partial", "package": "/Game/Bad", "name": "Partial", "className": "Blueprint", "semanticSha256": "partial", "properties": [], "rows": []},
                {"kind": "package", "path": "/Game/Bad", "package": "/Game/Bad", "name": "Bad", "className": "Package", "semanticSha256": None, "properties": [], "rows": [], "error": "MappingError"},
            ], "edges": [{"source": "/Game/Bad.Partial", "target": "/Game/Other", "field": "Reference", "relation": "unclassified", "resolution": "unresolved"}]}
            phase2._store_graph_result(db, "failure", result)
            state = db.execute("SELECT status FROM graph_scan_state WHERE snapshot_id='failure'").fetchone()[0]
            node_kinds = [row[0] for row in db.execute("SELECT kind FROM graph_nodes WHERE snapshot_id='failure'")]
            edges = db.execute("SELECT COUNT(*) FROM graph_edges WHERE snapshot_id='failure'").fetchone()[0]
            db.close()
            self.assertEqual(state, "failed")
            self.assertEqual(node_kinds, ["package"])
            self.assertEqual(edges, 0)


if __name__ == "__main__":
    unittest.main()
