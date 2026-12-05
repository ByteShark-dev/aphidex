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

    def test_string_table_bundle_indexes_one_based_table_and_entry_ids(self):
        exports = [{
            "Type": "StringTableBundleSet",
            "Properties": {"StringTables": [
                {"Key": "game/gui", "Value": {"Entries": [{"Key": "8", "Value": {"ID": 8, "DefaultText": "Settings"}}]}},
                {"Key": "game/items", "Value": {"Entries": [{"Key": "1065", "Value": {"ID": 1065, "DefaultText": "Black Ox Beetle"}}]}},
            ]},
        }]
        lookup = localization_engine._index_string_bundle(exports)
        self.assertEqual(lookup[("2", "1065")], "Black Ox Beetle")
        self.assertNotIn(("1", "1065"), lookup)

    def test_string_bundle_assets_keep_spanish_cultures_separate_and_choose_latest_release(self):
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        db.row_factory = sqlite3.Row
        db.execute("CREATE TABLE snapshot_assets(snapshot_id TEXT,asset_path TEXT)")
        db.executemany("INSERT INTO snapshot_assets VALUES('snap',?)", [
            ("Augusta/Content/Exported/Release_0_5/Localized/enus/Text/Text_enus.uasset",),
            ("Augusta/Content/Exported/Release_0_6/Localized/enus/Text/Text_enus.uasset",),
            ("Augusta/Content/Exported/Release_0_6/Localized/esmx/Text/Text_esmx.uasset",),
            ("Augusta/Content/Exported/Release_0_6/Localized/eses/Text/Text_eses.uasset",),
            ("Augusta/Content/Exported/Release_0_6/Localized/ptbr/Text/Text_ptbr.uasset",),
        ])
        snapshot = {"snapshot_id": "snap", "game": "grounded2"}
        assets = localization_engine._string_bundle_assets(db, snapshot)
        self.assertEqual(assets["en"], "/Game/Exported/Release_0_6/Localized/enus/Text/Text_enus")
        self.assertIn("es-MX", assets)
        self.assertIn("es-ES", assets)
        self.assertIn("pt-BR", assets)
        self.assertNotIn("es", assets)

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
