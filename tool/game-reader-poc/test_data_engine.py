import json
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import data_engine


class DataEngineTests(unittest.TestCase):
    def test_registry_points_to_existing_g2_rules_without_copying_them(self):
        registry = data_engine.load_registry()
        creature = registry["games"]["grounded2"]["categories"]["creature"]
        self.assertEqual(creature["identification"]["bestiaryTable"], "/Game/Blueprints/DataTables/Table_Bestiary")
        self.assertIn("G2Extractor.extract_character", creature["normalizerSources"])
        self.assertIn("SpiderDivingBellOGRE", registry["games"]["grounded2"]["sampleEntityIds"])
        self.assertEqual(registry["games"]["grounded1"]["normalizer"], None)
        self.assertEqual(registry["version"], data_engine.REGISTRY_VERSION)
        self.assertEqual(registry["games"]["grounded1"]["categories"]["creature"]["structuralAdapter"], "tool/game-reader-poc/structure_matrix.py:MaineAdapter")

    def test_unreal_reference_scanner_normalizes_object_paths_and_ignores_scripts(self):
        refs = data_engine._record_references({"path": "/Game/Creatures/BP_A.BP_A_C", "external": "/Script/Engine.Actor", "other": "/Engine/Transient"})
        self.assertEqual(refs, {"/Game/Creatures/BP_A"})

    def test_fmodel_provider_is_read_only_and_resolves_case_insensitively(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "Exports"
            content = root / "Augusta" / "Content"
            package = content / "Blueprints" / "Creatures" / "BP_Test.json"
            package.parent.mkdir(parents=True)
            (content / "Blueprints").mkdir(exist_ok=True)
            package.write_text("[]", encoding="utf-8")
            provider = data_engine.FModelProvider(root)
            found = provider.package_file("/Game/blueprints/creatures/bp_test")
            self.assertEqual(found.read_text(encoding="utf-8"), "[]")
            self.assertEqual(provider.ensure_packages({"/Game/Blueprints/Creatures/BP_Test"})["reused"], 1)
            self.assertEqual(list(content.rglob("*.json")), [package])

    def test_cue_cache_is_scoped_by_source_metadata_signature(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = sqlite3.connect(":memory:")
            db.row_factory = sqlite3.Row
            try:
                snapshot = db.execute("select 'snapshot-a' as snapshot_id").fetchone()
                config = {"readerProfiles": {"g2": {"scratchRoot": tmp}}}
                first = data_engine.Cue4ParseProvider(config, "grounded2", snapshot, "signature-a")
                second = data_engine.Cue4ParseProvider(config, "grounded2", snapshot, "signature-b")
                self.assertNotEqual(first.cache_root, second.cache_root)
                self.assertIn("signature-a", str(first.cache_root))
                self.assertIn("signature-b", str(second.cache_root))
            finally:
                db.close()

    def test_field_provenance_never_coerces_missing_values_to_zero(self):
        registry = data_engine.load_registry()
        result = data_engine._field_provenance({
            "id": "TermiteKing", "bestiaryRow": "TermiteKing", "characterRow": "Termite_King",
            "blueprint": "/Game/Creatures/BP_TermiteKing", "stats": {"health": 123.0, "stun": None},
            "abilities": {"attacks": []}, "weaknesses": [], "resistances": [], "immunities": [], "statusEffects": [],
            "provenance": {"health": "CharacterData.MaxHealth"},
        }, registry)
        self.assertEqual(result["id"]["kind"], "direct_from_game")
        self.assertEqual(result["stats"]["fields"]["health"]["kind"], "direct_from_game")
        self.assertEqual(result["stats"]["fields"]["stun"]["status"], "unresolved")
        self.assertEqual(result["immunities"]["kind"], "unknown")

    def test_inspection_compacts_arrays_and_never_includes_raw_values_by_default(self):
        compact = data_engine._compact_value([{"damage": 10}, {"damage": 20}])
        self.assertEqual(compact["count"], 2)
        self.assertEqual(compact["item_types"], {"dict": 2})
        self.assertIn("semantic_sha256", compact)
        self.assertNotIn("value", compact)

    def test_detail_output_is_confined_to_private_scratch_and_never_overwrites(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            config = {"readerProfiles": {"g2": {"scratchRoot": str(root)}}}
            data_engine._write_detail(config, "proof/detail.json", {"schema": data_engine.DATA_SCHEMA, "game": "grounded2"})
            out = root / "proof" / "detail.json"
            self.assertEqual(json.loads(out.read_text())['schema'], data_engine.DATA_SCHEMA)
            self.assertEqual(out.stat().st_mode & 0o777, 0o600)
            with self.assertRaises(FileExistsError):
                data_engine._write_detail(config, "proof/detail.json", {"game": "grounded2"})
            with self.assertRaises(RuntimeError):
                data_engine._write_detail(config, "../outside.json", {"game": "grounded2"})

    def test_baseline_schema_isolated_from_catalogue_and_append_is_snapshot_scoped(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = sqlite3.connect(Path(tmp) / "baseline.sqlite")
            data_engine._create_engine_tables(db)
            tables = {row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            self.assertIn("data_engine_baselines", tables)
            self.assertNotIn("catalog", tables)
            self.assertNotIn("creatures", tables)
            db.execute("INSERT INTO data_engine_baselines VALUES(?,?,?,?,?,?,?,?,?,?,?)", ("snap-a", "grounded2", "SpiderDivingBellOGRE", "creature", data_engine.REGISTRY_VERSION, "5.1.1+fixture", "hash-a", "partial", '{"editorial":{"status":"not_loaded_not_modified"}}', "{}", "now"))
            db.execute("INSERT INTO data_engine_baselines VALUES(?,?,?,?,?,?,?,?,?,?,?)", ("snap-b", "grounded2", "SpiderDivingBellOGRE", "creature", data_engine.REGISTRY_VERSION, "5.1.1+fixture", "hash-b", "partial", '{"editorial":{"status":"not_loaded_not_modified"}}', "{}", "now"))
            rows = db.execute("SELECT COUNT(*) FROM data_engine_baselines WHERE entity_id='SpiderDivingBellOGRE'").fetchone()[0]
            self.assertEqual(rows, 2)
            db.close()

    def test_incomplete_result_cannot_replace_verified_semantic_baseline(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = sqlite3.connect(Path(tmp) / "baseline.sqlite")
            data_engine._create_engine_tables(db)
            key = ("snap", "grounded2", "SpiderDivingBellOGRE", "creature", data_engine.REGISTRY_VERSION, "normalizer")
            verified = (*key, "hash-good", "verified_sample", '{"technical":{"stable":true}}', "{}", "now")
            partial = (*key, "hash-partial", "partial", '{"technical":{"stable":false}}', "{}", "later")
            data_engine._upsert_baseline(db, verified)
            data_engine._upsert_baseline(db, partial)
            row = db.execute("SELECT semantic_sha256,coverage_status,record_json FROM data_engine_baselines WHERE snapshot_id='snap'").fetchone()
            self.assertEqual(tuple(row), ("hash-good", "verified_sample", '{"technical":{"stable":true}}'))
            db.close()

    def test_batch_summary_counts_failed_partial_and_unresolved_without_values(self):
        result = data_engine._entity_summary([
            {"status": "partial", "fieldProvenance": {"stats": {"status": "present"}, "immunities": {"status": "unresolved"}}},
            {"status": "failed", "reason": "entity_or_primary_character_not_found"},
        ], 3)
        self.assertEqual(result["entities_discovered"], 3)
        self.assertEqual(result["entities_processed"], 1)
        self.assertEqual(result["partial"], 1)
        self.assertEqual(result["failed"], 1)
        self.assertEqual(result["complete"], 0)
        self.assertEqual(result["unresolved_fields"], {"immunities": 1})

    def test_creature_discovery_requires_a_direct_bestiary_creature_reference(self):
        rows = {
            "AvailableCandidate": {"Creature": {"AssetPathName": "/Game/Creatures/BP_Test.BP_Test_C"}},
            "FileOnly": {"Creature": {"AssetPathName": "None"}},
            "Malformed": {"Creature": "/Game/Creatures/BP_Other"},
        }
        self.assertEqual(data_engine._creature_ids_from_bestiary(rows), {"AvailableCandidate"})

    def test_dependency_batches_respect_reader_limit_and_total_budget(self):
        refs = {f"/Game/Dependency/{i:04d}" for i in range(900)}
        self.assertEqual(len(data_engine._next_dependency_batch(refs, 20)), 250)
        self.assertEqual(len(data_engine._next_dependency_batch(refs, 1790)), 10)
        self.assertEqual(data_engine._next_dependency_batch(refs, 1800), set())

    def test_maine_extraction_preserves_only_its_own_table_evidence(self):
        class Provider:
            def __init__(self, root):
                self.content_root = root
            def package_file(self, package):
                return self.content_root / (package.removeprefix("/Game/") + ".json")
            def ensure_packages(self, packages):
                return {"errors": []}

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for package, rows in ((data_engine.SEED_PACKAGES[0], {"BlackOx": {"Creature": {"AssetPathName": "/Game/Maine/BlackOx"}}}), (data_engine.SEED_PACKAGES[1], {"BlackOxBeetle": {"MaxHealth": 120.0}})):
                path = root / (package.removeprefix("/Game/") + ".json")
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(json.dumps([{"Class": "UScriptClass'DataTable'", "Rows": rows}]), encoding="utf-8")
            results, packages, unresolved = data_engine._maine_table_outputs(Provider(root), ["BlackOx", "Missing"])
            self.assertEqual(results[0]["data"]["maineBestiarySource"]["Creature"]["AssetPathName"], "/Game/Maine/BlackOx")
            self.assertEqual(results[0]["status"], "partial")
            self.assertEqual(results[1]["reason"], "entity_row_not_found_in_maine_tables")
            self.assertEqual(len(packages), 2)
            self.assertEqual(unresolved, [])


if __name__ == "__main__":
    unittest.main()
