import sqlite3
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import localization_engine


class LocalizationEngineTests(unittest.TestCase):
    def test_discovers_string_table_and_ftext_identities_without_flattening_them(self):
        exports = [{
            "Type": "DataTable",
            "Name": "Table_CharacterData",
            "Rows": {
                "Aphid": {
                    "CharacterName": {"StringTableID": "CreatureNames", "StringID": "Aphid", "StringTableName": "CharacterName"},
                    "Description": {"HistoryType": "Base", "Namespace": "Bestiary", "Key": "Aphid_Desc", "CultureInvariantString": "source"},
                }
            },
        }]
        rows = localization_engine._discover_text_references(exports, "/Game/Blueprints/DataTables/Table_CharacterData")
        self.assertEqual(len(rows), 2)
        string_ref = next(row for row in rows if row["identity_kind"] == "string_table_reference")
        ftext_ref = next(row for row in rows if row["identity_kind"] == "ftext_namespace_key")
        self.assertEqual((string_ref["namespace"], string_ref["key"], string_ref["table_id"], string_ref["table_name"]), (None, "Aphid", "CreatureNames", "CharacterName"))
        self.assertIsNone(string_ref["source_text"])
        self.assertEqual(string_ref["identity_kind"], "string_table_reference")
        self.assertEqual((ftext_ref["namespace"], ftext_ref["key"], ftext_ref["source_text"]), ("Bestiary", "Aphid_Desc", "source"))
        self.assertEqual(string_ref["entity_id"], "Aphid")

    def test_numeric_string_table_ids_are_preserved_without_treating_them_as_locres_keys(self):
        exports = [{"Type": "DataTable", "Name": "Table_CharacterData", "Rows": {"Aphid": {"CharacterName": {"StringTableID": 7, "StringID": 112, "StringTableName": "None"}}}}]
        rows = localization_engine._discover_text_references(exports, "/Game/Table_CharacterData")
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["identity_kind"], "string_table_reference")
        self.assertIsNone(rows[0]["namespace"])
        self.assertEqual((rows[0]["table_id"], rows[0]["key"], rows[0]["table_name"]), ("7", "112", None))

    def test_completed_scan_with_unresolved_string_tables_is_partial(self):
        self.assertEqual(localization_engine._resolution_status(True, {"string_table_reference_unresolved": 12}, True), "partial")
        self.assertEqual(localization_engine._resolution_status(True, {"resolved": 12}, True), "complete")

    def test_bundle_culture_presence_prevents_false_culture_unavailable_status(self):
        requests = [
            {"requestId": "numeric", "identityKind": "string_table_reference"},
            {"requestId": "ftext", "identityKind": "ftext_namespace_key"},
        ]
        resolved = {
            ("numeric", "es-ES"): {"status": "culture_unavailable"},
            ("numeric", "ru"): {"status": "culture_unavailable"},
            ("ftext", "es-ES"): {"status": "culture_unavailable"},
        }
        localization_engine._correct_bundle_culture_statuses(resolved, requests, {"es-ES"})
        self.assertEqual(resolved[("numeric", "es-ES")]["status"], "string_table_reference_unresolved")
        self.assertEqual(resolved[("numeric", "ru")]["status"], "culture_unavailable")
        self.assertEqual(resolved[("ftext", "es-ES")]["status"], "culture_unavailable")

    def test_runtime_request_rows_deduplicate_pairs_and_skip_invalid_or_resolved_ids(self):
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        db.execute("""CREATE TABLE localization_texts(snapshot_id TEXT,identity_kind TEXT,identity_sha256 TEXT,
            table_id TEXT,text_key TEXT,entity_id TEXT,source_package TEXT,field_path TEXT,
            requested_culture TEXT,resolution_status TEXT)""")
        db.execute("""CREATE TABLE localization_string_values(snapshot_id TEXT,identity_sha256 TEXT,
            requested_culture TEXT)""")
        db.executemany("INSERT INTO localization_texts VALUES(?,?,?,?,?,?,?,?,?,?)", [
            ("snap","string_table_reference","a","2","2058","BestiaryLadybugSaddled","/Game/Table_Items_RacingBuggies","LocalizedDisplayName","en","string_table_reference_unresolved"),
            ("snap","string_table_reference","b","2","2058","LadybugBuggy","/Game/Table_Items_RacingBuggies","LocalizedDisplayName","en","string_table_reference_unresolved"),
            ("snap","string_table_reference","c","33","264","Attack","/Game/Table_StatusEffects","DisplayName","en","string_table_reference_unresolved"),
            ("snap","string_table_reference","d","2","-1","NoName","/Game/Table","DisplayName","en","string_table_reference_unresolved"),
            ("snap","string_table_reference","e","2","9","Resolved","/Game/Table","DisplayName","en","resolved"),
        ])
        db.execute("INSERT INTO localization_string_values VALUES('snap','e','en')")
        rows = localization_engine._runtime_request_rows(db, {"snapshot_id":"snap"}, "en")
        self.assertEqual([(r[3],r[4]) for r in rows], [("2","2058"),("33","264")])
        self.assertEqual(rows[0][1], "BestiaryLadybugSaddled")

    def test_runtime_tsv_escaping_round_trips_control_characters(self):
        value = "line one\tline two\nslash \\\r"
        self.assertEqual(localization_engine._tsv_unescape(localization_engine._tsv_escape(value)), value)

    def test_string_table_bundle_indexes_one_based_table_and_entry_ids(self):
        exports = [{
            "Type": "StringTableBundleSet",
            "Properties": {"StringTables": [
                {"Key": "game/gui", "Value": {"Entries": [{"Key": "8", "Value": {"ID": 8, "DefaultText": "Settings"}}]}},
                {"Key": "game/items", "Value": {"Entries": [{"Key": "1065", "Value": {"ID": 1065, "DefaultText": "Black Ox Beetle"}}]}},
            ]},
        }]
        lookup = localization_engine._index_string_bundle(exports)
        self.assertEqual(lookup["entries"][0], {"table_id": "1", "string_id": "8", "table_key": "game/gui", "text": "Settings"})
        self.assertIn({"table_id": "2", "string_id": "1065", "table_key": "game/items", "text": "Black Ox Beetle"}, lookup["entries"])
        self.assertNotIn({"table_id": "1", "string_id": "1065", "table_key": "game/gui", "text": "Black Ox Beetle"}, lookup["entries"])
        self.assertEqual(lookup["table_keys"]["2"], "game/items")

    def test_bundle_merge_requires_table_context_and_uses_latest_release_for_same_context(self):
        old = ((0, 3), {"package":"/Game/Release_0_3/Text_en"}, {"table_key":"game/items","text":"old"}, {"sha256":"old"})
        new = ((0, 6), {"package":"/Game/Release_0_6/Text_en"}, {"table_key":"game/items","text":"new"}, {"sha256":"new"})
        status, chosen, contexts = localization_engine._select_bundle_value([old, new])
        self.assertEqual(status, "resolved")
        self.assertEqual(chosen[2]["text"], "new")
        self.assertEqual(contexts, {"game/items"})
        other_context = ((0, 5), {"package":"/Game/Release_0_5/Text_en"}, {"table_key":"game/areas","text":"wrong-context"}, {"sha256":"other"})
        status, chosen, contexts = localization_engine._select_bundle_value([old, other_context])
        self.assertEqual(status, "ambiguous")
        self.assertIsNone(chosen)
        self.assertEqual(contexts, {"game/items","game/areas"})

    def test_string_bundle_assets_keep_spanish_cultures_separate_and_choose_latest_release(self):
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        db.row_factory = sqlite3.Row
        db.execute("CREATE TABLE snapshot_assets(snapshot_id TEXT,asset_path TEXT)")
        db.executemany("INSERT INTO snapshot_assets VALUES('snap',?)", [
            ("Augusta/Content/Exported/Release_0_1/Localized/enus/Text/Text_enus.uasset",),
            ("Augusta/Content/Exported/Release_0_3/Localized/enus/Text/Text_enus.uasset",),
            ("Augusta/Content/Exported/Release_0_5/Localized/enus/Text/Text_enus.uasset",),
            ("Augusta/Content/Exported/Release_0_6/Localized/enus/Text/Text_enus.uasset",),
            ("Augusta/Content/Exported/Release_0_6/Localized/esmx/Text/Text_esmx.uasset",),
            ("Augusta/Content/Exported/Release_0_6/Localized/eses/Text/Text_eses.uasset",),
            ("Augusta/Content/Exported/Release_0_6/Localized/ptbr/Text/Text_ptbr.uasset",),
        ])
        snapshot = {"snapshot_id": "snap", "game": "grounded2"}
        assets = localization_engine._string_bundle_assets(db, snapshot)
        self.assertEqual([x["bundle_release"] for x in assets["en"]], ["Release_0_1", "Release_0_3", "Release_0_5", "Release_0_6"])
        self.assertEqual(assets["en"][-1]["package"], "/Game/Exported/Release_0_6/Localized/enus/Text/Text_enus")
        self.assertIn("es-MX", assets)
        self.assertIn("es-ES", assets)
        self.assertIn("pt-BR", assets)
        self.assertNotIn("es", assets)

    def test_bundle_culture_tags_include_russian_and_keep_plain_english_distinct(self):
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        db.row_factory = sqlite3.Row
        db.execute("CREATE TABLE snapshot_assets(snapshot_id TEXT,asset_path TEXT)")
        db.executemany("INSERT INTO snapshot_assets VALUES('snap',?)", [
            ("Maine/Content/Exported/BaseGame/Localized/en/Text/Text_en.uasset",),
            ("Maine/Content/Exported/BaseGame/Localized/enus/Text/Text_enus.uasset",),
            ("Maine/Content/Exported/BaseGame/Localized/ruru/Text/Text_ruru.uasset",),
        ])
        assets = localization_engine._string_bundle_assets(db, {"snapshot_id": "snap", "game": "grounded1"})
        self.assertIn("en", assets)
        self.assertIn("en-generic", assets)
        self.assertIn("ru", assets)
        self.assertEqual(assets["ru"][0]["resource_tag"], "ruru")

    def test_default_cultures_exclude_generic_english_without_losing_supported_locales(self):
        cultures = [
            {"culture": "en-generic", "stringTableBundleAvailable": True},
            {"culture": "en", "stringTableBundleAvailable": True},
            {"culture": "es-MX", "stringTableBundleAvailable": True},
            {"culture": "ru", "stringTableBundleAvailable": True},
            {"culture": "fr-FR", "locresFiles": 0},
        ]
        self.assertEqual(localization_engine._default_extraction_cultures(cultures), ["en", "es-MX", "ru"])

    def test_runtime_capture_timestamp_must_be_utc(self):
        self.assertEqual(localization_engine._runtime_capture_utc("2026-12-04T12:00:00Z"), "2026-12-04T12:00:00Z")
        with self.assertRaisesRegex(ValueError, "UTC"):
            localization_engine._runtime_capture_utc("2026-12-04T12:00:00")
        with self.assertRaisesRegex(ValueError, "UTC"):
            localization_engine._runtime_capture_utc("2026-12-04T07:00:00-05:00")

    def test_static_text_is_stored_once_and_entity_rows_link_to_it(self):
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        db.row_factory = sqlite3.Row
        localization_engine._create_tables(db)
        db.execute("CREATE TABLE snapshots(snapshot_id TEXT,game TEXT,branch TEXT,build_id TEXT)")
        db.execute("INSERT INTO snapshots VALUES('snap','grounded1','local','build')")
        snapshot = db.execute("SELECT * FROM snapshots").fetchone()
        references = [{
            "entity_id": entity, "entity_kind": "item", "source_package": "/Game/Table",
            "source_row": entity, "field_path": "DisplayName", "identity_kind": "string_table_reference",
            "identity_sha256": "shared-id", "namespace": None, "key": "1065", "table_id": "2",
            "table_name": None, "source_text": None,
        } for entity in ("ItemA", "ItemB")]
        resolved = {("shared-id", "en"): {
            "requestId": "shared-id", "requestedCulture": "en", "resolvedCulture": "en",
            "value": "Black Ox Beetle", "origin": "obsidian_string_table_bundle", "status": "resolved",
            "resourcePath": "/Game/Exported/BaseGame/Localized/enus/Text/Text_enus",
            "resourceSha256": "bundle-hash",
        }}
        counts = localization_engine._persist_results(db, snapshot, references, ["en"], resolved, "sig")
        self.assertEqual(counts, {"resolved": 2})
        self.assertEqual(db.execute("SELECT COUNT(*) FROM localization_string_values").fetchone()[0], 1)
        self.assertEqual(db.execute("SELECT COUNT(*) FROM localization_texts WHERE resolved_text IS NULL").fetchone()[0], 2)
        linked = db.execute("""SELECT t.entity_id,v.resolved_text,v.resource_path,v.resource_sha256
            FROM localization_texts t JOIN localization_string_values v
              ON v.snapshot_id=t.snapshot_id AND v.identity_sha256=t.identity_sha256
             AND v.requested_culture=t.requested_culture AND v.extraction_signature=t.extraction_signature
            ORDER BY t.entity_id""").fetchall()
        self.assertEqual([tuple(row) for row in linked], [
            ("ItemA", "Black Ox Beetle", "/Game/Exported/BaseGame/Localized/enus/Text/Text_enus", "bundle-hash"),
            ("ItemB", "Black Ox Beetle", "/Game/Exported/BaseGame/Localized/enus/Text/Text_enus", "bundle-hash"),
        ])

    def test_persist_reuses_complete_snapshot_rows_without_rewriting_them(self):
        db = sqlite3.connect(":memory:")
        db.row_factory = sqlite3.Row
        localization_engine._create_tables(db)
        db.execute("CREATE TABLE snapshots(snapshot_id TEXT,game TEXT,branch TEXT,build_id TEXT)")
        db.execute("INSERT INTO snapshots VALUES('snap','grounded1','local','build')")
        snapshot = db.execute("SELECT * FROM snapshots").fetchone()
        ref = {
            "entity_id": "Aphid", "entity_kind": "creature_or_variant", "source_package": "/Game/Table",
            "source_row": "Aphid", "field_path": "Name", "identity_kind": "ftext_namespace_key",
            "identity_sha256": "identity", "namespace": "N", "key": "K", "table_id": None,
            "table_name": None, "source_text": "source",
        }
        first = {("identity", "en"): {"status": "resolved", "resolvedCulture": "en", "value": "localized", "origin": "locres_namespace_key"}}
        self.assertEqual(localization_engine._persist_results(db, snapshot, [ref], ["en"], first, "sig"), {"resolved": 1})
        changed = {("identity", "en"): {"status": "unresolved", "resolvedCulture": None, "value": None, "origin": None}}
        self.assertEqual(localization_engine._persist_results(db, snapshot, [ref], ["en"], changed, "sig"), {"resolved": 1})
        row = db.execute("SELECT resolved_text FROM localization_texts").fetchone()
        self.assertEqual(row["resolved_text"], "localized")
        db.close()

    def test_candidate_selection_is_bounded_and_skips_presentation_tables(self):
        db = sqlite3.connect(":memory:")
        db.execute("CREATE TABLE snapshot_assets(snapshot_id TEXT,asset_path TEXT)")
        db.executemany("INSERT INTO snapshot_assets VALUES('snap',?)", [
            ("Maine/Content/Blueprints/DataTables/Table_Bestiary.uasset",),
            ("Maine/Content/Blueprints/DataTables/Table_Items_Recipes.uasset",),
            ("Maine/Content/Blueprints/DataTables/Table_Zone_Audio.uasset",),
            ("Maine/Content/Blueprints/DataTables/Table_Zone_Ant_OneShots.uasset",),
            ("Maine/Content/Blueprints/DataTables/GlobalItemData.uasset",),
        ])
        snapshot = {"snapshot_id": "snap"}
        packages = localization_engine._candidate_packages(db, snapshot)
        self.assertIn("/Game/Blueprints/DataTables/Table_Bestiary", packages)
        self.assertIn("/Game/Blueprints/DataTables/Table_Items_Recipes", packages)
        self.assertIn("/Game/Blueprints/DataTables/GlobalItemData", packages)
        self.assertFalse(any("Audio" in item or "OneShots" in item for item in packages))
        self.assertLessEqual(len(packages), localization_engine.MAX_PACKAGES)
        db.close()

    def test_persists_statuses_and_source_locale_per_identity(self):
        db = sqlite3.connect(":memory:")
        db.row_factory = sqlite3.Row
        localization_engine._create_tables(db)
        db.execute("CREATE TABLE snapshots(snapshot_id TEXT,game TEXT,branch TEXT,build_id TEXT)")
        db.execute("INSERT INTO snapshots VALUES('snap','grounded2','public_test_build','build-a')")
        snapshot = db.execute("SELECT * FROM snapshots").fetchone()
        refs = [{
            "entity_id": "Aphid", "entity_kind": "creature_or_variant", "source_package": "/Game/Table_CharacterData",
            "source_row": "Aphid", "field_path": "CharacterName", "identity_kind": "string_table_reference",
            "identity_sha256": "identity-hash", "namespace": "CreatureNames", "key": "Aphid",
            "table_id": "CreatureNames", "table_name": "CharacterName", "source_text": None,
        }]
        resolved = {
            ("identity-hash", "en"): {"status": "resolved", "resolvedCulture": "en", "value": "Aphid", "origin": "locres_namespace_key"},
            ("identity-hash", "pt-BR"): {"status": "culture_unavailable", "resolvedCulture": None, "value": None, "origin": None},
        }
        tally = localization_engine._persist_results(db, snapshot, refs, ["en", "pt-BR"], resolved, "signature")
        self.assertEqual(tally, {"resolved": 1, "culture_unavailable": 1})
        rows = db.execute("SELECT requested_culture,resolved_culture,resolution_status FROM localization_texts ORDER BY requested_culture").fetchall()
        self.assertEqual([tuple(row) for row in rows], [("en", "en", "resolved"), ("pt-BR", None, "culture_unavailable")])
        db.close()

    def test_unresolved_snapshot_diff_does_not_claim_deletions(self):
        db = sqlite3.connect(":memory:")
        db.row_factory = sqlite3.Row
        localization_engine._create_tables(db)
        db.execute("CREATE TABLE snapshots(snapshot_id TEXT,game TEXT,branch TEXT,build_id TEXT)")
        db.executemany("INSERT INTO snapshots VALUES(?,?,?,?)", [
            ("old", "grounded1", "local", "a"),
            ("new", "grounded1", "local", "b"),
        ])
        db.execute("INSERT INTO localization_texts(snapshot_id,game,branch,build_id,entity_id,entity_kind,source_package,source_row,field_path,identity_kind,identity_sha256,requested_culture,resolution_status,extraction_signature,created_at) VALUES('old','grounded1','local','a','Aphid','creature','/Game/T','Aphid','Name','ftext_namespace_key','id','en','resolved','sig','now')")
        snap = db.execute("SELECT * FROM snapshots WHERE snapshot_id='new'").fetchone()
        result = localization_engine._changes(db, snap, [], ["en"], {}, "sig", "old")
        self.assertEqual(result["candidate_removed"], 1)
        self.assertEqual(result["removed"], 0)
        self.assertFalse(result["removals_authoritative"])
        db.close()


if __name__ == "__main__":
    unittest.main()
