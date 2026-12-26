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
        self.assertEqual(result["states"].get("missing", 0), 0)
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

    def test_item_evidence_uses_ids_and_keeps_editorial_names_separate(self):
        evidence = pt.read_item_evidence()
        self.assertEqual(len(evidence["ingredients"]), 185)
        self.assertEqual(sum(len(r["references"]) for r in evidence["ingredients"].values()), 645)
        self.assertEqual(len(evidence["legacy"]), 214)
        self.assertEqual(len(evidence["unresolved"]), 37)
        entries = self.memory["entries"]
        for identity, term in evidence["ingredients"].items():
            row = entries[f"recipe_item:g2/{identity}/name"]
            self.assertEqual(row["translation"], term["label"])
            self.assertEqual(row["native_ref"]["nativeId"], f"grounded2:item:{identity}")
        for key, term in evidence["legacy"].items():
            if term["status"] == "exact_native_id_and_en":
                self.assertEqual(entries[key]["origin"], "native_label")
            else:
                self.assertEqual(entries[key]["origin"], "editorial_draft")
        for key in evidence["unresolved"]:
            self.assertNotEqual(entries[key]["origin"], "native_label")
        buggy = entries["creature:g2_buggy_toe_biter/name"]
        self.assertEqual(buggy["native_ref"]["nativeId"], "ToeBiter_Nymph_Buggy")
        self.assertEqual(buggy["suffixOrigin"], "editorial")

    def test_reuse_requires_matching_text_and_context_family(self):
        keys = ["creature:g1_a/loot/@item=One#1/item",
                "creature:g1_b/loot/@item=One#1/item",
                "creature:g2_c/loot/@item=One#1/item",
                "creature:g1_d/attacks/@name=One/name",
                "creature:g1_e/loot/@item=Two#1/item"]
        sources = {key: {"source": "One" if i != 4 else "Two",
                         "source_sha256": pt.l10n.sha("One" if i != 4 else "Two"),
                         "context": key} for i, key in enumerate(keys)}
        donor = {"source_sha256": sources[keys[0]]["source_sha256"], "context": keys[0],
                 "translation": "Um", "origin": "editorial_draft", "status": "approved"}
        reused = pt.editorial_reuse({"entries": sources}, {keys[0]: donor})
        self.assertEqual(set(reused), {keys[1]})
        self.assertEqual(reused[keys[1]]["status"], "draft")
        self.assertEqual(reused[keys[1]]["reuseFrom"], keys[0])
        conflict = {**donor, "context": keys[1], "translation": "Outro"}
        third = "creature:g1_f/loot/@item=One#1/item"
        sources[third] = {**sources[keys[0]], "context": third}
        self.assertNotIn(third, pt.editorial_reuse(
            {"entries": sources}, {keys[0]: donor, keys[1]: conflict}))

    def test_incomplete_source_requires_explicit_review(self):
        entries = self.memory["entries"]
        flagged = {k: r for k, r in entries.items() if r.get("reviewNote") == "source_incomplete"}
        self.assertEqual(len(flagged), 0)
        corrected = {k: r for k, r in entries.items()
                     if r.get("reviewBasis") == "canonical_es_complete_tail_en_ru"}
        self.assertEqual(len(corrected), 2)
        for key, row in corrected.items():
            self.assertTrue(self.manifest["entries"][key]["source"].endswith(" in the shape of an X"))
            self.assertTrue(row["translation"].endswith("de X."))
        key, row = next(iter(corrected.items()))
        with self.assertRaises(ValueError):
            pt.validate_texts(self.manifest, {"entries": {key: {**row, "reviewNote": "source_incomplete"}}})

    def test_reviewed_reuse_requires_explicit_editorial_basis(self):
        first = "creature:g1_a/loot/@item=One#1/item"
        second = "creature:g1_b/loot/@item=One#1/item"
        sources = {k: {"source": "One", "source_sha256": pt.l10n.sha("One"),
                       "context": k} for k in (first, second)}
        donor = {"source_sha256": pt.l10n.sha("One"), "context": first,
                 "translation": "Um", "origin": "editorial_draft", "status": "approved",
                 "reviewBasis": "source_context_editorial_ptbr", "reviewed_by": "editor"}
        reused = pt.editorial_reuse({"entries": sources}, {first: donor})[second]
        self.assertEqual(reused["status"], "approved")
        self.assertEqual(reused["reviewedFrom"], first)
        donor.pop("reviewBasis")
        self.assertEqual(pt.editorial_reuse({"entries": sources}, {first: donor})[second]["status"], "draft")

    def test_editorial_identity_cannot_be_promoted_to_native(self):
        entries = self.memory["entries"]
        resolved = {k: r for k, r in entries.items() if "identityResolution" in r}
        self.assertEqual(sum(r["identityResolution"]["status"] == "exact_native_id_editorial_display"
                             for r in resolved.values()), 211)
        self.assertEqual(sum(r["identityResolution"]["status"] == "editorial_no_exact_native_id"
                             for r in resolved.values()), 37)
        key, row = next(iter(resolved.items()))
        with self.assertRaises(ValueError):
            pt.validate_editorial_identities({"entries": {key: {**row, "origin": "native_label"}}})

    def test_runtime_overlay_is_reproducible(self):
        import pt_br_runtime_overlay as overlay
        generated = overlay.build()
        saved = pt.read(pt.ROOT / "assets/data/pt_br_preview.json")
        self.assertEqual(generated, saved)
        self.assertEqual(overlay.dart_values(), (pt.ROOT / "lib/i18n/pt_br_preview_values.dart").read_text())
        android, ios = overlay.native_preview()
        self.assertIn('name="app_name"', android)
        self.assertIn('"NSCameraUsageDescription"', ios)

    def test_inline_review_is_scoped_to_its_source_file(self):
        import pt_br_runtime_overlay as overlay
        generated = overlay.dart_values()
        for path, source, translation in [
            ("lib/screens/settings_screen.dart", "Weapons shown", "Armas exibidas"),
            ("lib/screens/enemy_detail_screen.dart", "Immunities", "Imunidades"),
            ("lib/widgets/combat_information.dart", "Stun threshold", "Limiar de atordoamento"),
        ]:
            self.assertIn(json.dumps(path + "|" + source, ensure_ascii=False), generated)
            self.assertIn(json.dumps(translation, ensure_ascii=False), generated)

    def test_controlled_batches_preserve_numbers_and_unknowns(self):
        import pt_br_editorial_batches as batches
        self.assertEqual(batches.metrics_translation("Bite: 50\nGas Leap: 65"),
                         "Mordida: 50\nSalto de gás: 65")
        self.assertIsNone(batches.metrics_translation("Unknown: 50"))
        self.assertIsNone(batches.loot_translation("Unknown Part"))
        self.assertEqual(batches.action_translation("3-Poke Combo"), "Combo de 3 estocadas")
        self.assertIsNone(batches.action_translation("Unknown action"))

    def test_pending_inventory_covers_fields_and_recipe_references(self):
        rows = list(pt.pending(self.manifest, self.memory))
        self.assertEqual(len(rows), len({r["key"] for r in rows}))
        self.assertFalse(any(r["state"] == "missing_item_label" for r in rows))
        self.assertTrue(any(r["key"].startswith("inline:recommendation/") for r in rows))
        self.assertTrue(any(r["key"].startswith("effect:") for r in rows))
        maps = [r for r in rows if r["key"].startswith("map:")]
        self.assertTrue(maps)
        self.assertTrue(all(r["state"] == "draft" for r in maps))
        self.assertTrue(any(r.get("native_review") == "native_base_label_editorial_suffix" for r in rows))
        self.assertEqual(sum(r.get("identity_resolution") == "exact_native_id_editorial_display"
                             for r in rows), 211)
        self.assertEqual(sum(r.get("identity_resolution") == "editorial_no_exact_native_id"
                             for r in rows), 37)
        summary = pt.inventory_summary(rows)
        self.assertEqual(summary["missingFields"], sum(r["state"] == "missing" for r in rows))
        self.assertEqual(summary["missingFields"], 0)
        self.assertEqual(summary["missingUniqueHashes"], 0)
        self.assertTrue(all(r["state"] == "draft" for r in rows))
        with (pt.ROOT / "tool/l10n/pt_br_pending.jsonl").open(encoding="utf-8") as stream:
            saved = [json.loads(line) for line in stream]
        self.assertEqual(rows, saved)


if __name__ == "__main__":
    unittest.main()
