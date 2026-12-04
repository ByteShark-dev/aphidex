import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from shared_extraction_core import compare_exports, compare_name_sets, reference_packages, row_shapes, staging_envelope


class SharedExtractionCoreTests(unittest.TestCase):
    def test_classifies_identical_renamed_and_exclusive_fields_without_values(self):
        fields = compare_name_sets({"Health", "Max_Health", "MaineOnly"}, {"Health", "MaxHealth", "AugustaOnly"})
        self.assertEqual(fields["identical"], ["Health"])
        self.assertEqual(fields["renamed_candidates"], [{"maine": "Max_Health", "augusta": "MaxHealth", "match": "normalized_name_candidate"}])
        self.assertEqual(fields["maine_exclusive"], ["MaineOnly"])
        self.assertEqual(fields["augusta_exclusive"], ["AugustaOnly"])

    def test_blueprint_relation_includes_parent_property_shape_and_reference_differences(self):
        parent = {"ObjectName": "Class'SurvivalCreature'", "ObjectPath": "/Script/Maine"}
        left = {"Name": "BP_C", "Class": "BlueprintGeneratedClass", "Super": parent, "Properties": {"Health": 12, "Mesh": {"ObjectPath": "/Game/Art/Mesh_A.Mesh_A"}}}
        right = {"Name": "BP_C", "Class": "BlueprintGeneratedClass", "Super": parent, "Properties": {"Health": 15, "Mesh": {"ObjectPath": "/Game/Art/Mesh_A.Mesh_A"}, "NewBehavior": True}}
        result = compare_exports(left, right)
        self.assertEqual(result["relation"], "equivalent_with_differences")
        self.assertTrue(result["inheritance"]["identical_parent"])
        self.assertEqual(result["properties"]["augusta_exclusive"], ["NewBehavior"])
        self.assertNotIn("12", str(result))
        self.assertIn("/Game/Art/Mesh_A", result["references"]["shared"])

    def test_row_shape_has_keys_and_types_only(self):
        shapes = row_shapes({"Rows": {"BlackOxBeetle": {"Stats": {"Health": 99}, "Creature": {"ObjectPath": "/Game/BP"}}}})
        self.assertEqual(shapes["BlackOxBeetle"]["type"], "object")
        self.assertEqual(set(shapes["BlackOxBeetle"]["fields"]), {"Creature", "Stats"})
        self.assertNotIn("99", str(shapes))

    def test_reference_scanner_collapses_export_object_suffix(self):
        refs = reference_packages({"A": "/Game/Foo/BP_Foo.BP_Foo_C", "B": ["/Game/Bar/DT_Bar.12"]})
        self.assertEqual(refs, {"/Game/Foo/BP_Foo", "/Game/Bar/DT_Bar"})

    def test_staging_contract_keeps_editorial_separate_and_unchanged(self):
        editorial = {"confirmedDescription": "owner-approved", "strategy": "keep", "image": "confirmed-card.webp"}
        original = dict(editorial)
        envelope = staging_envelope("SpiderDivingBellOGRE", {"stats": {"health": 10}}, {"stats": {"status": "present"}}, editorial)
        self.assertEqual(envelope["editorial"], original)
        self.assertEqual(editorial, original)
        self.assertEqual(envelope["catalogWrite"], "disabled")
        self.assertNotIn("confirmedDescription", envelope["data"])


if __name__ == "__main__":
    unittest.main()
