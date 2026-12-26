"""Verifica las modificaciones editoriales del catálogo canónico de 1.5."""
import hashlib
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOG = ROOT / "assets/data/creatures"


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def value_hash(value):
    encoded = json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode()
    return hashlib.sha256(encoded).hexdigest()


def field_value(detail, field):
    attack = re.fullmatch(r"attacks\[(\d+)\]\.(\w+)", field)
    if attack:
        return detail["attacks"][int(attack[1])].get(attack[2])
    phase = re.fullmatch(r"bossPhases\[(\w+)\]\.(\w+)", field)
    if phase:
        return next(p for p in detail["bossPhases"] if p["id"] == phase[1]).get(phase[2])
    return detail.get(field)


class CreatureEditorialTests(unittest.TestCase):
    def test_recorded_fields_match_runtime_snapshots(self):
        ledger = read_json(ROOT / "docs/creature_editorial_1_5_provenance.json")
        seen = set()
        for row in ledger["entries"]:
            identity = (row["id"], row["locale"], row["field"])
            with self.subTest(identity=identity):
                self.assertNotIn(identity, seen)
                seen.add(identity)
                detail = read_json(CATALOG / row["locale"] / "details" / (row["id"] + ".json"))
                self.assertEqual(value_hash(field_value(detail, row["field"])), row["afterSha256"])
                if row.get("indexAlso"):
                    index_path = CATALOG / row["locale"] / ("index_" + row["id"][:2] + ".json")
                    index_row = next(item for item in read_json(index_path) if item["id"] == row["id"])
                    self.assertEqual(value_hash(index_row[row["field"]]), row["afterSha256"])

    def test_restored_levels_match_indexes_and_keep_native_tiers(self):
        expected = {"g2_larva": 1, "g2_orb_weaver_jr": 1,
                    "g2_spiderling": 1, "g2_woolly_aphid": 3}
        for locale in ("es", "en", "ru"):
            index = {row["id"]: row for row in read_json(CATALOG / locale / "index_g2.json")}
            for identity, tier in expected.items():
                with self.subTest(locale=locale, identity=identity):
                    detail = read_json(CATALOG / locale / "details" / (identity + ".json"))
                    self.assertEqual(index[identity]["danger"], "media")
                    self.assertEqual(detail["danger"], "media")
                    self.assertEqual(index[identity]["tier"], tier)
                    self.assertEqual(detail["tier"], tier)
            for row in index.values():
                if row["id"].startswith("g2_buggy_"):
                    self.assertEqual(row["danger"], "unknown")


if __name__ == "__main__":
    unittest.main()
