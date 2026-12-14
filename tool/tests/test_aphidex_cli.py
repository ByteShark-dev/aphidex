import importlib.util
import contextlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest


CLI_PATH = Path(__file__).resolve().parents[1] / "aphidex_cli.py"
SPEC = importlib.util.spec_from_file_location("aphidex_cli", CLI_PATH)
cli = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(cli)


class CliSummaryTests(unittest.TestCase):
    def test_status_summary_omits_entity_lists_and_paths(self):
        value = {
            "game": "grounded2",
            "active": {"branch": "public_test_build", "build_id": "317", "engine": "UE5.7", "snapshot_id": "abc",
                       "mapping": {"engine": "UE5.7", "game_release": "0.6", "unreal_changelist": "317", "path": "/private/map"}},
            "last_update": {"status": "no_change", "archive_path": "/private/archive"},
            "latest_changes": {"containers": {"added": [], "changed": ["large.bin"]}, "semantic": {"creature": {"new": ["one"], "modified": []}}},
            "coverage": {"data": [{"coverage_status": "partial", "count": 7}]},
        }
        result = cli._status_summary(value)
        self.assertEqual(result["changes"]["containers"], 1)
        self.assertEqual(result["coverage"]["data"]["partial"], 7)
        self.assertNotIn("large.bin", str(result))
        self.assertNotIn("/private", str(result))

    def test_update_summary_preserves_candidate_identity_and_metrics(self):
        result = cli._update_summary({
            "status": "no_change", "game": "grounded2", "branch": "public_test_build",
            "build_id": "26399478", "snapshot": "snapshot-id",
            "plan": {"no_op": True, "invalidation": "none"},
            "changes": {"containers": {"changed": []}, "packages": {"added": [], "removed": []}},
            "pending_dependencies": {"unresolved_graph_references": 5, "localization_unresolved": 12},
            "metrics": {"container_hashes_reused": 5, "container_bytes_read": 0},
            "domains": {"data": {"status": "reused"}}, "archive": {"status": "verified"},
        })
        self.assertEqual(result["build"]["branch"], "public_test_build")
        self.assertEqual(result["build"]["build_id"], "26399478")
        self.assertEqual(result["metrics"]["container_hashes_reused"], 5)
        self.assertEqual(result["dependencies"]["unresolved_graph_references"], 5)

    def test_all_update_routes_to_both_games_sequentially(self):
        calls = []

        def runner(argv, **kwargs):
            calls.append(argv)
            return subprocess.CompletedProcess(argv, 0, '{"game":"ok","status":"no_change"}', "")

        with contextlib.redirect_stdout(io.StringIO()):
            code = cli.dispatch(["update", "all", "--dry-run"], runner)
        self.assertEqual(code, 0)
        self.assertEqual([c[c.index("update") + 1] for c in calls], ["grounded1", "grounded2"])
        self.assertTrue(all("--dry-run" in c for c in calls))

    def test_resume_uses_existing_update_engine_flag(self):
        calls = []

        def runner(argv, **kwargs):
            calls.append(argv)
            return subprocess.CompletedProcess(argv, 0, '{"status":"resumed"}', "")

        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(cli.dispatch(["resume", "g2"], runner), 0)
        self.assertIn("--resume", calls[0])

    def test_doctor_checks_both_reader_snapshots_and_mapping(self):
        with tempfile.TemporaryDirectory() as tmp:
            config = Path(tmp) / "device.local.json"
            config.write_text(json.dumps({"hostProfile": "linux", "paths": {}, "readerProfiles": {}}), encoding="utf-8")
            calls = []

            def runner(argv, **kwargs):
                calls.append(argv)
                if "preflight" in argv:
                    payload = {"blockers": [], "linux_toolchain": {"warnings": []}}
                else:
                    game = argv[-1]
                    payload = {"game": game, "active": {"branch": "sample", "build_id": "1", "engine": "UE", "mapping": {"engine": "UE"}},
                               "snapshot_matches_existing": True}
                return subprocess.CompletedProcess(argv, 0, json.dumps(payload), "")

            report, code = cli._doctor(config, runner)
            self.assertEqual(code, 0)
            self.assertEqual(report["status"], "ready")
            self.assertEqual([reader["game"] for reader in report["readers"]], ["grounded1", "grounded2"])
            self.assertTrue(all(reader["mapping_engine"] == "UE" for reader in report["readers"]))
            self.assertEqual(len(calls), 3)


if __name__ == "__main__":
    unittest.main()
