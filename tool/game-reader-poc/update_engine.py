#!/usr/bin/env python3
"""Deterministic update detection, impact planning and private candidate staging."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sqlite3
import tarfile
import tempfile
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath
from typing import Any

import data_engine
import graphics_engine
import localization_engine
import phase2
import storage_budget

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CONFIG = ROOT / "docs/extractor-v2/device.local.json"
UPDATE_SCHEMA = "aphidex-update-candidate-v1"
ORCHESTRATOR_SCHEMA = "aphidex-update-engine-v1"
GRAPHICS_BATCH_LIMIT = 250
GRAPHICS_TYPES = ("creature-card", "gold-card", "item-icon", "map")


class UpdateError(RuntimeError):
    pass


def _load_config(path: Path) -> dict[str, Any]:
    config = json.loads(path.read_text(encoding="utf-8"))
    if not config.get("phase2", {}).get("databasePath"):
        raise UpdateError("device-local SQLite path is missing")
    if not config.get("storageBudget", {}).get("rootPath"):
        raise UpdateError("device-local SSD storage root is missing")
    return config


def _read_db(config: dict[str, Any]) -> sqlite3.Connection:
    db_path = Path(config["phase2"]["databasePath"]).expanduser().resolve()
    if not db_path.is_file():
        raise UpdateError("active extractor SQLite database does not exist")
    db = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=30)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA busy_timeout=30000")
    return db


def _write_db(config: dict[str, Any]) -> sqlite3.Connection:
    db_path = Path(config["phase2"]["databasePath"]).expanduser().resolve()
    db = phase2.init_db(db_path)
    db.executescript("""
        CREATE TABLE IF NOT EXISTS update_runs (
            run_id TEXT PRIMARY KEY, game TEXT NOT NULL, branch TEXT NOT NULL,
            build_id TEXT NOT NULL, snapshot_id TEXT NOT NULL, previous_snapshot_id TEXT,
            source_fingerprint TEXT NOT NULL, tool_fingerprint TEXT NOT NULL,
            mode TEXT NOT NULL, status TEXT NOT NULL, detection_json TEXT NOT NULL,
            plan_json TEXT NOT NULL, summary_json TEXT NOT NULL DEFAULT '{}',
            staging_path TEXT, archive_path TEXT, started_at TEXT NOT NULL,
            completed_at TEXT, error TEXT
        );
        CREATE INDEX IF NOT EXISTS update_runs_latest ON update_runs(game,branch,started_at);
        CREATE TABLE IF NOT EXISTS update_stage_runs (
            run_id TEXT NOT NULL, stage TEXT NOT NULL, attempt INTEGER NOT NULL,
            status TEXT NOT NULL, started_at TEXT NOT NULL, completed_at TEXT,
            result_json TEXT NOT NULL DEFAULT '{}', error TEXT,
            PRIMARY KEY(run_id,stage,attempt)
        );
    """)
    db.commit()
    return db


def _iso_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def _file_stat(path: Path) -> tuple[int, int, int, int]:
    stat = path.stat()
    return (stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns, getattr(stat, "st_ino", 0))


def _hash_container_set(db: sqlite3.Connection, archive_root: Path) -> tuple[list[dict[str, Any]], str, int, int]:
    if not archive_root.is_dir():
        raise UpdateError("active game package directory is unavailable")
    entries: list[dict[str, Any]] = []
    reused = read_bytes = 0
    for path in sorted((item for item in archive_root.iterdir() if item.is_file()
                        and item.suffix.casefold() in phase2.ARCHIVE_EXTENSIONS), key=lambda item: item.name.casefold()):
        before = _file_stat(path)
        cache = db.execute("""SELECT sha256 FROM file_hash_cache WHERE path=? AND size=? AND mtime_ns=?
            AND ctime_ns=? AND inode=?""", (str(path.resolve()), *before)).fetchone()
        if cache:
            digest = str(cache["sha256"])
            reused += 1
        else:
            digest = phase2._sha256_file(path)
            read_bytes += before[0]
            if before != _file_stat(path):
                raise phase2.Phase2Error("A package container changed while it was being fingerprinted.")
        entries.append({"relative_path": path.name, "suffix": path.suffix.casefold(), "size": before[0],
                        "sha256": digest, "_stat": before, "_path": path})
    payload = "\n".join(sorted(f"{r['relative_path'].casefold()}:{r['suffix']}:{r['sha256']}" for r in entries)).encode()
    return entries, hashlib.sha256(payload).hexdigest(), reused, read_bytes


def _lookup_snapshot(db: sqlite3.Connection, game: str, branch: str) -> sqlite3.Row | None:
    return db.execute("SELECT * FROM snapshots WHERE game=? AND branch=? ORDER BY created_at DESC,last_seen DESC LIMIT 1",
                      (game, branch)).fetchone()


def _package_cache(db: sqlite3.Connection, fingerprint: str) -> list[str]:
    return [str(row[0]) for row in db.execute("SELECT package_path FROM package_index_cache WHERE source_fingerprint=? ORDER BY package_path", (fingerprint,))]


def _mapping_for_grounded2(config: dict[str, Any], install: phase2.SteamInstall, snapshot: sqlite3.Row | None,
                           assets: list[str] | None) -> tuple[Path, dict[str, Any], dict[str, Any] | None]:
    releases = json.loads(snapshot["content_releases"]) if snapshot else []
    candidates = phase2._mapping_candidates(config, install.install)
    try:
        selected, meta = phase2._choose_mapping(candidates, install.install, releases)
        previous_validation = json.loads(snapshot["mapping_validation"] or "{}") if snapshot else None
        if snapshot and meta["sha256"] == snapshot["mapping_sha256"]:
            return selected, meta, previous_validation
    except phase2.Phase2Error:
        pass
    detected = phase2.detect_active(config, cached_assets=assets)
    return detected["_mapping_path"], detected["mapping"], detected["mapping_compatibility"]


def detect_current(game: str, config_path: Path = DEFAULT_CONFIG) -> dict[str, Any]:
    """Read install metadata and content fingerprints without updating the database."""
    if game not in ("grounded1", "grounded2"):
        raise ValueError("game must be grounded1 or grounded2")
    config = _load_config(config_path)
    db = _read_db(config)
    try:
        if game == "grounded2":
            steam = phase2.discover_steam_install(config)
            install, branch, build_id = steam.install, steam.branch, steam.build_id
            archive_relative = steam.archive_relative
            archive_root = install / archive_relative
            manifest_hash = steam.manifest_hash
            reader_profile = config.get("readerProfiles", {}).get("g2", {})
        else:
            reader_profile = config.get("readerProfiles", {}).get("g1", {})
            paths = config.get("paths", {})
            install = Path(str(paths.get(reader_profile.get("installationPathKey", ""), ""))).expanduser().resolve()
            branch = "local"
            build_id = str(reader_profile.get("buildId", "configured"))
            archive_relative = str(reader_profile.get("archiveRelativePath", ""))
            archive_root = install / archive_relative
            manifest_hash = None
            if not install.is_dir() or not archive_root.is_dir():
                raise UpdateError("configured Maine install or package directory is unavailable")

        previous = _lookup_snapshot(db, game, branch)
        entries, source_fp, reused, bytes_read = _hash_container_set(db, archive_root)
        if game == "grounded1":
            mapping_path = Path(str(reader_profile.get("mappingPath", ""))).expanduser()
            if not mapping_path.is_file():
                raise UpdateError("configured Maine mapping is unavailable")
            mapping = phase2.mapping_metadata(mapping_path)
            engine = str(reader_profile.get("engine", ""))
            compatibility = json.loads(previous["mapping_validation"] or "{}") if previous else None
            if previous and mapping["sha256"] != previous["mapping_sha256"]:
                compatibility = {"status": "changed_mapping_requires_validation"}
            content_releases: list[str] = []
        else:
            cached_assets = _package_cache(db, source_fp)
            mapping_path, mapping, compatibility = _mapping_for_grounded2(config, steam, previous,
                                                                            cached_assets or None)
            engine = str(mapping.get("engine") or "")
            content_releases = json.loads(previous["content_releases"]) if previous and source_fp == previous["source_fingerprint"] else []
            if not content_releases and cached_assets:
                content_releases = phase2._release_markers(cached_assets)

        mapping_path = mapping_path.resolve()

        if not engine:
            raise UpdateError("active Unreal engine version is unknown")
        mapping_sha = str(mapping.get("sha256") or mapping.get("mapping_sha256") or "")
        if not mapping_sha:
            raise UpdateError("active mapping has no content hash")
        same_snapshot = bool(previous and previous["build_id"] == build_id
                             and previous["source_fingerprint"] == source_fp
                             and previous["mapping_sha256"] == mapping_sha
                             and previous["engine"] == engine)
        snapshot_id = str(previous["snapshot_id"]) if same_snapshot else None
        mapping_unchanged = bool(previous and mapping_sha == previous["mapping_sha256"])
        build_unchanged = bool(previous and str(previous["build_id"]) == build_id)
        snapshot_files = {str(r["relative_path"]): str(r["sha256"]) for r in
                          db.execute("SELECT relative_path,sha256 FROM snapshot_files WHERE snapshot_id=?", (previous["snapshot_id"],))} if previous else {}
        current_files = {str(r["relative_path"]): str(r["sha256"]) for r in entries}
        added = sorted(current_files.keys() - snapshot_files.keys())
        removed = sorted(snapshot_files.keys() - current_files.keys())
        changed = sorted(p for p in current_files.keys() & snapshot_files.keys() if current_files[p] != snapshot_files[p])
        package_paths = _package_cache(db, source_fp)
        if not package_paths and same_snapshot:
            package_paths = [str(r[0]) for r in db.execute("SELECT asset_path FROM snapshot_assets WHERE snapshot_id=?", (previous["snapshot_id"],))]
        package_set_known = bool(package_paths)
        previous_packages = {str(r[0]) for r in db.execute("SELECT asset_path FROM snapshot_assets WHERE snapshot_id=?", (previous["snapshot_id"],))} if previous else set()
        added_packages = sorted(set(package_paths) - previous_packages) if package_set_known else []
        removed_packages = sorted(previous_packages - set(package_paths)) if package_set_known else []
        snapshot_identity = hashlib.sha256("\0".join((game, branch, build_id, source_fp, mapping_sha)).encode()).hexdigest()[:24]
        target_row = db.execute("SELECT snapshot_id FROM snapshots WHERE game=? AND branch=? AND build_id=? AND source_fingerprint=? AND mapping_sha256=?",
                                (game, branch, build_id, source_fp, mapping_sha)).fetchone()
        if target_row:
            snapshot_id = str(target_row["snapshot_id"])
        previous_id = str(previous["snapshot_id"]) if previous else None
        if game == "grounded2" and not manifest_hash:
            manifest_hash = None
        if game == "grounded2":
            check = phase2.discover_steam_install(config)
            stable = check.manifest_hash == steam.manifest_hash and check.build_id == build_id and check.branch == branch
        else:
            stable = True
        for entry in entries:
            if entry["_stat"] != _file_stat(entry["_path"]):
                stable = False
        try:
            stable = stable and phase2.mapping_metadata(mapping_path)["sha256"] == mapping_sha
        except (OSError, phase2.Phase2Error):
            stable = False
        return {
            "schema": ORCHESTRATOR_SCHEMA, "game": game, "platform": "steam" if game == "grounded2" else "local",
            "branch": branch, "steam_build_id": build_id if game == "grounded2" else None,
            "build_id": build_id, "internal_build": content_releases,
            "previous_build_id": str(previous["build_id"]) if previous else None,
            "build_unchanged": build_unchanged, "mapping_unchanged": mapping_unchanged,
            "engine": engine, "mapping": {k: mapping.get(k) for k in ("file_name", "engine", "game_release", "unreal_changelist", "sha256", "mapping_sha256") if mapping.get(k)},
            "mapping_compatibility": compatibility,
            "manifest_sha256": manifest_hash,
            "source_fingerprint": source_fp, "container_count": len(entries),
            "container_bytes": sum(int(r["size"]) for r in entries),
            "container_hashes_reused": reused, "container_bytes_read": bytes_read,
            "snapshot_id": snapshot_id or snapshot_identity, "snapshot_matches_existing": same_snapshot,
            "previous_snapshot_id": previous_id, "container_changes": {"added": added, "removed": removed, "changed": changed},
            "package_inventory_known": package_set_known,
            "package_changes": {"added": added_packages, "removed": removed_packages},
            "stable_during_detection": stable,
        }
    finally:
        db.close()


def impact_plan(detection: dict[str, Any], tool_changes: dict[str, Any] | None = None) -> dict[str, Any]:
    changed_containers = detection["container_changes"]
    game_changed = bool(changed_containers["added"] or changed_containers["removed"] or changed_containers["changed"])
    package_changed = bool(detection["package_changes"]["added"] or detection["package_changes"]["removed"])
    graph_coverage = "partial" if game_changed else "not_needed"
    invalidation = "none"
    if game_changed:
        invalidation = "conservative_domain_wide"
        graph_coverage = "incomplete_package_hashes_or_partial_graph"
    elif package_changed:
        invalidation = "package_and_known_dependents"
        graph_coverage = "partial_graph; unknown references remain domain-sensitive"
    tools_changed = bool(tool_changes and tool_changes.get("changed"))
    mapping_changed = bool(detection.get("previous_snapshot_id") is not None
                          and detection.get("mapping_unchanged") is False)
    mapping_validation = detection.get("mapping_compatibility") or {}
    mapping_status = str(mapping_validation.get("status", "")) if isinstance(mapping_validation, dict) else ""
    mapping_incompatible = mapping_changed and mapping_status not in {"verified", "validated"}
    baseline_missing = detection.get("previous_snapshot_id") is None
    if mapping_changed:
        invalidation = "mapping_and_domain_wide"
    elif tools_changed and invalidation == "none":
        invalidation = "tool_signature_domain_wide"
    domains_need_run = game_changed or package_changed or tools_changed or mapping_changed or baseline_missing
    domains = {"data": "run" if domains_need_run else "reuse",
               "localization": "run" if domains_need_run else "reuse",
               "graphics": "run" if domains_need_run else "reuse"}
    if mapping_incompatible:
        domains = {name: "blocked" for name in domains}
    build_changed = detection.get("build_unchanged") is False and detection.get("previous_build_id") is not None
    return {"game_content_changed": game_changed, "package_inventory_changed": package_changed,
            "baseline_missing": baseline_missing,
            "build_changed": build_changed, "mapping_changed": mapping_changed,
            "mapping_compatible": not mapping_incompatible,
            "tools_changed": tools_changed, "tool_changes": tool_changes or {"changed": False},
            "invalidation": invalidation, "graph_coverage": graph_coverage,
            "changed_container_count": sum(len(changed_containers.get(key, [])) for key in ("added", "removed", "changed")),
            "added_package_count": len(detection["package_changes"]["added"]),
            "removed_package_count": len(detection["package_changes"]["removed"]),
            "domains": domains, "no_op": not (game_changed or package_changed or build_changed or mapping_changed or tools_changed or baseline_missing),
            "blocked": mapping_incompatible,
            "block_reason": "mapping compatibility must be verified before extraction" if mapping_incompatible else None}


def semantic_record_diff(previous: dict[str, dict[str, Any]], current: dict[str, dict[str, Any]],
                         complete: bool) -> dict[str, Any]:
    added = sorted(current.keys() - previous.keys())
    removed = sorted(previous.keys() - current.keys()) if complete else []
    unknown = sorted(previous.keys() - current.keys()) if not complete else []
    modified = []
    for key in sorted(current.keys() & previous.keys()):
        before, after = previous[key], current[key]
        changes = data_engine._value_diff(before, after)
        if changes:
            modified.append({"id": key, "fields": changes})
    return {"new": added, "modified": modified, "removed_confirmed": removed,
            "not_found_unknown": unknown, "removals_authorized": complete}


def _is_variant_record(entity_id: str, record: dict[str, Any]) -> bool:
    data = record.get("data", record)
    if not isinstance(data, dict):
        return False
    if any(key in data for key in ("variantOf", "baseCreature", "variantId", "combatModifiers", "encounterSeed")):
        return True
    token = entity_id.casefold()
    return any(marker in token for marker in ("orc", "ogrr", "raid", "boss", "miniboss", "summon", "invocation", "wave", "ibm"))


def _tools_fingerprint() -> tuple[str, dict[str, str]]:
    modules = {"asset_index": phase2, "data_engine": data_engine,
               "localization": localization_engine, "graphics": graphics_engine}
    hashes = {name: hashlib.sha256(Path(module.__file__).read_bytes()).hexdigest()
              for name, module in modules.items()}
    hashes["game_knowledge_registry"] = hashlib.sha256(data_engine.REGISTRY_PATH.read_bytes()).hexdigest()
    hashes["versions"] = hashlib.sha256(json.dumps({"graph": phase2.GRAPH_SCHEMA,
        "data": data_engine.DATA_SCHEMA, "normalizer": data_engine.NORMALIZER_VERSION,
        "registry": data_engine.REGISTRY_VERSION, "localization": localization_engine.SCHEMA_VERSION,
        "graphics": graphics_engine.DECODER_VERSION}, sort_keys=True).encode()).hexdigest()
    return hashlib.sha256(json.dumps(hashes, sort_keys=True).encode()).hexdigest(), hashes


def _tool_delta(db: sqlite3.Connection, game: str, branch: str, fingerprint: str,
                current_hashes: dict[str, str] | None = None) -> dict[str, Any]:
    try:
        prior = db.execute("SELECT tool_fingerprint,staging_path FROM update_runs WHERE game=? AND branch=? AND status IN ('complete','partial','no_change','pending_archive') ORDER BY started_at DESC LIMIT 1", (game, branch)).fetchone()
    except sqlite3.OperationalError as exc:
        if "no such table" not in str(exc).casefold():
            raise
        prior = None
    if prior is None:
        return {"changed": False, "baseline": "unobserved; module caches remain authoritative", "previous": None, "current": fingerprint}
    old = str(prior["tool_fingerprint"])
    if old != fingerprint and current_hashes and prior["staging_path"]:
        try:
            previous = json.loads(Path(prior["staging_path"]).read_text(encoding="utf-8"))
            previous_hashes = previous.get("identity", {}).get("tool_hashes", {})
            keys = ("asset_index", "data_engine", "localization", "graphics", "game_knowledge_registry", "versions")
            if previous_hashes and all(previous_hashes.get(key) == current_hashes.get(key) for key in keys):
                return {"changed": False, "baseline": "engine signatures unchanged; orchestration-only fingerprint change",
                        "previous": old, "current": fingerprint}
        except (OSError, ValueError, TypeError):
            pass
    return {"changed": old != fingerprint, "baseline": "observed", "previous": old, "current": fingerprint}


def _container_delta(db: sqlite3.Connection, previous_id: str | None, current_id: str) -> dict[str, Any]:
    if not previous_id:
        return {"added": [], "removed": [], "changed": [], "baseline": "none"}
    before = {str(r["relative_path"]): str(r["sha256"]) for r in db.execute("SELECT relative_path,sha256 FROM snapshot_files WHERE snapshot_id=?", (previous_id,))}
    after = {str(r["relative_path"]): str(r["sha256"]) for r in db.execute("SELECT relative_path,sha256 FROM snapshot_files WHERE snapshot_id=?", (current_id,))}
    return {"added": sorted(after.keys() - before.keys()), "removed": sorted(before.keys() - after.keys()),
            "changed": sorted(k for k in before.keys() & after.keys() if before[k] != after[k]), "baseline": "snapshot_files SHA-256"}


def _package_delta(db: sqlite3.Connection, previous_id: str | None, current_id: str) -> dict[str, Any]:
    if not previous_id:
        return {"added": [], "removed": [], "inventory_known": False}
    before = {str(r[0]) for r in db.execute("SELECT asset_path FROM snapshot_assets WHERE snapshot_id=?", (previous_id,))}
    after = {str(r[0]) for r in db.execute("SELECT asset_path FROM snapshot_assets WHERE snapshot_id=?", (current_id,))}
    return {"added": sorted(after - before), "removed": sorted(before - after), "inventory_known": True}


def _graph_dependents(db: sqlite3.Connection, snapshot_id: str, changed_packages: list[str]) -> dict[str, Any]:
    scan_count = int(db.execute("SELECT COUNT(*) FROM graph_scan_state WHERE snapshot_id=? AND status='scanned'", (snapshot_id,)).fetchone()[0])
    edges: set[str] = set()
    for package in changed_packages:
        canonical = phase2._canonical_graph_package(package)
        rows = db.execute("SELECT DISTINCT source_package FROM graph_edges WHERE snapshot_id=? AND lower(target_path)=lower(?)", (snapshot_id, canonical)).fetchall()
        edges.update(str(row[0]) for row in rows)
    return {"known_dependents": sorted(edges), "graph_scanned_packages": scan_count,
            "coverage": "partial" if scan_count < int(db.execute("SELECT COUNT(*) FROM snapshot_assets WHERE snapshot_id=?", (snapshot_id,)).fetchone()[0]) else "complete"}


def _archive_reconciliation(config: dict[str, Any], db: sqlite3.Connection) -> dict[str, Any]:
    root = Path(config["storageBudget"]["rootPath"]).expanduser().resolve() / "scratch" / "graphics" / "restored"
    rows = db.execute("SELECT * FROM graphics_archive_runs ORDER BY created_at,archive_id").fetchall()
    archived = restored = verified_archives = 0
    missing: list[str] = []
    failures: list[str] = []
    for row in rows:
        path = Path(str(row["archive_path"]))
        if not path.is_file():
            missing.append(path.name)
            continue
        try:
            manifest, _ = graphics_engine._verify_tar(path)
            digest = graphics_engine._hash_file(path)
            if digest != row["archive_sha256"] or len(manifest) != int(row["file_count"]):
                raise ValueError("archive checksum/count differs from SQLite registry")
            archived += len(manifest)
            verified_archives += 1
            restore_root = root / digest[:16]
            restored_for_archive = 0
            for record in manifest:
                relative = PurePosixPath(record["archiveName"])
                target = restore_root.joinpath(*relative.parts)
                if target.is_file() and target.stat().st_size == record["bytes"] and graphics_engine._hash_file(target) == record["sha256"]:
                    restored_for_archive += 1
            restored += restored_for_archive
            if restored_for_archive != len(manifest):
                failures.append(f"{path.name}: restored {restored_for_archive}/{len(manifest)}")
        except (OSError, ValueError, tarfile.TarError) as exc:
            failures.append(f"{path.name}: {type(exc).__name__}")
    return {"archive_runs": len(rows), "verified_archives": verified_archives,
            "archived_files": archived, "restored_files_verified": restored,
            "difference": archived - restored, "missing_archives": missing,
            "failures": failures, "status": "reconciled" if not missing and not failures and archived == restored else "pending"}


def _candidate_summary(package: dict[str, Any]) -> dict[str, Any]:
    summary = {"schema": package["schema"], "run_id": package["run_id"], "status": package["status"],
            "game": package["identity"]["game"], "snapshot": package["identity"]["snapshot_id"],
            "branch": package["identity"]["branch"], "build_id": package["identity"]["build_id"],
            "plan": package.get("plan"), "changes": package["changes"], "domains": package["domains"],
            "pending_dependencies": package["pending_dependencies"],
            "validation": package["validation"], "metrics": package["metrics"],
            "archive": package.get("archive")}
    return _redact_local_paths(summary)


def _redact_local_paths(value: Any) -> Any:
    """Remove machine-specific path fields from staged/terminal reports."""
    if isinstance(value, dict):
        private_keys = {"path", "activepath", "metadatapath", "detailpath", "scratchpath", "archivepath"}
        return {key: _redact_local_paths(item) for key, item in value.items()
                if key.casefold() not in private_keys}
    if isinstance(value, list):
        return [_redact_local_paths(item) for item in value]
    if isinstance(value, str) and (value.startswith(("/mnt/", "/home/", "/tmp/", "C:\\", "D:\\"))):
        return "<local-path>"
    return value


def _write_candidate(config: dict[str, Any], detection: dict[str, Any], package: dict[str, Any],
                     config_path: Path) -> tuple[str, str | None]:
    storage = Path(config["storageBudget"]["rootPath"]).expanduser().resolve()
    folder = storage / "scratch" / "update-engine" / detection["game"] / detection["branch"] / package["run_id"]
    folder.mkdir(parents=True, exist_ok=True, mode=0o700)
    path = folder / "candidate.json"
    temp = path.with_name(path.name + f".{uuid.uuid4().hex}.tmp")
    payload = json.dumps(package, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    with temp.open("xb") as stream:
        stream.write(payload)
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(temp, path)
    return str(path), hashlib.sha256(payload).hexdigest()


def _archive_candidate(config: dict[str, Any], candidate_path: Path, run_id: str,
                       game: str, branch: str, digest: str) -> dict[str, Any]:
    root_value = config.get("paths", {}).get("graphicsArchiveRoot")
    if not root_value:
        return {"status": "pending", "reason": "archive destination is not configured"}
    dest_dir = Path(root_value).expanduser().resolve() / "updates" / game / branch
    if not any(path.is_mount() for path in (dest_dir, *dest_dir.parents)):
        return {"status": "pending", "reason": "archive destination is not mounted"}
    try:
        dest_dir.mkdir(parents=True, exist_ok=True)
        final = dest_dir / f"{run_id}.tar.gz"
        fd, name = tempfile.mkstemp(prefix=".update-", suffix=".tmp", dir=dest_dir)
        os.close(fd)
        temp = Path(name)
        try:
            with tarfile.open(temp, "w:gz", compresslevel=6) as archive:
                record = tarfile.TarInfo("candidate.json")
                record.size = candidate_path.stat().st_size
                record.mtime = int(candidate_path.stat().st_mtime)
                with candidate_path.open("rb") as source:
                    archive.addfile(record, source)
                manifest = json.dumps({"schema": "aphidex-update-archive-v1", "run_id": run_id,
                                       "candidate_sha256": digest, "bytes": candidate_path.stat().st_size},
                                      separators=(",", ":")).encode()
                record = tarfile.TarInfo("manifest.json")
                record.size = len(manifest)
                archive.addfile(record, __import__("io").BytesIO(manifest))
            with tarfile.open(temp, "r:gz") as archive:
                candidate = archive.extractfile("candidate.json").read()
                check = hashlib.sha256(candidate).hexdigest()
                metadata = json.load(archive.extractfile("manifest.json"))
            if check != digest or metadata.get("candidate_sha256") != digest:
                raise ValueError("update staging archive checksum mismatch")
            with temp.open("rb") as stream:
                os.fsync(stream.fileno())
            os.replace(temp, final)
            return {"status": "verified", "path": str(final), "sha256": graphics_engine._hash_file(final),
                    "bytes": final.stat().st_size, "candidate_sha256": digest}
        finally:
            temp.unlink(missing_ok=True)
    except (OSError, ValueError, tarfile.TarError) as exc:
        return {"status": "pending", "reason": type(exc).__name__ + ": " + str(exc)[:160]}


def _start_stage(db: sqlite3.Connection, run_id: str, stage: str) -> int:
    attempt = int(db.execute("SELECT COALESCE(MAX(attempt),0)+1 FROM update_stage_runs WHERE run_id=? AND stage=?",
                             (run_id, stage)).fetchone()[0])
    db.execute("INSERT INTO update_stage_runs(run_id,stage,attempt,status,started_at) VALUES(?,?,?,?,?)",
               (run_id, stage, attempt, "running", _iso_now()))
    db.commit()
    return attempt


def _finish_stage(db: sqlite3.Connection, run_id: str, stage: str, attempt: int,
                  status: str, result: dict[str, Any] | None = None, error: str | None = None) -> None:
    db.execute("UPDATE update_stage_runs SET status=?,completed_at=?,result_json=?,error=? WHERE run_id=? AND stage=? AND attempt=?",
               (status, _iso_now(), json.dumps(result or {}, ensure_ascii=False, separators=(",", ":")), error,
                run_id, stage, attempt))
    db.commit()


def _tool_delta_for_update(db: sqlite3.Connection, game: str, branch: str, tool_fp: str,
                           tool_hashes: dict[str, str]) -> dict[str, Any]:
    return _tool_delta(db, game, branch, tool_fp, tool_hashes)


def _run_data(game: str, config_path: Path = DEFAULT_CONFIG) -> dict[str, Any]:
    return data_engine.extract_all_domains(game, output_mode="summary", config_path=config_path)


def _run_localization(game: str) -> dict[str, Any]:
    culture_result = localization_engine.query(game, "cultures")
    locales = sorted({str(row.get("culture")) for row in culture_result.get("cultures", [])
                      if row.get("culture") and (row.get("stringTableBundleAvailable") or row.get("locresFiles", 0))},
                     key=str.casefold)
    if not locales:
        return {"status": "blocked", "reason": "no cultures are available from indexed resources"}
    return localization_engine.extract(game, locales, output_mode="summary")


def _run_graphics(game: str, config: dict[str, Any], snapshot_id: str, config_path: Path) -> dict[str, Any]:
    db = graphics_engine.connect(config)
    try:
        snapshot = graphics_engine.selected_snapshot(db, game, snapshot_id)
        results = []
        for resource_type in GRAPHICS_TYPES:
            try:
                result = graphics_engine.run_texture_batch(config, db, snapshot, resource_type,
                                                           GRAPHICS_BATCH_LIMIT, config_path)
                result["remaining_candidates"] = max(0, int(result.get("candidates", 0)) - int(result.get("cached", 0)) - int(result.get("selected", 0)))
                result["status"] = "partial" if result.get("failed") or result["remaining_candidates"] else "executed"
                results.append(result)
            except (OSError, RuntimeError, ValueError, sqlite3.Error) as exc:
                results.append({"type": resource_type, "status": "failed",
                                "error_type": type(exc).__name__, "reason": str(exc)[:240]})
        return {"status": "partial" if any(item["status"] != "executed" for item in results) else "executed",
                "categories": results}
    finally:
        db.close()


def _engine_outputs(game: str, config: dict[str, Any], snapshot_id: str,
                    plan: dict[str, Any], force: bool, config_path: Path = DEFAULT_CONFIG) -> tuple[dict[str, Any], dict[str, tuple[str, dict[str, Any]]]]:
    results: dict[str, Any] = {}
    actions: dict[str, tuple[str, dict[str, Any]]] = {}
    if plan["domains"]["data"] == "run" or force:
        try:
            results["data"] = _run_data(game, config_path)
            state = str(results["data"].get("status", "complete")).casefold()
            actions["data"] = ("failed" if state in {"failed", "blocked", "error"} else "partial" if state == "partial" else "completed", results["data"])
        except Exception as exc:
            actions["data"] = ("failed", {"error_type": type(exc).__name__, "reason": str(exc)[:240]})
    else:
        actions["data"] = ("skipped", {"reason": "no relevant game or data-engine input change"})
    if plan["domains"]["localization"] == "run" or force:
        try:
            results["localization"] = _run_localization(game)
            state = str(results["localization"].get("status", "complete")).casefold()
            actions["localization"] = ("failed" if state in {"failed", "blocked", "error"} else "partial" if state == "partial" else "completed", results["localization"])
        except Exception as exc:
            actions["localization"] = ("failed", {"error_type": type(exc).__name__, "reason": str(exc)[:240]})
    else:
        actions["localization"] = ("skipped", {"reason": "no relevant game or localization-engine input change"})
    if plan["domains"]["graphics"] == "run" or force:
        try:
            results["graphics"] = _run_graphics(game, config, snapshot_id, config_path)
            actions["graphics"] = ("completed" if results["graphics"].get("status") == "executed" else "partial", results["graphics"])
        except Exception as exc:
            actions["graphics"] = ("failed", {"error_type": type(exc).__name__, "reason": str(exc)[:240]})
    else:
        actions["graphics"] = ("skipped", {"reason": "no relevant game or graphics-engine input change"})
    return results, actions


def _snapshot_changes(db: sqlite3.Connection, game: str, previous_id: str | None,
                      snapshot_id: str, engine_results: dict[str, Any]) -> dict[str, Any]:
    containers = _container_delta(db, previous_id, snapshot_id)
    packages = _package_delta(db, previous_id, snapshot_id)
    changed_packages = sorted(set(packages["added"] + packages["removed"]))
    dependents = _graph_dependents(db, previous_id, changed_packages) if previous_id and changed_packages else {
        "known_dependents": [], "graph_scanned_packages": 0, "coverage": "not_needed"}

    semantic = {"entities": {"new": [], "modified": [], "removed_confirmed": [], "not_found_unknown": []},
                "variants": {"new": [], "modified": [], "removed_confirmed": [], "not_found_unknown": []},
                "domains": {}}
    localization: dict[str, Any] = {"new": [], "changed": [], "not_found_unknown": 0, "unresolved": 0}
    graphics: dict[str, Any] = {"new": [], "modified": [], "removed_confirmed": []}
    if previous_id:
        categories = {str(row[0]) for row in db.execute("SELECT DISTINCT category FROM data_engine_baselines WHERE snapshot_id=? AND game=?", (snapshot_id, game))}
        categories.update(str(row[0]) for row in db.execute("SELECT DISTINCT category FROM data_engine_baselines WHERE snapshot_id=? AND game=?", (previous_id, game)))
        for category in sorted(categories):
            old_rows = db.execute("SELECT entity_id,record_json FROM data_engine_baselines WHERE snapshot_id=? AND game=? AND category=? ORDER BY created_at", (previous_id, game, category)).fetchall()
            new_rows = db.execute("SELECT entity_id,record_json FROM data_engine_baselines WHERE snapshot_id=? AND game=? AND category=? ORDER BY created_at", (snapshot_id, game, category)).fetchall()
            def records(rows):
                values = {}
                for row in rows:
                    value = json.loads(row["record_json"])
                    values[str(row["entity_id"])] = value
                return values
            old_all, new_all = records(old_rows), records(new_rows)
            if category in {"creature", "creature_variants"}:
                variant_ids = {entity_id for entity_id, value in {**old_all, **new_all}.items() if _is_variant_record(entity_id, value)}
                base_old = {key: value.get("data", value) for key, value in old_all.items() if key not in variant_ids}
                base_new = {key: value.get("data", value) for key, value in new_all.items() if key not in variant_ids}
                variant_old = {key: value.get("data", value) for key, value in old_all.items() if key in variant_ids}
                variant_new = {key: value.get("data", value) for key, value in new_all.items() if key in variant_ids}
                base_diff = semantic_record_diff(base_old, base_new, complete=False)
                variant_diff = semantic_record_diff(variant_old, variant_new, complete=False)
                for bucket, diff in (("entities", base_diff), ("variants", variant_diff)):
                    for field in ("new", "modified", "removed_confirmed", "not_found_unknown"):
                        semantic[bucket][field].extend(diff[field])
                    semantic[bucket]["removals_authorized"] = False
            else:
                semantic["domains"][category] = semantic_record_diff(
                    {key: value.get("data", value) for key, value in old_all.items()},
                    {key: value.get("data", value) for key, value in new_all.items()}, complete=False)
        semantic["loot"] = semantic["domains"].get("loot", {"new": [], "modified": [], "removed_confirmed": [], "not_found_unknown": []})
        loc_rows = db.execute("""SELECT identity_sha256,requested_culture,resolved_text,resolution_status,source_package,field_path
            FROM localization_texts WHERE snapshot_id=? ORDER BY identity_sha256,requested_culture""", (snapshot_id,)).fetchall()
        old_loc = {(r["identity_sha256"], r["requested_culture"]): (r["resolved_text"], r["resolution_status"]) for r in db.execute("SELECT identity_sha256,requested_culture,resolved_text,resolution_status FROM localization_texts WHERE snapshot_id=?", (previous_id,))}
        for row in loc_rows:
            key = (row["identity_sha256"], row["requested_culture"])
            value = (row["resolved_text"], row["resolution_status"])
            if key not in old_loc:
                localization["new"].append({"identity": row["identity_sha256"], "culture": row["requested_culture"], "source_package": row["source_package"], "field_path": row["field_path"]})
            elif old_loc[key] != value:
                localization["changed"].append({"identity": row["identity_sha256"], "culture": row["requested_culture"], "source_package": row["source_package"], "field_path": row["field_path"]})
        current_loc = {(r["identity_sha256"], r["requested_culture"]) for r in loc_rows}
        localization["not_found_unknown"] = len(set(old_loc) - current_loc)
        localization["unresolved"] = int(db.execute("SELECT COUNT(*) FROM localization_texts WHERE snapshot_id=? AND resolution_status NOT IN ('resolved','resolved_same_as_source')", (snapshot_id,)).fetchone()[0])
        old_graphics = {(r["asset_path"], r["resource_type"], r["entity_id"]): r for r in db.execute("SELECT * FROM graphics_assets WHERE snapshot_id=?", (previous_id,))}
        new_graphics = {(r["asset_path"], r["resource_type"], r["entity_id"]): r for r in db.execute("SELECT * FROM graphics_assets WHERE snapshot_id=?", (snapshot_id,))}
        for key in sorted(new_graphics.keys() - old_graphics.keys()):
            row = new_graphics[key]
            graphics["new"].append({"asset": key[0], "type": key[1], "entity_id": key[2], "png_sha256": row["png_sha256"]})
        for key in sorted(new_graphics.keys() & old_graphics.keys()):
            before, after = old_graphics[key], new_graphics[key]
            if before["source_mip_sha256"] != after["source_mip_sha256"] or before["png_sha256"] != after["png_sha256"]:
                graphics["modified"].append({"asset": key[0], "type": key[1], "entity_id": key[2], "before": before["png_sha256"], "after": after["png_sha256"]})
        # A missing export is not an image deletion. Confirm removal only from a complete package inventory.
        if packages["inventory_known"] and containers["baseline"] != "none":
            new_asset_paths = {str(r[0]) for r in db.execute("SELECT asset_path FROM snapshot_assets WHERE snapshot_id=?", (snapshot_id,))}
            graphics["removed_confirmed"] = [{"asset": key[0], "type": key[1], "entity_id": key[2]} for key in old_graphics if key not in new_graphics and key[0] not in new_asset_paths]
    return {"containers": containers, "packages": packages, "dependents": dependents,
            "semantic": semantic, "localization": localization, "graphics": graphics,
            "engine_outputs": {key: value for key, value in engine_results.items()}}


def _stage_report(db: sqlite3.Connection, run_id: str) -> dict[str, Any]:
    return {row["stage"]: {"status": row["status"], "attempt": row["attempt"],
                           "result": json.loads(row["result_json"]), "error": row["error"]}
            for row in db.execute("SELECT * FROM update_stage_runs WHERE run_id=? ORDER BY stage,attempt", (run_id,))}


def _prepare_run(db: sqlite3.Connection, detected: dict[str, Any], previous_id: str | None,
                 tool_fp: str, tool_hashes: dict[str, str], mode: str, force: bool) -> tuple[str, dict[str, Any]]:
    run_id = uuid.uuid4().hex
    tools = _tool_delta_for_update(db, detected["game"], detected["branch"], tool_fp, tool_hashes)
    plan = impact_plan(detected, tools)
    if force:
        plan["forced"] = True
        plan["no_op"] = False
        plan["domains"] = {name: "run" for name in plan["domains"]}
    db.execute("""INSERT INTO update_runs(run_id,game,branch,build_id,snapshot_id,previous_snapshot_id,
        source_fingerprint,tool_fingerprint,mode,status,detection_json,plan_json,started_at)
        VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)""",
        (run_id, detected["game"], detected["branch"], detected["build_id"], detected["snapshot_id"], previous_id,
         detected["source_fingerprint"], tool_fp, mode, "running",
         json.dumps(detected, ensure_ascii=False, separators=(",", ":")),
         json.dumps(plan, ensure_ascii=False, separators=(",", ":")), _iso_now()))
    db.commit()
    return run_id, plan


def _run_started_stages(db: sqlite3.Connection, run_id: str) -> dict[str, Any]:
    rows = db.execute("SELECT stage,status FROM update_stage_runs WHERE run_id=? ORDER BY attempt DESC", (run_id,)).fetchall()
    latest: dict[str, str] = {}
    for row in rows:
        latest.setdefault(str(row["stage"]), str(row["status"]))
    return latest


def _acquire_snapshot(config: dict[str, Any], config_path: Path, game: str) -> tuple[str, dict[str, Any]]:
    """Reuse an identical indexed snapshot without rewriting its SQLite asset rows."""
    detected = detect_current(game, config_path)
    if not detected["stable_during_detection"]:
        raise UpdateError("game, mapping, or build changed during update detection")
    if detected["snapshot_matches_existing"]:
        snapshot_id = str(detected["snapshot_id"])
        return snapshot_id, {"snapshot_id": snapshot_id,
                             "source_fingerprint": detected["source_fingerprint"],
                             "reused_file_hashes": detected["container_hashes_reused"],
                             "reused_package_index": True,
                             "container_bytes_read": detected["container_bytes_read"],
                             "snapshot_reused_without_reindex": True}
    result = phase2.create_snapshot(config, Path(config["phase2"]["databasePath"]).expanduser(), game)
    return str(result["snapshot_id"]), result


def _run_update(game: str, config_path: Path, force: bool = False,
                resume: bool = False) -> dict[str, Any]:
    started = time.monotonic()
    config = _load_config(config_path)
    budget_report = storage_budget.enforce_write_budget(config_path)
    db = _write_db(config)
    run_id = None
    try:
        if game == "grounded2":
            active = phase2.discover_steam_install(config)
            branch = active.branch
        else:
            branch = "local"
        prior_active = _lookup_snapshot(db, game, branch)
        snapshot_id, snapshot_result = _acquire_snapshot(config, config_path, game)
        snapshot = db.execute("SELECT * FROM snapshots WHERE snapshot_id=?", (snapshot_id,)).fetchone()
        if snapshot is None:
            raise UpdateError("snapshot creator returned an ID not present in SQLite")
        branch, build_id = str(snapshot["branch"]), str(snapshot["build_id"])
        previous = prior_active
        previous_id = str(previous["snapshot_id"]) if previous else None
        if previous_id == snapshot_id:
            previous_id = snapshot_id
        tool_fp, tool_hashes = _tools_fingerprint()
        if resume:
            pending = db.execute("""SELECT * FROM update_runs WHERE game=? AND branch=? AND status IN ('running','interrupted','partial')
                ORDER BY started_at DESC LIMIT 1""", (game, branch)).fetchone()
            if pending is None:
                raise UpdateError("no interrupted or incomplete update run is available to resume")
            if pending["snapshot_id"] != snapshot_id:
                db.execute("UPDATE update_runs SET status='blocked',error=?,completed_at=? WHERE run_id=?",
                           ("active installation identity changed; resume refused", _iso_now(), pending["run_id"]))
                db.commit()
                raise UpdateError("active branch/build/snapshot changed; the existing run was preserved and resume refused")
            run_id = str(pending["run_id"])
            plan = json.loads(pending["plan_json"])
        else:
            container_changes = _container_delta(db, previous_id, snapshot_id)
            package_changes = _package_delta(db, previous_id, snapshot_id)
            detected = {"game": game, "branch": branch, "build_id": build_id,
                        "previous_snapshot_id": previous_id,
                        "previous_build_id": str(previous["build_id"]) if previous else None,
                        "build_unchanged": bool(previous and str(previous["build_id"]) == build_id),
                        "mapping_unchanged": bool(previous and str(previous["mapping_sha256"]) == str(snapshot["mapping_sha256"])),
                        "container_changes": container_changes, "package_changes": package_changes}
            run_id, plan = _prepare_run(db, {
                **detected,
                "steam_build_id": build_id if game == "grounded2" else None,
                "engine": str(snapshot["engine"]), "mapping_sha256": str(snapshot["mapping_sha256"]),
                "source_fingerprint": str(snapshot["source_fingerprint"]), "snapshot_id": snapshot_id,
                "content_releases": json.loads(snapshot["content_releases"]),
                "container_changes": container_changes, "package_changes": package_changes,
                "container_count": int(db.execute("SELECT COUNT(*) FROM snapshot_files WHERE snapshot_id=?", (snapshot_id,)).fetchone()[0]),
                "container_bytes": int(db.execute("SELECT COALESCE(SUM(size),0) FROM snapshot_files WHERE snapshot_id=?", (snapshot_id,)).fetchone()[0]),
                "mapping_compatibility": json.loads(snapshot["mapping_validation"] or "{}")}, previous_id, tool_fp, tool_hashes,
                "forced" if force else "incremental", force)
            if plan.get("blocked"):
                db.execute("UPDATE update_runs SET status='blocked',error=?,completed_at=? WHERE run_id=?",
                           (plan.get("block_reason"), _iso_now(), run_id))
                db.commit()
                return {"status": "blocked", "game": game, "branch": branch, "build_id": build_id,
                        "snapshot_id": snapshot_id, "plan": plan}
        current_pending = _run_started_stages(db, run_id)
        stages: dict[str, Any] = {}

        def stage(name: str, action) -> None:
            nonlocal current_pending
            if current_pending.get(name) == "completed":
                row = db.execute("SELECT result_json FROM update_stage_runs WHERE run_id=? AND stage=? AND status='completed' ORDER BY attempt DESC LIMIT 1", (run_id, name)).fetchone()
                stages[name] = json.loads(row[0]) if row else {"status": "completed", "reused": True}
                return
            attempt = _start_stage(db, run_id, name)
            try:
                result = action()
                reported = str(result.get("status", "complete")).casefold()
                stage_status = "failed" if reported in {"failed", "blocked", "error"} else "partial" if reported in {"partial", "interrupted"} else "completed"
                _finish_stage(db, run_id, name, attempt, stage_status, result)
                stages[name] = result
            except KeyboardInterrupt:
                _finish_stage(db, run_id, name, attempt, "interrupted", {}, "KeyboardInterrupt")
                db.execute("UPDATE update_runs SET status='interrupted' WHERE run_id=?", (run_id,))
                db.commit()
                raise
            except Exception as exc:
                error = {"error_type": type(exc).__name__, "reason": str(exc)[:240]}
                _finish_stage(db, run_id, name, attempt, "failed", error, error["reason"])
                stages[name] = {"status": "failed", **error}

        if not plan["no_op"]:
            stage("data", lambda: _run_data(game, config_path))
            stage("localization", lambda: _run_localization(game))
            stage("graphics", lambda: _run_graphics(game, config, snapshot_id, config_path))
        else:
            for name in ("data", "localization", "graphics"):
                stages[name] = {"status": "reused", "reason": "same game fingerprint and current engine signatures"}

        # Re-snapshot after all readers: phase2 refuses mutable sources during each snapshot,
        # and this second identity check prevents mixing a game update into one candidate.
        if not plan["no_op"]:
            final_snapshot = detect_current(game, config_path)
            if not final_snapshot["stable_during_detection"] or final_snapshot["snapshot_id"] != snapshot_id:
                raise UpdateError("active game changed during extraction; candidate consolidation stopped")
        changes = _snapshot_changes(db, game, previous_id, snapshot_id, stages)
        archive_reconciliation = _archive_reconciliation(config, db)
        validation = {"status": "partial" if any(v.get("status") in {"failed", "partial", "blocked", "error"} for v in stages.values()) else "validated",
                      "editorial_data_preserved": True, "catalog_mutation": False,
                      "removals_require_complete_source_coverage": True,
                      "unresolved_is_not_removal": True,
                      "source_stability": "stable_during_detection; post_check_not_required_for_no_op" if plan["no_op"] else "verified_before_and_after_engine_runs",
                      "archive_reconciliation": archive_reconciliation}
        metrics = {"elapsed_ms": int((time.monotonic() - started) * 1000), "container_hashes_reused": int(snapshot_result.get("reused_file_hashes", snapshot_result.get("reused_hashes", 0))),
                   "package_index_reused": bool(snapshot_result.get("reused_package_index", snapshot_result.get("reused_index", False))),
                   "container_bytes_read": snapshot_result.get("container_bytes_read"),
                   "snapshot_reused_without_reindex": bool(snapshot_result.get("snapshot_reused_without_reindex", False)),
                   "storage_bytes": storage_budget.build_report(config_path)["used_bytes"]["allocated"]}
        package = {"schema": UPDATE_SCHEMA, "run_id": run_id,
                   "identity": {"game": game, "branch": branch, "build_id": build_id,
                                "steam_build_id": build_id if game == "grounded2" else None,
                                "snapshot_id": snapshot_id, "previous_snapshot_id": previous_id,
                                "engine": snapshot["engine"], "mapping_sha256": snapshot["mapping_sha256"],
                                "source_fingerprint": snapshot["source_fingerprint"],
                                "tool_fingerprint": tool_fp, "tool_hashes": tool_hashes,
                                "content_releases": json.loads(snapshot["content_releases"])},
                   "changes": changes, "domains": stages,
                   "plan": plan,
                   "pending_dependencies": _pending_summary(db, snapshot_id, stages),
                   "validation": validation, "metrics": metrics,
                   "editorial": {"included": False, "merge_policy": "additive staged data only; no production catalog writes"}}
        run_status = "no_change" if plan["no_op"] else ("partial" if validation["status"] == "partial" or any(v.get("status") in {"partial", "failed", "blocked", "error"} for v in stages.values()) else "complete")
        package["status"] = run_status
        if not plan["no_op"]:
            budget_report = storage_budget.enforce_write_budget(config_path)
        package["metrics"]["storage_bytes_before_staging"] = budget_report["used_bytes"]["allocated"]
        package["metrics"].pop("storage_bytes", None)
        package = _redact_local_paths(package)
        candidate_path, candidate_hash = _write_candidate(config, {"game": game, "branch": branch}, package, config_path)
        archive = _archive_candidate(config, Path(candidate_path), run_id, game, branch, candidate_hash)
        package["archive"] = {k: v for k, v in archive.items() if k in ("status", "path", "sha256", "bytes", "reason")}
        summary = _candidate_summary(package)
        db.execute("UPDATE update_runs SET status=?,summary_json=?,staging_path=?,archive_path=?,completed_at=? WHERE run_id=?",
                   (run_status if archive["status"] == "verified" else "pending_archive" if run_status != "partial" else "partial",
                    json.dumps(summary, ensure_ascii=False, separators=(",", ":")), candidate_path,
                    archive.get("path"), _iso_now(), run_id))
        db.commit()
        return summary
    except KeyboardInterrupt:
        if run_id:
            db.execute("UPDATE update_runs SET status='interrupted' WHERE run_id=?", (run_id,))
            db.commit()
        raise
    except Exception as exc:
        if run_id:
            db.execute("UPDATE update_runs SET status='partial',error=?,completed_at=? WHERE run_id=?", (str(exc)[:400], _iso_now(), run_id))
            db.commit()
        raise
    finally:
        db.close()


def _pending_summary(db: sqlite3.Connection, snapshot_id: str, stages: dict[str, Any]) -> dict[str, Any]:
    result = {"failed_stages": [], "grouped_causes": {}, "unresolved_graph_references": 0,
              "localization_unresolved": 0, "data_unknown_dependencies": 0}
    for stage, payload in stages.items():
        if payload.get("status") in {"failed", "partial"}:
            result["failed_stages"].append(stage)
    try:
        result["unresolved_graph_references"] = int(db.execute("SELECT COUNT(*) FROM graph_edges WHERE snapshot_id=? AND resolution IN ('unresolved','package_path_candidate','package_loaded_object_unverified')", (snapshot_id,)).fetchone()[0])
    except sqlite3.Error:
        pass
    try:
        result["localization_unresolved"] = int(db.execute("SELECT COUNT(*) FROM localization_texts WHERE snapshot_id=? AND resolution_status NOT IN ('resolved','resolved_same_as_source')", (snapshot_id,)).fetchone()[0])
    except sqlite3.Error:
        pass
    try:
        rows = db.execute("SELECT errors_json FROM data_engine_runs WHERE snapshot_id=?", (snapshot_id,)).fetchall()
        for row in rows:
            try:
                errors = json.loads(row[0] or "[]")
            except json.JSONDecodeError:
                errors = []
            for error in errors if isinstance(errors, list) else []:
                key = str(error.get("type") or error.get("reason") or error.get("error") or "unknown")
                result["grouped_causes"][key] = result["grouped_causes"].get(key, 0) + 1
    except sqlite3.Error:
        pass
    return result


def dry_run(game: str, config_path: Path = DEFAULT_CONFIG) -> dict[str, Any]:
    started = time.monotonic()
    config = _load_config(config_path)
    detected = detect_current(game, config_path)
    if not detected["stable_during_detection"]:
        raise UpdateError("game or build changed while its package containers were being fingerprinted")
    tool_fp, tool_hashes = _tools_fingerprint()
    db = _read_db(config)
    try:
        tool_delta = _tool_delta(db, game, detected["branch"], tool_fp, tool_hashes)
        plan = impact_plan(detected, tool_delta)
        snapshot_id = detected["snapshot_id"]
        if detected["snapshot_matches_existing"]:
            dependencies = _graph_dependents(db, snapshot_id,
                detected["package_changes"]["added"] + detected["package_changes"]["removed"])
            latest_id = detected["previous_snapshot_id"]
        else:
            dependencies = {"known_dependents": [], "graph_scanned_packages": 0,
                            "coverage": "unknown until the active package inventory is indexed"}
            latest_id = detected["previous_snapshot_id"]
        archive = _archive_reconciliation(config, db)
        budget = storage_budget.build_report(config_path)
        elapsed = int((time.monotonic() - started) * 1000)
        return {"status": "blocked" if plan.get("blocked") else "no_changes" if plan["no_op"] else "changes_detected",
                "dry_run": True,
                "build": {"previous": _snapshot_build(db, latest_id), "current": {
                    "branch": detected["branch"], "build_id": detected["build_id"],
                    "steam_build_id": detected["steam_build_id"], "internal_build": detected["internal_build"],
                    "engine": detected["engine"], "mapping": detected["mapping"],
                    "snapshot_id": detected["snapshot_id"]}},
                "plan": plan, "package_changes": detected["package_changes"],
                "dependencies": dependencies, "domains": plan["domains"],
                "validation": {"status": "stable" if detected["stable_during_detection"] else "unstable",
                               "mapping_compatibility": detected["mapping_compatibility"]},
                "archive_reconciliation": archive,
                "metrics": {"elapsed_ms": elapsed, "container_count": detected["container_count"],
                            "container_bytes": detected["container_bytes"],
                            "container_hashes_reused": detected["container_hashes_reused"],
                            "container_bytes_read": detected["container_bytes_read"],
                            "storage_bytes": budget["used_bytes"]["allocated"],
                            "files_written": 0, "exports_performed": 0}}
    finally:
        db.close()


def _snapshot_build(db: sqlite3.Connection, snapshot_id: str | None) -> dict[str, Any] | None:
    if not snapshot_id:
        return None
    row = db.execute("SELECT game,branch,build_id,engine,mapping_sha256,content_releases,snapshot_id FROM snapshots WHERE snapshot_id=?", (snapshot_id,)).fetchone()
    if not row:
        return None
    return {"game": row["game"], "branch": row["branch"], "build_id": row["build_id"],
            "engine": row["engine"], "mapping_sha256": row["mapping_sha256"],
            "internal_build": json.loads(row["content_releases"]), "snapshot_id": row["snapshot_id"]}


def _active_branch(game: str, config: dict[str, Any]) -> str:
    if game == "grounded2":
        return phase2.discover_steam_install(config).branch
    return "local"


def _latest_run(db: sqlite3.Connection, game: str, branch: str) -> sqlite3.Row | None:
    try:
        return db.execute("SELECT * FROM update_runs WHERE game=? AND branch=? ORDER BY started_at DESC LIMIT 1",
                          (game, branch)).fetchone()
    except sqlite3.OperationalError as exc:
        if "no such table" not in str(exc).casefold():
            raise
        return None


def status(game: str, config_path: Path = DEFAULT_CONFIG) -> dict[str, Any]:
    config = _load_config(config_path)
    detection = detect_current(game, config_path)
    db = _read_db(config)
    try:
        run = _latest_run(db, game, detection["branch"])
        baseline = _snapshot_build(db, detection["previous_snapshot_id"])
        if run and run["staging_path"] and Path(run["staging_path"]).is_file():
            candidate = json.loads(Path(run["staging_path"]).read_text(encoding="utf-8"))
            latest_changes = candidate.get("changes", {})
        else:
            latest_changes = None
        return {"game": game, "active": {"branch": detection["branch"], "build_id": detection["build_id"],
                "steam_build_id": detection["steam_build_id"], "engine": detection["engine"],
                "mapping": detection["mapping"], "snapshot_id": detection["snapshot_id"]},
                "last_update": {"status": run["status"], "run_id": run["run_id"], "started_at": run["started_at"],
                                "snapshot_id": run["snapshot_id"], "archive_present": bool(run["archive_path"])} if run else None,
                "previous_build": baseline, "snapshot_matches_existing": detection["snapshot_matches_existing"],
                "latest_changes": latest_changes,
                "coverage": _coverage(db, game, detection["previous_snapshot_id"])}
    finally:
        db.close()


def _coverage(db: sqlite3.Connection, game: str, snapshot_id: str | None) -> dict[str, Any]:
    if not snapshot_id:
        return {"data": {}, "localization": {}, "graphics": {}}
    result: dict[str, Any] = {"data": {}, "localization": {}, "graphics": {}}
    for table, label, query in (
        ("data_engine_baselines", "data", "SELECT category,coverage_status,COUNT(*) AS count FROM data_engine_baselines WHERE snapshot_id=? AND game=? GROUP BY category,coverage_status"),
        ("localization_texts", "localization", "SELECT requested_culture,resolution_status,COUNT(DISTINCT identity_sha256) AS count FROM localization_texts WHERE snapshot_id=? GROUP BY requested_culture,resolution_status"),
        ("graphics_assets", "graphics", "SELECT resource_type,validation_status,COUNT(*) AS count FROM graphics_assets WHERE snapshot_id=? GROUP BY resource_type,validation_status")):
        try:
            params = (snapshot_id, game) if label == "data" else (snapshot_id,)
            result[label] = [dict(row) for row in db.execute(query, params)]
        except sqlite3.Error:
            result[label] = []
    return result


def changes(game: str, config_path: Path = DEFAULT_CONFIG, limit: int = 50) -> dict[str, Any]:
    config = _load_config(config_path)
    branch = _active_branch(game, config)
    db = _read_db(config)
    try:
        run = _latest_run(db, game, branch)
        if not run or not run["staging_path"] or not Path(run["staging_path"]).is_file():
            return {"status": "no_staged_update", "game": game, "branch": branch}
        package = json.loads(Path(run["staging_path"]).read_text(encoding="utf-8"))
        content = package.get("changes", {})
        truncated = {}
        for key, value in content.items():
            if isinstance(value, list) and len(value) > limit:
                truncated[key] = {"count": len(value), "items": value[:limit], "truncated": True}
        return _redact_local_paths({"status": run["status"], "run_id": run["run_id"], "game": game,
                "build": package.get("identity"), "changes": content if not truncated else truncated,
                "plan": package.get("plan"), "domains": package.get("domains"), "validation": package.get("validation")})
    finally:
        db.close()


def unresolved(game: str, config_path: Path = DEFAULT_CONFIG, limit: int = 50) -> dict[str, Any]:
    config = _load_config(config_path)
    branch = _active_branch(game, config)
    db = _read_db(config)
    try:
        run = _latest_run(db, game, branch)
        if not run:
            return {"status": "no_update_run", "game": game, "branch": branch}
        package = json.loads(Path(run["staging_path"]).read_text(encoding="utf-8")) if run["staging_path"] and Path(run["staging_path"]).is_file() else {}
        pending = package.get("pending_dependencies", {})
        rows = db.execute("""SELECT source_package,target_path,target_object,field_path,relation,resolution
            FROM graph_edges WHERE snapshot_id=? AND resolution IN ('unresolved','package_path_candidate','package_loaded_object_unverified')
            ORDER BY source_package,target_path LIMIT ?""", (run["snapshot_id"], limit)).fetchall()
        return {"status": run["status"], "run_id": run["run_id"], "grouped": pending,
                "unresolved_reference_sample": [dict(row) for row in rows], "limit": limit,
                "truncated": int(pending.get("unresolved_graph_references", 0)) > len(rows)}
    finally:
        db.close()


def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    sub = parser.add_subparsers(dest="command", required=True)
    update_parser = sub.add_parser("update")
    update_parser.add_argument("game", choices=("grounded1", "grounded2"))
    modes = update_parser.add_mutually_exclusive_group()
    modes.add_argument("--dry-run", action="store_true")
    modes.add_argument("--resume", action="store_true")
    modes.add_argument("--force", action="store_true")
    for command_name in ("status", "changes", "unresolved"):
        item = sub.add_parser(command_name)
        item.add_argument("game", choices=("grounded1", "grounded2"))
        if command_name != "status":
            item.add_argument("--limit", type=int, default=50)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = _parser().parse_args(argv)
    try:
        if args.command == "update":
            result = dry_run(args.game, args.config) if args.dry_run else _run_update(args.game, args.config, force=args.force, resume=args.resume)
        elif args.command == "status":
            result = status(args.game, args.config)
        elif args.command == "changes":
            result = changes(args.game, args.config, args.limit)
        else:
            result = unresolved(args.game, args.config, args.limit)
        print(json.dumps(result, ensure_ascii=False, separators=(",", ":")))
        return 0
    except (OSError, RuntimeError, ValueError, sqlite3.Error, phase2.Phase2Error, UpdateError) as exc:
        print(json.dumps({"status": "blocked", "error_type": type(exc).__name__, "reason": str(exc)[:300]}, ensure_ascii=False, separators=(",", ":")), file=__import__("sys").stderr)
        return 3


if __name__ == "__main__":
    raise SystemExit(main())
