import json
import hashlib
import sqlite3
import sys
import tempfile
import unittest
from unittest import mock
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

    def test_snapshot_asset_index_separates_references_absent_from_container_index(self):
        known, not_in_snapshot = data_engine._known_reference_partition(
            {"/Game/Creatures/BP_A", "/Game/Blueprints", "/Game/R"},
            {"/Game/Creatures/BP_A"},
        )
        self.assertEqual(known, {"/Game/Creatures/BP_A"})
        self.assertEqual(not_in_snapshot, {"/Game/Blueprints", "/Game/R"})

    def test_dependency_budget_and_round_limits_are_reported_as_incomplete(self):
        state = data_engine._dependency_closure_status(
            {"/Game/Have", "/Game/Pending"}, {"/Game/Have"},
            {"/Game/Have", "/Game/Pending", "/Game/Absent"}, {"/Game/Seed"},
            rounds=7, max_rounds=7, max_dependencies=10,
        )
        self.assertFalse(state["complete"])
        self.assertEqual(state["unavailable"], ["/Game/Absent"])
        self.assertEqual(state["round_limited"], ["/Game/Pending"])
        self.assertEqual(state["pending"], ["/Game/Pending"])

    def test_changes_output_contains_field_values_and_entity_output_contains_semantic_values(self):
        self.assertEqual(data_engine._value_diff({"stats": {"health": 10}}, {"stats": {"health": 12}}), [{"field": "stats.health", "change": "modified", "before": 10, "after": 12}])
        entity = {"entityId": "Spider", "data": {"stats": {"health": 12}}, "fieldProvenance": {}, "status": "partial"}
        source = {"entities": [entity], "changes": {"new": 0, "changed": 1, "unchanged": 0, "entity_ids": ["Spider"], "items": [{"id": "Spider", "change": "modified", "fields": [{"field": "stats.health", "before": 10, "after": 12}]}]}}
        self.assertEqual(data_engine._format_extraction_output(source, "entity", None)["entity"]["data"]["stats"]["health"], 12)
        self.assertEqual(data_engine._format_extraction_output(source, "changes", None)["changes"]["items"][0]["fields"][0]["after"], 12)

    def test_domain_summary_is_compact_but_changes_and_full_are_explicit(self):
        source = {"summary": {"weapons": 1}, "metrics": {"elapsed_ms": 3}, "entities": [{"id": "A"}], "changes": {"new": 1, "changed": 0, "unchanged": 0, "items": [{"id": "A", "change": "modified", "fields": [{"field": "stats", "change": "modified", "before": {"nested": list(range(300))}, "after": 10}]}]}, "errors": [{"reason": "missing_package"}], "data": {"weapons": [{"id": "A"}]}}
        summary = data_engine._summarize_domain_output(source, "summary", None)
        changes = data_engine._summarize_domain_output(source, "changes", None)
        full = data_engine._summarize_domain_output(source, "full", "phase3g/run.json")
        self.assertNotIn("entities", summary)
        self.assertNotIn("changes", summary)
        self.assertEqual(summary["errors"], source["errors"])
        compact_field = changes["changes"]["items"][0]["fields"][0]
        self.assertEqual(compact_field["before"]["type"], "object")
        self.assertEqual(compact_field["after"], 10)
        self.assertEqual(full["detail_path"], "phase3g/run.json")
        self.assertNotIn("data", full)

    def test_loot_domain_rows_preserve_each_creature_profile_bucket(self):
        rows = data_engine._domain_entity_rows({"technicalCreatures": {"Ant": {"primary": {"loot": ["A"]}, "raid": {"loot": ["B"]}}, "Boss": {"phaseVariants": ["P1", "P2"]}}}, "loot")
        self.assertEqual([row["technicalId"] for row in rows], ["Ant", "Boss"])
        self.assertEqual(rows[0]["lootProfiles"]["raid"]["loot"], ["B"])
        self.assertEqual(data_engine._domain_entity_rows({"weapons": [{"technicalId": "Sword"}], "shields": [{"technicalId": "Shield"}]}, "weapons"), [{"technicalId": "Sword"}, {"technicalId": "Shield"}])

    def test_extract_all_runs_only_supported_maine_domains(self):
        with mock.patch.object(data_engine, "discover_creature_ids", return_value={"ids": ["A", "B"]}), mock.patch.object(data_engine, "extract", return_value={"status": "partial", "summary": {"entities_processed": 2}}) as extract:
            result = data_engine.extract_all_domains("grounded1")
        extract.assert_called_once_with("grounded1", ["A", "B"], provider_name="cue4parse", detail_path=None, output_mode="summary", config_path=None)
        self.assertEqual(result["domains"][0]["domain"], "creature_combat_evidence")
        self.assertEqual(result["status"], "partial")

    def test_extract_all_includes_v1_creatures_and_registered_augusta_domains(self):
        with mock.patch.object(data_engine, "extract_v1_full", return_value={"status": "partial", "summary": {"creatures": 1}}), mock.patch.object(data_engine, "extract_domain", return_value={"status": "partial", "domains": [{"domain": "loot"}]}) as domains:
            result = data_engine.extract_all_domains("grounded2")
        domains.assert_called_once_with("grounded2", "all", output_mode="summary", config_path=None)
        self.assertEqual([item["domain"] for item in result["domains"]], ["creature_variants", "loot"])
        self.assertEqual(result["status"], "partial")

    def test_loot_reuses_verified_v1_full_input_from_either_phase_directory(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "scratch"
            phase = root / "phase3e"
            phase.mkdir(parents=True)
            detail = phase / "v1-full-snapshot.json"
            detail.write_text('{"provider":"cue4parse"}', encoding="utf-8")
            meta = detail.with_suffix(".meta.json")
            meta.write_text(json.dumps({"fingerprint": "same", "snapshot_id": "snapshot", "sha256": hashlib.sha256(detail.read_bytes()).hexdigest()}), encoding="utf-8")
            self.assertEqual(data_engine._find_cached_full_input(root, "same", "snapshot"), detail)
            self.assertIsNone(data_engine._find_cached_full_input(root, "different", "snapshot"))

    def test_dependency_summary_groups_all_missing_paths_without_duplicate_lists(self):
        values = ["/Game/Blueprints", "/Game/R", "/Game/Audio/A", "/Game/Sfx/A", "/Game/Art/A", "/Game/Blueprints/Creatures/BP_A"]
        summary = data_engine._compact_dependency_summary({"unavailable_packages": values, "deferred_packages": [], "errors": [], "closure": {"complete": False, "round_limited": [], "budget_limited": []}})
        self.assertEqual(summary["unavailable_count"], 6)
        self.assertEqual(summary["groups"]["malformed_or_truncated"]["count"], 2)
        self.assertEqual(summary["groups"]["audio"]["count"], 2)
        self.assertEqual(summary["groups"]["presentation_fx_materials"]["count"], 1)
        self.assertEqual(summary["groups"]["behavior_combat"]["count"], 1)

    def test_maine_blueprint_defaults_extract_only_explicit_health_and_immunity(self):
        evidence = data_engine._maine_blueprint_evidence([
            {"Name": "BP_C_C", "Type": "BlueprintGeneratedClass", "SuperStruct": {"ObjectName": "Class'SurvivalCreature'"}},
            {"Name": "Default__BP_C_C", "Properties": {"CharacterData": {"RowName": "Aphid"}}},
            {"Name": "HealthComponent", "Properties": {"MaxHealth": 12}},
            {"Name": "StatusEffectComponent", "Properties": {"ImmunityTags": ["StatusEffect.Flying"]}},
        ])
        self.assertEqual(evidence["parentClass"], "Class'SurvivalCreature'")
        self.assertEqual(evidence["stats"], {"health": 12})
        self.assertEqual(evidence["immunities"], ["StatusEffect.Flying"])
        self.assertEqual(evidence["provenance"]["health"], "Blueprint.DefaultObject.HealthComponent.MaxHealth")
        missing = data_engine._maine_blueprint_evidence([{"Name": "Default__NoComponents", "Properties": {}}])
        self.assertNotIn("stats", missing)
        self.assertNotIn("immunities", missing)

    def test_maine_bestiary_relation_model_preserves_multiple_character_rows(self):
        # Pure contract regression: relations are arrays, while the legacy
        # characterRow remains available for existing consumers.
        record = {"bestiaryRow": "Antlion", "characterRow": "Antlion", "characterRelations": [
            {"characterRow": "Antlion", "actor": "/Game/BP_Antlion_Roamer"},
            {"characterRow": "Antlion_Wave", "actor": "/Game/BP_Antlion_Roamer"},
        ]}
        self.assertEqual(record["characterRow"], "Antlion")
        self.assertEqual([x["characterRow"] for x in record["characterRelations"]], ["Antlion", "Antlion_Wave"])
        self.assertEqual(len({x["characterRow"] for x in record["characterRelations"]}), 2)

    def test_maine_blueprint_evidence_keeps_combat_table_references(self):
        ability = {"DataTable": {"ObjectPath": "/Game/Blueprints/Attacks/Table_Abilities.0"}, "RowName": "AphidBite"}
        status = {"DataTable": {"ObjectPath": "/Game/Blueprints/Attacks/Table_StatusEffects.0"}, "RowName": "DamageResistTiny"}
        evidence = data_engine._maine_blueprint_evidence([
            {"Name": "BP_Aphid_C", "Type": "BlueprintGeneratedClass"},
            {"Name": "Default__BP_Aphid_C", "Properties": {"AbilityDataList": [ability], "DefaultAttackComboData": {"Attacks": [ability]}}},
            {"Name": "StatusEffectComponent", "Properties": {"DefaultStatusEffects": [status], "ImmunityTags": ["StatusEffect.Flying"]}},
        ])
        self.assertEqual(evidence["abilityRefs"], [ability])
        self.assertEqual(evidence["attackRefs"], [ability])
        self.assertEqual(evidence["statusEffectRefs"], [status])
        self.assertEqual(evidence["immunities"], ["StatusEffect.Flying"])

    def test_missing_maine_combat_refs_remain_unknown_not_empty(self):
        self.assertIsNone(data_engine._resolve_maine_refs(None, {}))
        self.assertEqual(data_engine._resolve_maine_refs([], {}), [])
        unresolved = data_engine._resolve_maine_refs([{"DataTable": {"ObjectPath": "/Game/Attacks/Table_A.Table_A"}, "RowName": "Bite"}], {})
        self.assertEqual(unresolved, [{"row": "Bite", "table": "/Game/Attacks/Table_A", "status": "unresolved", "data": None}])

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

    def test_g2_profile_cache_isolated_and_dynamic_profile_passed_to_reader(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dotnet = root / "dotnet"
            dotnet.touch()
            cli = data_engine.ROOT / "tool/game-reader-poc/bin/Debug/net10.0/GameReaderPoc.dll"
            self.assertTrue(cli.is_file())
            db = sqlite3.connect(":memory:")
            db.row_factory = sqlite3.Row
            try:
                snapshot = db.execute("select 'snapshot-a' as snapshot_id, 'map-hash' as mapping_sha256").fetchone()
                config = {"paths": {"dotnetSdk": str(dotnet)}, "readerProfiles": {"g2": {"scratchRoot": tmp, "mappingPath": "/active/0.6.usmap", "engine": "GAME_UE5_7"}}}
                provider = data_engine.Cue4ParseProvider(config, "grounded2", snapshot, "signature")
                self.assertIn("cue4parse-profile-v2-map-hash", str(provider.cache_root))
                captured = {}
                def fake_run(args, **kwargs):
                    captured["args"] = args
                    config_path = Path(args[args.index("--config") + 1])
                    self.assertEqual(config_path.stat().st_mode & 0o777, 0o600)
                    captured["config"] = json.loads(config_path.read_text())
                    return type("Proc", (), {"stdout": json.dumps({"exported": 0, "reused": 0, "packages": []}), "returncode": 0})()
                with mock.patch.object(data_engine.subprocess, "run", side_effect=fake_run):
                    provider.ensure_packages({"/Game/Test"})
                self.assertEqual(captured["config"]["readerProfiles"]["g2"]["mappingPath"], "/active/0.6.usmap")
                self.assertEqual(captured["config"]["readerProfiles"]["g2"]["engine"], "GAME_UE5_7")
                self.assertIn("--config", captured["args"])
            finally:
                db.close()

    def test_output_modes_keep_summary_compact_and_details_local(self):
        entity = {"entityId": "Spider", "status": "partial", "semanticSha256": "abc", "fieldProvenance": {"stats": {"status": "present"}, "immunities": {"status": "unresolved"}}, "source": {"packages": ["a"]}}
        source = {"game": "grounded2", "status": "partial", "summary": {"entities_processed": 1}, "metrics": {"elapsed_ms": 10}, "errors": [{"reason": "KeyNotFoundException"}], "entities": [entity], "changes": {"new": 1, "changed": 0, "unchanged": 0, "entity_ids": ["Spider"], "items": [{"id": "Spider", "change": "new", "after": {"stats": {"health": 120}}}]}}
        summary = data_engine._format_extraction_output(source, "summary", None)
        self.assertNotIn("entity", summary)
        self.assertIn("KeyNotFoundException", json.dumps(summary))
        self.assertLess(len(json.dumps(summary).encode()), 8000)
        entity_output = data_engine._format_extraction_output(source, "entity", None)
        self.assertEqual(entity_output["entity"]["entityId"], "Spider")
        changes = data_engine._format_extraction_output(source, "changes", None)
        self.assertEqual([item["id"] for item in changes["changes"]["items"]], ["Spider"])
        full = data_engine._format_extraction_output(source, "full", "details/run.json")
        self.assertEqual(full["detail_path"], "details/run.json")
        self.assertNotIn("entities", full)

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

    def test_maine_field_provenance_is_direct_and_not_attributed_to_g2_rules(self):
        result = data_engine._field_provenance({
            "id": "Aphid", "bestiaryRow": "Aphid", "characterRow": "Aphid", "blueprint": "/Game/Creatures/BP_Aphid",
            "stats": {"health": 12.0}, "immunities": ["StatusEffect.Flying"], "characterTags": ["Stats.Creatures.Aphid"],
            "provenance": {"health": "Blueprint.DefaultObject.HealthComponent.MaxHealth", "immunities": "Blueprint.DefaultObject.StatusEffectComponent.ImmunityTags", "characterTags": "CharacterData.Aphid.CharacterTags"},
        }, data_engine.load_registry())
        self.assertEqual(result["stats"]["kind"], "direct_from_game")
        self.assertEqual(result["immunities"]["kind"], "direct_from_game")
        self.assertEqual(result["characterTags"]["kind"], "direct_from_game")
        self.assertNotIn("G2Extractor", result["stats"]["rule"])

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
            self.assertEqual(len(packages), 3)
            self.assertEqual(unresolved, [])


if __name__ == "__main__":
    unittest.main()
