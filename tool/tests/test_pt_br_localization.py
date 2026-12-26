"""Controles de la preparación pt-BR; no requieren el handoff privado."""
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import pt_br_localization as pt


class PtBrLocalizationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.manifest = pt.manifest()
        cls.memory = pt.combined(cls.manifest)

    def test_memory_has_valid_unicode_placeholders_and_context(self):
        pt.validate_texts(self.manifest, self.memory)
        result = pt.l10n.validate_memory(self.manifest, self.memory)
        self.assertEqual(result["errors"], [])
        self.assertTrue(result["states"]["missing"])
        self.assertTrue(result["states"]["draft"])
        self.assertTrue(pt.l10n.validate_memory(self.manifest, self.memory, strict=True)["errors"])

    def test_native_creatures_use_current_ids(self):
        native = pt.read(pt.NATIVE)["entries"]
        g1 = {r["appId"]: r for r in pt.read(pt.ROOT / "assets/data/g1_v2_identity_links.json")["links"]}
        g2 = {r["publicId"]: r["technicalId"] for r in
              pt.read(pt.ROOT / "assets/data/g2/creatures.json")["creatures"]}
        for key, row in native.items():
            if not key.startswith("creature:"):
                continue
            identity = key.split(":", 1)[1].split("/", 1)[0]
            ref = row["native_ref"]
            if ref["game"] == "g1":
                self.assertEqual(g1[identity]["nativeId"], ref["nativeId"])
            else:
                self.assertEqual(g2[identity], ref["nativeId"])
        self.assertNotIn("creature:g2_buggy_toe_biter/name", native)
        self.assertNotIn("creature:g1_hedge_broodmother/name", native)

    def test_plural_and_unicode_controls(self):
        self.assertEqual([pt.pt_br_integer_plural(n) for n in (0, 1, 2, -2, 1000000)],
                         ["one", "one", "other", "other", "many"])
        source = {"entries": {"ui:test": {"source": "{count} items"}}}
        row = {"status": "draft", "translation": "{count} itens",
               "pluralForms": {"one": "{count} item", "other": "{count} itens"}}
        memory = {"entries": {"ui:test": row}}
        pt.validate_texts(source, memory)
        for invalid in ("itens", "{count} " + chr(0xfffd), "{count} cafe" + chr(0x301)):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                pt.validate_texts(source, {"entries": {"ui:test": {**row, "translation": invalid}}})
        with self.assertRaises(ValueError):
            pt.validate_texts(source, {"entries": {"ui:test": {
                **row, "pluralForms": {"other": "{count} itens"}}}})

    def test_changed_native_label_is_rejected(self):
        native = pt.read(pt.NATIVE)["entries"]
        key = next(k for k in native if k.startswith("item:"))
        changed = {"entries": {key: {**native[key], "translation": "Etiqueta alterada"}}}
        with self.assertRaises(ValueError):
            pt.validate_native_sources(changed)

    def test_pending_inventory_covers_fields_and_recipe_references(self):
        rows = list(pt.pending(self.manifest, self.memory))
        self.assertEqual(len(rows), len({r["key"] for r in rows}))
        self.assertTrue(any(r["state"] == "missing_item_label" for r in rows))
        self.assertTrue(any(r["key"].startswith("inline:recommendation/") for r in rows))
        self.assertTrue(any(r["key"].startswith("effect:") for r in rows))
        maps = [r for r in rows if r["key"].startswith("map:")]
        self.assertTrue(maps)
        self.assertTrue(all(r["state"] == "draft" for r in maps))
        self.assertTrue(any(r.get("native_review") == "identity_not_corroborated" for r in rows))
        with (pt.ROOT / "tool/l10n/pt_br_pending.jsonl").open(encoding="utf-8") as stream:
            saved = [json.loads(line) for line in stream]
        self.assertEqual(rows, saved)


if __name__ == "__main__":
    unittest.main()
