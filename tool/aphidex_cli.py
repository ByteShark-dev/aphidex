#!/usr/bin/env python3
"""Small, project-local command wrapper for Aphidex Extractor v2."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
from typing import Any, Callable

ROOT = Path(__file__).resolve().parents[1]
POC = ROOT / "tool" / "game-reader-poc"
DEFAULT_CONFIG = ROOT / "docs" / "extractor-v2" / "device.local.json"
DEVKIT = Path.home() / ".codex" / "byteshark-devkit" / "scripts" / "devkit.py"
GAMES = {"g1": "grounded1", "g2": "grounded2", "grounded1": "grounded1", "grounded2": "grounded2"}


def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="aphidex", description="Compact CLI for Aphidex Extractor v2")
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG, help=argparse.SUPPRESS)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("doctor")
    status = commands.add_parser("status")
    status.add_argument("game", nargs="?", choices=("g1", "g2", "all"), default="all")
    update = commands.add_parser("update")
    update.add_argument("game", choices=("g1", "g2", "all"))
    update.add_argument("--dry-run", action="store_true")
    update.add_argument("--force", action="store_true")
    changes = commands.add_parser("changes")
    changes.add_argument("game", nargs="?", choices=("g1", "g2", "all"), default="all")
    changes.add_argument("--limit", type=int, default=20)
    unresolved = commands.add_parser("unresolved")
    unresolved.add_argument("game", nargs="?", choices=("g1", "g2", "all"), default="all")
    unresolved.add_argument("--limit", type=int, default=20)
    inspect = commands.add_parser("inspect")
    inspect.add_argument("object")
    inspect.add_argument("--game", choices=("g1", "g2"), default="g2")
    inspect.add_argument("--fields")
    inspect.add_argument("--live", action="store_true", help="Read source packages instead of the cached graph")
    resume = commands.add_parser("resume")
    resume.add_argument("game", nargs="?", choices=("g1", "g2", "all"), default="all")
    commands.add_parser("storage")
    archive = commands.add_parser("archive")
    archive.add_argument("action", choices=("status", "create", "restore"), default="status", nargs="?")
    archive.add_argument("game", nargs="?", choices=("g1", "g2"))
    archive.add_argument("--file", type=Path)
    commands.add_parser("validate", help="Run the complete Python regression suite")
    return parser


def _run(argv: list[str], runner: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run) -> subprocess.CompletedProcess[str]:
    env = os.environ.copy()
    prior = env.get("PYTHONPATH", "")
    env["PYTHONPATH"] = str(POC) + (os.pathsep + prior if prior else "")
    return runner(argv, cwd=ROOT, env=env, text=True, capture_output=True)


def _engine(script: str, args: list[str], config: Path, runner: Callable[..., subprocess.CompletedProcess[str]]) -> subprocess.CompletedProcess[str]:
    return _run([sys.executable, str(POC / script), "--config", str(config), *args], runner)


def _load_json(result: subprocess.CompletedProcess[str]) -> Any:
    if result.returncode:
        return None
    try:
        return json.loads(result.stdout)
    except (TypeError, json.JSONDecodeError):
        return None


def _emit(value: Any) -> None:
    print(json.dumps(value, ensure_ascii=False, separators=(",", ":")))


def _game_ids(selector: str) -> list[str]:
    return ["grounded1", "grounded2"] if selector == "all" else [GAMES[selector]]


def _status_summary(payload: dict[str, Any]) -> dict[str, Any]:
    active = payload.get("active") or {}
    mapping = active.get("mapping") or {}
    changes = payload.get("latest_changes") or {}
    coverage = payload.get("coverage") or {}
    return {
        "game": payload.get("game"),
        "active": {k: active.get(k) for k in ("branch", "build_id", "engine", "snapshot_id") if active.get(k) is not None}
        | ({"mapping_engine": mapping.get("engine") or active.get("engine"), "mapping_release": mapping.get("game_release"), "mapping_changelist": mapping.get("unreal_changelist")} if mapping else {}),
        "last_update": {k: (payload.get("last_update") or {}).get(k) for k in ("status", "started_at", "snapshot_id") if (payload.get("last_update") or {}).get(k) is not None},
        "snapshot_matches_existing": payload.get("snapshot_matches_existing"),
        "changes": _change_counts(changes),
        "coverage": {key: _coverage_counts(value) for key, value in coverage.items() if isinstance(value, list)},
    }


def _coverage_counts(rows: list[dict[str, Any]]) -> dict[str, int]:
    counts: dict[str, int] = {}
    for row in rows:
        key = str(row.get("coverage_status", row.get("validation_status", row.get("resolution_status", "other"))))
        counts[key] = counts.get(key, 0) + int(row.get("count", 0))
    return counts


def _change_counts(changes: dict[str, Any]) -> dict[str, int]:
    result: dict[str, int] = {}
    for group in ("containers", "packages", "semantic", "localization", "graphics"):
        value = changes.get(group)
        if isinstance(value, dict):
            if group == "semantic":
                result[group] = sum(len(v.get(k, [])) for v in value.values() if isinstance(v, dict) for k in ("new", "modified", "removed_confirmed"))
            elif group == "localization":
                result[group] = len(value.get("new", [])) + len(value.get("changed", []))
            else:
                result[group] = sum(len(value.get(k, [])) for k in ("added", "removed", "changed", "new", "modified"))
    return result


def _update_summary(data: dict[str, Any]) -> dict[str, Any]:
    build = data.get("build") or {}
    current = build.get("current") or {}
    mapping = current.get("mapping") or {}
    plan = data.get("plan") or {}
    metrics = data.get("metrics") or {}
    deps = data.get("dependencies") or {}
    pending = data.get("pending_dependencies") or {}
    archive = data.get("archive_reconciliation") or {}
    current_game = current.get("game") or data.get("game")
    current_branch = current.get("branch") or data.get("branch")
    current_build = current.get("build_id") or data.get("build_id")
    current_snapshot = current.get("snapshot_id") or data.get("snapshot")
    if not archive:
        archive = data.get("archive") or {}
    if not deps:
        deps = pending
    if not mapping:
        mapping = {"engine": current.get("engine"), "game_release": None, "unreal_changelist": None}
    changes = data.get("changes") or {}
    return {"game": current_game,
            "status": data.get("status"), "dry_run": data.get("dry_run", False),
            "build": {"branch": current_branch, "build_id": current_build, "engine": current.get("engine"), "snapshot_id": current_snapshot}
                     | {k: v for k, v in (("branch", current_branch), ("build_id", current_build), ("snapshot_id", current_snapshot)) if v is not None}
                     | ({"mapping_engine": mapping.get("engine"), "mapping_release": mapping.get("game_release"),
                         "mapping_changelist": mapping.get("unreal_changelist")} if mapping else {}),
            "plan": {k: plan.get(k) for k in ("invalidation", "no_op", "blocked", "block_reason", "graph_coverage") if k in plan},
            "domains": data.get("domains"),
            "changes": {"containers": plan.get("changed_container_count", len(changes.get("containers", {}).get("changed", []))),
                        "packages_added": plan.get("added_package_count", len(changes.get("packages", {}).get("added", []))),
                        "packages_removed": plan.get("removed_package_count", len(changes.get("packages", {}).get("removed", []))),
                        "semantic": _change_counts(changes).get("semantic", 0)},
            "dependencies": {k: deps.get(k) for k in ("coverage", "graph_scanned_packages") if k in deps}
                            | {"known_dependents": len(deps.get("known_dependents", [])),
                               "unresolved_graph_references": deps.get("unresolved_graph_references", 0),
                               "localization_unresolved": deps.get("localization_unresolved", 0)},
            "archive": {k: archive.get(k) for k in ("status", "archive_runs", "verified_archives", "difference", "failures") if k in archive},
            "metrics": {k: metrics.get(k) for k in ("elapsed_ms", "container_count", "container_hashes_reused", "container_bytes_read", "files_written", "exports_performed", "storage_bytes", "storage_bytes_before_staging") if k in metrics}}


def _bounded(value: Any, limit: int = 20) -> Any:
    if isinstance(value, list):
        result = [_bounded(item, limit) for item in value[:limit]]
        if len(value) > limit:
            result.append({"omitted": len(value) - limit})
        return result
    if isinstance(value, dict):
        return {k: _bounded(v, limit) for k, v in value.items()}
    return value


def _doctor(config: Path, runner: Callable[..., subprocess.CompletedProcess[str]]) -> tuple[dict[str, Any], int]:
    try:
        local = json.loads(config.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        local = {}
    profile = str(local.get("hostProfile", "other")).lower()
    if profile not in {"linux", "termux", "cloud", "server", "other"}:
        profile = "other"
    result = runner([sys.executable, str(DEVKIT), "preflight", "--profile", profile, "--project", str(ROOT)],
                    cwd=ROOT, text=True, capture_output=True)
    report = _load_json(result)
    if report is None:
        return {"status": "blocked", "check": "devkit_preflight", "exit_code": result.returncode,
                "detail": (result.stderr or result.stdout)[-1000:]}, result.returncode or 1
    paths = local.get("paths", {})
    readers = local.get("readerProfiles", {})
    def exists(value: Any) -> bool:
        try:
            return bool(value) and Path(value).expanduser().exists()
        except (OSError, TypeError):
            return False
    capabilities = {
        "local_config": config.is_file(),
        "grounded1_install_exists": exists(paths.get("grounded1Install")),
        "grounded2_install_exists": exists(paths.get("grounded2Install")),
        "grounded1_mapping_exists": exists((readers.get("g1") or {}).get("mappingPath")),
        "grounded2_mapping_exists": exists((readers.get("g2") or {}).get("mappingPath")),
        "dotnet_executable_exists": exists(paths.get("dotnetSdk")),
        "devkit_profile": profile,
    }
    readers = []
    for game in ("grounded1", "grounded2"):
        checked = _engine("update_engine.py", ["status", game], config, runner)
        status = _load_json(checked)
        if status is None:
            readers.append({"game": game, "status": "unavailable", "exit_code": checked.returncode})
        else:
            compact = _status_summary(status)
            readers.append({"game": game, "status": "ready" if status.get("snapshot_matches_existing") else "snapshot_missing",
                            "branch": (compact.get("active") or {}).get("branch"),
                            "build_id": (compact.get("active") or {}).get("build_id"),
                            "engine": (compact.get("active") or {}).get("engine"),
                            "mapping_engine": (compact.get("active") or {}).get("mapping_engine"),
                            "mapping_release": (compact.get("active") or {}).get("mapping_release"),
                            "snapshot_matches_existing": status.get("snapshot_matches_existing")})
    status = "blocked" if report.get("blockers") else "partial" if any(x["status"] != "ready" for x in readers) else "ready"
    summary = {"status": status,
               "devkit": {"profile": profile, "blockers": len(report.get("blockers", [])),
                          "warnings": len((report.get("linux_toolchain") or {}).get("warnings", []))},
               "extractor": capabilities, "readers": readers}
    return summary, 0 if status == "ready" else 1


def dispatch(argv: list[str] | None = None, runner: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run) -> int:
    args = _parser().parse_args(argv)
    config = args.config.expanduser().resolve()
    command = args.command
    if command == "doctor":
        result, code = _doctor(config, runner)
        _emit(result)
        return code
    if command == "storage":
        result = _engine("storage_budget.py", ["--no-record", "--config", str(config)], config, runner)
        data = _load_json(result)
        if data is not None:
            _emit({"status": data.get("status"), "used_bytes": data.get("used_bytes"),
                   "budget_bytes": data.get("budget_bytes"), "remaining_to_maximum_bytes": data.get("remaining_to_maximum_bytes"),
                   "components": data.get("components"), "automatic_deletion": data.get("automatic_deletion")})
        else:
            sys.stdout.write(result.stdout)
        return result.returncode
    if command in {"status", "changes", "unresolved"}:
        limit = getattr(args, "limit", None)
        results = []
        for game in _game_ids(args.game):
            extra = [game]
            if limit is not None:
                extra += ["--limit", str(limit)]
            result = _engine("update_engine.py", [command, *extra], config, runner)
            data = _load_json(result)
            if data is None:
                sys.stderr.write(result.stderr or result.stdout)
                return result.returncode or 1
            if command == "status":
                results.append(_status_summary(data))
            elif command == "changes":
                results.append({"game": game, "changes": _change_counts(data.get("latest_changes") or data.get("changes") or {}),
                                "details": _bounded(data.get("changes", data.get("latest_changes")), limit or 20)})
            else:
                grouped = data.get("grouped") or {}
                results.append({"game": game, "status": data.get("status"), "limit": data.get("limit"),
                                "grouped": grouped,
                                "references": _bounded(data.get("unresolved_reference_sample", []), limit or 20),
                                "truncated": data.get("truncated", False)})
        _emit(results if args.game == "all" else results[0])
        return 0
    if command in {"update", "resume"}:
        selector = args.game
        for game in _game_ids(selector):
            extra = ["update", game]
            if command == "resume" or getattr(args, "resume", False):
                extra.append("--resume")
            else:
                if getattr(args, "dry_run", False): extra.append("--dry-run")
                if getattr(args, "force", False): extra.append("--force")
            result = _engine("update_engine.py", extra, config, runner)
            data = _load_json(result)
            if data is None:
                sys.stderr.write(result.stderr or result.stdout)
                return result.returncode or 1
            summary = _update_summary(data)
            summary["game"] = game
            _emit(summary)
            if result.returncode:
                return result.returncode
        return 0
    if command == "inspect":
        extra = ["inspect", args.object, "--game", GAMES[args.game]]
        if args.fields: extra += ["--fields", args.fields]
        if not args.live: extra.append("--cached")
        result = _engine("phase2.py", extra, config, runner)
        sys.stdout.write(result.stdout)
        if result.stderr: sys.stderr.write(result.stderr)
        return result.returncode
    if command == "archive":
        if args.action == "status":
            try:
                local = json.loads(config.read_text(encoding="utf-8"))
                db_path = Path(local["phase2"]["databasePath"]).expanduser().resolve()
                uri = f"file:{db_path.as_posix()}?mode=ro"
                with sqlite3.connect(uri, uri=True) as db:
                    exists = db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='graphics_archive_runs'").fetchone()
                    rows = db.execute("SELECT game,status,COUNT(*) FROM graphics_archive_runs GROUP BY game,status").fetchall() if exists else []
                _emit({"status": "available" if exists else "empty", "archives": [{"game": r[0], "status": r[1], "count": r[2]} for r in rows]})
                return 0
            except (OSError, KeyError, sqlite3.Error, json.JSONDecodeError) as exc:
                _emit({"status": "unavailable", "reason": type(exc).__name__})
                return 1
        if args.action == "create":
            if not args.game: _parser().error("archive create requiere g1 o g2")
            extra = ["archive", GAMES[args.game]]
        else:
            if not args.file: _parser().error("archive restore requiere --file")
            extra = ["restore", "--archive", str(args.file)]
        result = _engine("graphics_engine.py", extra, config, runner)
        data = _load_json(result)
        if data is not None:
            safe = {k: v for k, v in data.items() if "path" not in k.lower() and "destination" not in k.lower()}
            _emit(safe)
        else:
            sys.stderr.write(result.stderr or result.stdout)
        return result.returncode
    if command == "validate":
        env = os.environ.copy()
        env["PYTHONWARNINGS"] = "error::ResourceWarning"
        env["PYTHONPATH"] = str(POC) + (os.pathsep + env["PYTHONPATH"] if env.get("PYTHONPATH") else "")
        outcomes = []
        for start in (POC, ROOT / "tool" / "tests"):
            result = runner([sys.executable, "-m", "unittest", "discover", "-s", str(start), "-p", "test_*.py"],
                            cwd=ROOT, env=env, text=True, capture_output=True)
            output = [line for line in (result.stderr + result.stdout).splitlines() if line.strip()]
            outcomes.append({"suite": start.name, "status": "passed" if result.returncode == 0 else "failed",
                             "summary": output[-2:] if output else []})
            if result.returncode:
                _emit({"status": "failed", "suites": outcomes})
                return result.returncode
        _emit({"status": "passed", "suites": outcomes})
        return 0
    return 2


if __name__ == "__main__":
    raise SystemExit(dispatch())
