import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import storage_budget


class StorageBudgetTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / "extractor"
        (self.root / "data").mkdir(parents=True)
        (self.root / "scratch" / "data-engine").mkdir(parents=True)
        (self.root / "config").mkdir()
        (self.root / "data" / "index.sqlite").write_bytes(b"d" * 3000)
        (self.root / "scratch" / "data-engine" / "cache.json").write_bytes(b"c" * 2000)
        (self.root / "config" / "local.json").write_text("{}", encoding="utf-8")
        self.config = Path(self.temp.name) / "device.local.json"
        self._write_config(8 * 1024**3)

    def _write_config(self, maximum: int):
        self.config.write_text(json.dumps({
            "storageBudget": {
                "rootPath": str(self.root), "initialBudgetBytes": 5_000_000_000,
                "warningAtBytes": 4_000_000_000, "maximumAuthorizedBytes": maximum,
                "operationReserveBytes": 1024,
            },
            "readerProfiles": {"g2": {"scratchRoot": str(self.root / "scratch")}},
        }), encoding="utf-8")

    def test_report_accounts_for_database_scratch_and_private_config(self):
        report = storage_budget.build_report(self.config)
        self.assertEqual(set(report["components"]), {"data", "scratch", "config"})
        self.assertEqual(report["used_bytes"]["allocated"], sum(
            component["allocated_bytes"] for component in report["components"].values()))
        self.assertEqual(report["scratch_top_level_components"]["data-engine"]["files"], 1)
        self.assertFalse(report["automatic_deletion"])
        self.assertTrue(report["baselines_are_never_pruned"])

    def test_report_warns_at_approach_threshold(self):
        self._write_config(16_000_000_000)
        allocated = sum(storage_budget._measure(self.root / child)[1] for child in ("data", "scratch", "config"))
        cfg = json.loads(self.config.read_text(encoding="utf-8"))
        cfg["storageBudget"].update({"warningAtBytes": allocated, "initialBudgetBytes": allocated, "maximumAuthorizedBytes": allocated * 2})
        self.config.write_text(json.dumps(cfg), encoding="utf-8")
        self.assertEqual(storage_budget.build_report(self.config)["status"], "approaching_initial_budget")

    def test_report_blocks_at_hard_limit_without_deleting_anything(self):
        allocated = sum(storage_budget._measure(self.root / child)[1] for child in ("data", "scratch", "config"))
        cfg = json.loads(self.config.read_text(encoding="utf-8"))
        cfg["storageBudget"].update({"warningAtBytes": allocated, "initialBudgetBytes": allocated, "maximumAuthorizedBytes": allocated})
        self.config.write_text(json.dumps(cfg), encoding="utf-8")
        before = (self.root / "data" / "index.sqlite").read_bytes()
        report = storage_budget.build_report(self.config)
        self.assertEqual(report["status"], "hard_limit_reached")
        self.assertEqual((self.root / "data" / "index.sqlite").read_bytes(), before)

    def test_write_guard_preserves_reserved_headroom(self):
        allocated = sum(storage_budget._measure(self.root / child)[1] for child in ("data", "scratch", "config"))
        cfg = json.loads(self.config.read_text(encoding="utf-8"))
        cfg["storageBudget"].update({"warningAtBytes": allocated, "initialBudgetBytes": allocated, "maximumAuthorizedBytes": allocated + 512})
        cfg["storageBudget"]["operationReserveBytes"] = 1024
        self.config.write_text(json.dumps(cfg), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "operation reserve"):
            storage_budget.enforce_write_budget(self.config)


if __name__ == "__main__":
    unittest.main()
