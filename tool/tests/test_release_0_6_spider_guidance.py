import json
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tool"))
import import_release_0_6 as importer


class SpiderGuidanceTests(unittest.TestCase):
    def test_completion_import_preserves_mechanics_and_owner_guidance(self):
        source = {
            "tier": 2,
            "stats": {"health": 850, "stun": {"max": 90, "cooldown": 2.5}},
            "localization": {
                "displayName": {"en": "O.G.R.R. Diving Bell Spider", "es-MX": "Araña campana I.R.G.O."},
                "description": {"en": "English description", "es-MX": "Descripción"},
            },
            "attacks": [],
            "weaknesses": [],
            "resistances": [],
            "immunities": [],
            "weakpoints": [],
        }
        completed = {
            "SpiderDivingBellOGRE": {
                "fields": {
                    "hpStats": {"value": {"health": 850, "stun": {"max": 90, "cooldown": 2.5}}},
                    "attacks": {
                        "items": [{
                            "resolved": True,
                            "id": "SpiderDivingBellBite_Augusta",
                            "ability": "SpiderDivingBellBite_Augusta",
                            "damage": {"amount": 42, "types": ["piercing"], "statusEffects": [], "hitStun": 1},
                            "cooldown": 4.25,
                        }],
                    },
                    "weakpoints": {"value": []},
                    "loot": {"rolls": [{
                        "parseStatus": "resolved",
                        "rollKind": "item",
                        "itemRow": "SpiderWeb",
                        "baseDropChance": 0.25,
                        "count": 2,
                    }]},
                    "normalCard": {"value": {}},
                    "goldCard": {"value": {}},
                    "locationSpawn": {"status": "unresolved"},
                },
            },
        }

        for locale in ("en", "es", "ru"):
            with self.subTest(locale=locale):
                detail = importer.completion_detail(
                    "SpiderDivingBellOGRE", source, completed, locale, 10
                )
                catalog_path = ROOT / f"assets/data/creatures/{locale}/details/g2_ogre_diving_bell_spider.json"
                catalog = json.loads(catalog_path.read_text(encoding="utf-8"))

                self.assertEqual(detail["availabilityStatus"], "confirmed")
                self.assertFalse(detail["underConstruction"])
                self.assertEqual(detail["locations"], [])
                self.assertEqual(detail["sourceProvenance"]["spawn"], "user_confirmed_editorial_no_coordinates")
                self.assertEqual(detail["interactionWithCreatures"], catalog["interactionWithCreatures"])
                self.assertEqual(detail["strategy"], catalog["strategy"])
                self.assertEqual(detail["combatStats"], {
                    "health": 850,
                    "stunThreshold": 90,
                    "stunCooldownSeconds": 2,
                })
                self.assertEqual(detail["attacks"][0]["damage"], 42)
                self.assertEqual(detail["attacks"][0]["cooldownSeconds"], 4.25)
                self.assertEqual(detail["loot"][0]["maxCount"], 2)


if __name__ == "__main__":
    unittest.main()
