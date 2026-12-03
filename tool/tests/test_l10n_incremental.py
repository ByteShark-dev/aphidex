import copy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import l10n_incremental as l10n


def entry(s, ctx="profile"):
    return dict(source=s, source_sha256=l10n.sha(s), context=ctx, path="file")


class IncrementalTests(unittest.TestCase):
    def test_delta_classifies_add_edit_delete_and_context(self):
        a = {"entries": dict(a=entry("Old"), b=entry("Remove"), d=entry("Repeat"), e=entry("Prompt"))}
        b = {"entries": dict(a=entry("New"), c=entry("Add"), d=entry("Repeat"), e=entry("Prompt", "different"))}
        self.assertEqual(l10n.delta(a, b), dict(new=["c"], changed=["a", "e"], removed=["b"]))

    def test_current_catalog_coverage_includes_recent_entries(self):
        rows = l10n.source_manifest()["entries"]
        self.assertGreater(len(rows), 9000)
        self.assertEqual(rows["creature:g2_centipede/name"]["source"], "Skritch Centipede")
        self.assertIn("ui:settingsTitle", rows)

    def test_actual_dynamic_map_and_native_strings_are_inventoried(self):
        rows = l10n.source_manifest()["entries"]
        self.assertIn("{displayName}", rows["dynamic:playerProfileShareMessage/withName"]["source"])
        self.assertIn("{dailyLimit}", rows["dynamic:scannerTokensRemaining"]["source"])
        self.assertEqual(rows["map:surface"]["source"], "Surface")
        self.assertEqual(rows["map:abyss"]["source"], "Abyss")
        self.assertEqual(rows["map:markerA11y"]["source"], "Map marker")
        self.assertEqual(rows["map:clusterA11y"]["source"], "$count markers")
        self.assertEqual(rows["native:android/appLabel"]["source"], "Aphidex")
        self.assertIn("camera", rows["native:ios/NSCameraUsageDescription"]["source"])
        self.assertFalse(any("/world/" in key for key in rows))

    def test_native_placeholders_preserve_format_and_index(self):
        signature = l10n.message_signature
        self.assertEqual(signature("Olá %1$s, %2$d"), signature("%2$d para %1$s"))
        self.assertNotEqual(signature("Olá %1$s"), signature("Olá %1$d"))
        self.assertNotEqual(signature("Olá %@"), signature("Olá"))
        self.assertFalse(signature("100%%"))

    def test_glossary_seed_uses_actual_catalog_identifiers(self):
        seed = l10n.read(l10n.ROOT / "tool/l10n/glossary_seed.json")
        for public_id, row in seed["entries"].items():
            data = l10n.read(l10n.ROOT / f"assets/data/creatures/en/details/{public_id}.json")
            self.assertEqual(data["id"], public_id)
            for key in ("speciesKey", "technicalId", "bestiaryId"):
                self.assertEqual(row[key], data.get(key))
        self.assertEqual(seed["entries"]["g2_orc_toe_biter"]["technicalId"], "ToeBiterAdultORC")

    def test_unicode_sha_nfc(self):
        self.assertEqual(l10n.sha("opção"), l10n.sha("opc\u0327a\u0303o"))
        self.assertNotEqual(l10n.sha("opção"), l10n.sha("opcao"))

    def test_plural_selectors_and_placeholders_in_each_branch(self):
        first = "$game: {n, plural, one {{item} card} other {# cards}}"
        translated = "$game: {n, plural, other {# cartas} one {carta de {item}}}"
        misplaced = "$game: {n, plural, other {{item} cartas} one {uma carta}}"
        self.assertEqual(l10n.message_signature(first), l10n.message_signature(translated))
        self.assertNotEqual(l10n.message_signature(first), l10n.message_signature(misplaced))
        self.assertNotEqual(l10n.message_signature("{x} {x}"), l10n.message_signature("{x}"))
        with self.assertRaises(ValueError):
            l10n.message_signature("{n, plural, one {x}}")

    def test_memory_status_requires_current_fingerprint_and_reviewer(self):
        manifest = {"entries": {"g": entry("Hello {name}")}}
        row = dict(source_sha256=manifest["entries"]["g"]["source_sha256"], context="profile",
                   status="approved", translation="Olá, {name}", reviewed_by="native reviewer")
        memory = dict(schema=1, locale="pt-BR", entries={"g": row})
        self.assertEqual(l10n.validate_memory(manifest, memory, strict=True)["errors"], [])
        row["context"] = "ambiguous"
        self.assertEqual(l10n.validate_memory(manifest, memory)["states"], {"stale": 1})
        row.update(context="profile", reviewed_by=None, translation="Olá")
        self.assertEqual(len(l10n.validate_memory(manifest, memory)["errors"]), 2)

    def test_structure_protects_ids_resources_numbers_and_arrays(self):
        source = {"id": "g2_foo", "image": "assets/foo.webp", "name": "Ant {level}", "damage": [10]}
        good = dict(source, name="Formiga {level}")
        editable = {("name",), ("id",), ("image",)}
        l10n.protect_structure(source, good, editable)
        for field, value in [("name", "Formiga"), ("id", "g2_bar"), ("image", "assets/bar.webp"),
                             ("damage", {"id": 10}), ("damage", [11]), ("damage", [10, 11])]:
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                l10n.protect_structure(source, dict(good, **{field: value}), editable)
        extra = copy.deepcopy(source)
        extra["new"] = True
        with self.assertRaises(ValueError):
            l10n.protect_structure(source, extra, editable)


if __name__ == "__main__":
    unittest.main()
