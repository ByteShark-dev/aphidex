#!/usr/bin/env python3
"""Bounded, local semantic extraction using CUE4Parse and v1 normalizers."""
from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import importlib
import json
import os
import re
import sqlite3
import subprocess
import sys
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Protocol

import phase2
from shared_extraction_core import canonical_json, digest_json, staging_envelope

ROOT = Path(__file__).resolve().parents[2]
REGISTRY_PATH = Path(__file__).with_name("game_knowledge_registry.json")
REGISTRY_VERSION = "1.2.0"
DATA_SCHEMA = "aphidex-data-engine-v1"
NORMALIZER_VERSION = "5.1.1"
MAINE_ADAPTER_VERSION = "maine-table-evidence-1"
SEED_PACKAGES = (
    "/Game/Blueprints/DataTables/Table_Bestiary",
    "/Game/Blueprints/DataTables/Table_CharacterData",
    "/Game/Blueprints/Items/Table_AllItems",
)
MAX_ENTITIES = 500
MAX_DEPENDENCIES = 1800
MAX_PROVIDER_BATCH = 250
MAX_DEPENDENCY_ROUNDS = 7
UNREAL_REFERENCE = re.compile(r"(/Game/[A-Za-z0-9_./-]+)")


def load_registry() -> dict[str, Any]:
    registry = json.loads(REGISTRY_PATH.read_text(encoding="utf-8"))
    if registry.get("schema") != "aphidex-game-knowledge-registry-v1":
        raise RuntimeError("Unsupported Game Knowledge Registry schema.")
    return registry


def load_context(game: str, config_path: Path | None = None) -> tuple[dict[str, Any], dict[str, Any], sqlite3.Connection, sqlite3.Row]:
    config_path = config_path or ROOT / "docs/extractor-v2/device.local.json"
    config = json.loads(config_path.read_text(encoding="utf-8"))
    db_value = config.get("phase2", {}).get("databasePath")
    if not db_value:
        raise RuntimeError("The ignored local device configuration has no snapshot database.")
    db = phase2.init_db(Path(db_value).expanduser())
    profile, snapshot = phase2._active_reader_profile(config, db, game)
    db.row_factory = sqlite3.Row
    return config, profile, db, snapshot


def snapshot_public(snapshot: sqlite3.Row) -> dict[str, Any]:
    return {
        "id": snapshot["snapshot_id"],
        "game": snapshot["game"],
        "branch": snapshot["branch"],
        "build_id": snapshot["build_id"],
        "engine": snapshot["engine"],
        "mapping_sha256": snapshot["mapping_sha256"],
        "source_fingerprint": snapshot["source_fingerprint"],
    }


def _source_stat_signature(config: dict[str, Any], game: str) -> str:
    profile_name = "g1" if game == "grounded1" else "g2"
    reader = config.get("readerProfiles", {}).get(profile_name, {})
    paths = config.get("paths", {})
    install = Path(str(paths.get(reader.get("installationPathKey", ""), ""))).expanduser()
    archive = install / str(reader.get("archiveRelativePath", ""))
    mapping = Path(str(reader.get("mappingPath", ""))).expanduser()
    files = []
    for path in sorted(archive.iterdir(), key=lambda item: item.name.casefold()):
        if not path.is_file() or path.suffix.casefold() not in phase2.ARCHIVE_EXTENSIONS:
            continue
        stat = path.stat()
        files.append((path.name, stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns, getattr(stat, "st_ino", 0)))
    mapping_stat = mapping.stat()
    signature: dict[str, Any] = {"containers": files, "mapping": (mapping_stat.st_size, mapping_stat.st_mtime_ns, mapping_stat.st_ctime_ns)}
    if game == "grounded2":
        # The configured install is steamapps/common/<game>; appmanifest lives
        # at the containing Steam library root, resolved by the existing detector.
        manifest = phase2.discover_steam_install(config).library / "steamapps" / f"appmanifest_{phase2.APP_ID_GROUNDED_2}.acf"
        stat = manifest.stat()
        signature["steam_manifest"] = (stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns)
    return digest_json(signature)


class AssetProvider(Protocol):
    name: str
    content_root: Path

    def package_file(self, package: str) -> Path: ...

    def ensure_packages(self, packages: set[str]) -> dict[str, Any]: ...


def _casefold_path(path: Path) -> Path:
    if path.exists():
        return path
    current = Path(path.anchor) if path.is_absolute() else Path()
    parts = path.parts[1:] if path.is_absolute() else path.parts
    for part in parts:
        if not current.is_dir():
            return path
        try:
            match = next((entry for entry in current.iterdir() if entry.name.casefold() == part.casefold()), None)
        except OSError:
            return path
        if match is None:
            return path
        current = match
    return current


class FModelProvider:
    """Read-only compatibility provider for historical FModel exports."""

    name = "fmodel_historical"

    def __init__(self, export_root: Path):
        candidates = (export_root, export_root / "Content", export_root / "Augusta" / "Content")
        self.content_root = next((path.resolve() for path in candidates if (path / "Blueprints").is_dir()), export_root.resolve())

    def package_file(self, package: str) -> Path:
        relative = Path(package.removeprefix("/Game/") + ".json")
        return _casefold_path(self.content_root / relative)

    def ensure_packages(self, packages: set[str]) -> dict[str, Any]:
        found = sum(self.package_file(package).is_file() for package in packages)
        missing = len(packages) - found
        return {"requested": len(packages), "exported": 0, "reused": found, "failed": missing, "bytes": 0, "errors": []}


class Cue4ParseProvider:
    """Batched direct reader with a snapshot-scoped local materialization cache."""

    name = "cue4parse"

    def __init__(self, config: dict[str, Any], game: str, snapshot: sqlite3.Row, source_signature: str):
        profile_name = "g1" if game == "grounded1" else "g2"
        local_profile = config.get("readerProfiles", {}).get(profile_name, {})
        self.scratch = Path(str(local_profile.get("scratchRoot", ""))).expanduser().resolve()
        if not self.scratch.is_dir():
            raise RuntimeError("The configured reader scratch directory is unavailable.")
        # Isolate materialized packages when container metadata changes even if
        # Steam's build ID or the mapping snapshot ID has not changed.
        self.cache_root = self.scratch / "data-engine" / f"{snapshot['snapshot_id']}-{source_signature[:16]}" / "cue4parse"
        self.cache_root.mkdir(parents=True, exist_ok=True, mode=0o700)
        os.chmod(self.cache_root, 0o700)
        self.content_root = self.cache_root / "Content"
        self.profile_name = profile_name
        self.config = config
        self.packages_written: set[str] = set()
        self.packages_reused: set[str] = set()
        self.bytes_written = 0
        self.bytes_reused = 0
        self.batch_metrics: list[dict[str, int]] = []

    def package_file(self, package: str) -> Path:
        return self.content_root / Path(package.removeprefix("/Game/") + ".json")

    def ensure_packages(self, packages: set[str]) -> dict[str, Any]:
        missing: set[str] = set()
        corrupt: list[str] = []
        for package in packages:
            path = self.package_file(package)
            if not path.is_file():
                missing.add(package)
                continue
            try:
                if not isinstance(json.loads(path.read_text(encoding="utf-8-sig")), list):
                    corrupt.append(package)
                elif package not in self.packages_written and package not in self.packages_reused:
                    self.packages_reused.add(package)
                    self.bytes_reused += path.stat().st_size
            except (OSError, json.JSONDecodeError):
                corrupt.append(package)
        if corrupt:
            return {"requested": len(packages), "exported": 0, "reused": len(packages) - len(missing) - len(corrupt), "failed": len(corrupt), "bytes": 0, "errors": [{"package": package, "reason": "cached_json_invalid_preserved"} for package in corrupt]}
        reused = len(packages) - len(missing)
        if not missing:
            return {"requested": len(packages), "exported": 0, "reused": reused, "failed": 0, "bytes": 0, "errors": []}
        if len(missing) > 250:
            return {"requested": len(packages), "exported": 0, "reused": reused, "failed": len(missing), "bytes": 0, "errors": [{"reason": "batch_package_limit_exceeded"}]}

        tool_path = Path(str(self.config.get("paths", {}).get("dotnetSdk", ""))).expanduser()
        dotnet = tool_path / "dotnet" if tool_path.is_dir() else tool_path
        cli = ROOT / "tool/game-reader-poc/bin/Debug/net10.0/GameReaderPoc.dll"
        if not dotnet.is_file() or not cli.is_file():
            return {"requested": len(packages), "exported": 0, "reused": reused, "failed": len(missing), "bytes": 0, "errors": [{"reason": "dotnet_or_reader_cli_unavailable"}]}

        batch_dir = self.scratch / "data-engine-tmp" / uuid.uuid4().hex
        batch_dir.mkdir(parents=True, mode=0o700)
        os.chmod(batch_dir, 0o700)
        list_path = batch_dir / "packages.txt"
        list_path.write_text("\n".join(sorted(missing)) + "\n", encoding="utf-8")
        os.chmod(list_path, 0o600)
        try:
            out_rel = self.cache_root.relative_to(self.scratch)
            list_rel = list_path.relative_to(self.scratch)
            proc = subprocess.run(
                [str(dotnet), str(cli), "export-batch", "--profile", self.profile_name, "--assets-file", list_rel.as_posix(), "--out-dir", out_rel.as_posix(), "--limit", "250"],
                capture_output=True, text=True, timeout=900, cwd=ROOT,
            )
            try:
                result = json.loads(proc.stdout)
            except json.JSONDecodeError:
                return {"requested": len(packages), "exported": 0, "reused": reused, "failed": len(missing), "bytes": 0, "errors": [{"reason": "reader_returned_invalid_batch_manifest", "exit_code": proc.returncode}]}
            failures = [item for item in result.get("packages", []) if item.get("status") == "failed"]
            exported = result.get("exported", 0)
            newly_exported = [item for item in result.get("packages", []) if item.get("status") == "exported"]
            reused_rows = [item for item in result.get("packages", []) if item.get("status") == "reused"]
            self.packages_written.update(item["package"] for item in newly_exported)
            for item in reused_rows:
                if item["package"] not in self.packages_written and item["package"] not in self.packages_reused:
                    self.packages_reused.add(item["package"])
                    self.bytes_reused += int(item.get("bytes", 0))
            written_bytes = sum(int(item.get("bytes", 0)) for item in newly_exported)
            self.bytes_written += written_bytes
            self.batch_metrics.append({"requested": len(missing), "exported": exported, "reused": len(reused_rows), "failed": len(failures), "bytes": written_bytes})
            return {"requested": len(packages), "exported": exported, "reused": reused + result.get("reused", 0), "failed": len(failures), "bytes": written_bytes, "errors": failures}
        except (OSError, subprocess.TimeoutExpired) as exc:
            return {"requested": len(packages), "exported": 0, "reused": reused, "failed": len(missing), "bytes": 0, "errors": [{"reason": type(exc).__name__}]}
        finally:
            for path in sorted(batch_dir.rglob("*"), reverse=True):
                if path.is_file():
                    path.unlink()
                elif path.is_dir():
                    path.rmdir()
            batch_dir.rmdir()


def _load_v1_core(config: dict[str, Any]):
    source = Path(str(config.get("paths", {}).get("extractorV1", ""))).expanduser()
    module_dir = source / "modules/phase1/modules/core"
    if not (module_dir / "extract_g2_v5_1_1.py").is_file():
        raise RuntimeError("The audited v1 G2 core normalizer is unavailable at its configured local path.")
    if str(module_dir) not in sys.path:
        sys.path.insert(0, str(module_dir))
    return importlib.import_module("extract_g2_v5_1_1")


def _normalizer_fingerprint(config: dict[str, Any]) -> str:
    core_dir = Path(str(config.get("paths", {}).get("extractorV1", ""))).expanduser() / "modules/phase1/modules/core"
    digest = hashlib.sha256()
    for path, name in (
        (core_dir / "extract_g2_v5_1_1.py", "v1/extract_g2_v5_1_1.py"),
        (core_dir / "combat_domains_v5_1_1.py", "v1/combat_domains_v5_1_1.py"),
        (Path(__file__), "v2/data_engine.py"),
        (Path(__file__).with_name("shared_extraction_core.py"), "v2/shared_extraction_core.py"),
        (REGISTRY_PATH, "v2/game_knowledge_registry.json"),
    ):
        if not path.is_file():
            raise RuntimeError(f"A required semantic extraction source is missing: {name}")
        digest.update(name.encode())
        digest.update(path.read_bytes())
    return f"{NORMALIZER_VERSION}+{digest.hexdigest()[:16]}"


def _maine_adapter_fingerprint() -> str:
    digest = hashlib.sha256()
    for path, name in ((Path(__file__), "v2/data_engine.py"), (Path(__file__).with_name("shared_extraction_core.py"), "v2/shared_extraction_core.py"), (REGISTRY_PATH, "v2/game_knowledge_registry.json")):
        digest.update(name.encode())
        digest.update(path.read_bytes())
    return f"{MAINE_ADAPTER_VERSION}+{digest.hexdigest()[:16]}"


def _invalidate_missing_caches(extractor: Any) -> None:
    index = extractor.index
    index.table_cache = {key: value for key, value in index.table_cache.items() if value is not None}
    index.blueprint_cache = {key: value for key, value in index.blueprint_cache.items() if value is not None}
    index.asset_object_cache = {key: value for key, value in index.asset_object_cache.items() if value is not None}
    index.asset_objects_cache = {key: value for key, value in index.asset_objects_cache.items() if value is not None}
    index.asset_name_cache.clear()
    index.casefold_path_cache.clear()
    index.global_row_index.clear()
    index.global_table_index_built = False
    index.lite_by_character.clear()
    index.lite_index_built = False
    index.last_asset_resolution = None


def _entity_candidates(extractor: Any, entity_id: str) -> list[tuple[str, str | None, dict[str, Any] | None]]:
    if entity_id in extractor.bestiary_rows:
        row = extractor.bestiary_rows[entity_id]
        candidates = extractor._resolve_characters_from_bestiary(entity_id, row)
        primary = extractor._select_primary_character(candidates)
        if not primary:
            return []
        return [(str(primary.get("characterRow")), entity_id, row)]
    if entity_id in extractor.character_rows:
        return [(entity_id, None, None)]
    return []


def _next_dependency_batch(unresolved: set[str], requested_count: int) -> set[str]:
    room = max(0, MAX_DEPENDENCIES - requested_count)
    return set(sorted(unresolved)[:min(room, MAX_PROVIDER_BATCH)])


def _record_references(value: Any) -> set[str]:
    text = json.dumps(value, ensure_ascii=False, separators=(",", ":"))
    packages = set()
    for match in UNREAL_REFERENCE.findall(text):
        package = match.split(".", 1)[0].rstrip("/")
        if package.startswith("/Game/"):
            packages.add(package)
    return packages


def _normalizer_outputs(config: dict[str, Any], provider: AssetProvider, entity_ids: list[str], provider_errors: list[dict[str, Any]]) -> tuple[list[dict[str, Any]], set[str], list[str]]:
    core = _load_v1_core(config)
    results: list[dict[str, Any]] = []
    requested_packages = set(SEED_PACKAGES)
    failed_packages: set[str] = set()
    extractor = None
    for round_number in range(MAX_DEPENDENCY_ROUNDS + 1):
        report = provider.ensure_packages(requested_packages)
        provider_errors.extend(report.get("errors", []))
        failed_packages.update(item.get("package") for item in report.get("errors", []) if item.get("package"))
        if extractor is None:
            extractor = core.G2Extractor(provider.content_root if isinstance(provider, FModelProvider) else provider.cache_root, core.Logger(quiet=True))
        elif not isinstance(provider, FModelProvider):
            _invalidate_missing_caches(extractor)
        results = []
        references: set[str] = set()
        for entity_id in entity_ids:
            candidates = _entity_candidates(extractor, entity_id)
            if not candidates:
                results.append({"requested_id": entity_id, "status": "failed", "reason": "entity_or_primary_character_not_found"})
                continue
            character_row, bestiary_hint, bestiary = candidates[0]
            record = extractor.extract_character(character_row, bestiary_hint, bestiary)
            results.append({"requested_id": entity_id, "status": "partial", "data": record})
            references.update(_record_references({
                "record": record,
                "character_row": extractor.character_rows.get(character_row),
                "bestiary_row": bestiary,
            }))
        if isinstance(provider, FModelProvider):
            break
        materialized = {package for package in requested_packages if provider.package_file(package).is_file()}
        unresolved = references - materialized - failed_packages
        unresolved = {package for package in unresolved if package not in requested_packages}
        if not unresolved or round_number == MAX_DEPENDENCY_ROUNDS:
            unresolved_all = unresolved
            break
        to_fetch = _next_dependency_batch(unresolved, len(requested_packages))
        if not to_fetch:
            unresolved_all = unresolved
            break
        requested_packages.update(to_fetch)
    return results, requested_packages, sorted(unresolved_all)


def discover_creature_ids(game: str, config_path: Path | None = None) -> dict[str, Any]:
    """Discover technical creature keys from the active game's own tables."""
    config, profile, db, snapshot = load_context(game, config_path)
    try:
        source_signature = _source_stat_signature(profile, game)
        provider = Cue4ParseProvider(config, game, snapshot, source_signature)
        tables = {SEED_PACKAGES[0], SEED_PACKAGES[1]}
        if game == "grounded2":
            tables.add(SEED_PACKAGES[2])
        report = provider.ensure_packages(tables)
        discovered: set[str] = set()
        table_counts: dict[str, int] = {}
        for package in sorted(tables):
            path = provider.package_file(package)
            if not path.is_file():
                table_counts[package.rsplit("/", 1)[-1]] = 0
                continue
            exports = json.loads(path.read_text(encoding="utf-8-sig"))
            table = next((item for item in exports if item.get("Class") == "UScriptClass'DataTable'"), None)
            rows = table.get("Rows", {}) if isinstance(table, dict) else {}
            names = list(rows) if isinstance(rows, dict) else [str(row.get("Name") or row.get("Key")) for row in rows if isinstance(row, dict)]
            table_counts[package.rsplit("/", 1)[-1]] = len(names)
            if package.endswith("Table_Bestiary"):
                discovered.update(_creature_ids_from_bestiary(rows))
        if game == "grounded1":
            # Maine has no v1 semantic resolver. Keep its own Bestiary identities
            # for direct source-record extraction; do not apply Augusta rules.
            ids = sorted(discovered, key=str.casefold)
        else:
            ids = sorted(discovered, key=str.casefold)
        return {"game": game, "snapshot": snapshot_public(snapshot), "entity_type": "creature", "ids": ids, "count": len(ids), "table_rows": table_counts, "package_metrics": report}
    finally:
        db.close()


def _creature_ids_from_bestiary(rows: Any) -> set[str]:
    if isinstance(rows, dict):
        items = rows.items()
    elif isinstance(rows, list):
        items = ((str(row.get("Name") or row.get("Key") or ""), row) for row in rows if isinstance(row, dict))
    else:
        return set()
    result = set()
    for name, value in items:
        creature = value.get("Creature") if isinstance(value, dict) else None
        asset_path = creature.get("AssetPathName") if isinstance(creature, dict) else None
        if name and isinstance(asset_path, str) and asset_path.startswith("/Game/"):
            result.add(str(name))
    return result


def _maine_table_outputs(provider: AssetProvider, entity_ids: list[str]) -> tuple[list[dict[str, Any]], set[str], list[str]]:
    """Capture direct Maine table evidence without assigning Augusta semantics."""
    requested = {SEED_PACKAGES[0], SEED_PACKAGES[1]}
    errors = provider.ensure_packages(requested).get("errors", [])
    by_package: dict[str, dict[str, Any]] = {}
    for package in requested:
        path = provider.package_file(package)
        if path.is_file():
            exports = json.loads(path.read_text(encoding="utf-8-sig"))
            table = next((item for item in exports if item.get("Class") == "UScriptClass'DataTable'"), None)
            rows = table.get("Rows", {}) if isinstance(table, dict) else {}
            by_package[package] = rows if isinstance(rows, dict) else {}
        else:
            by_package[package] = {}
    bestiary = by_package.get(SEED_PACKAGES[0], {})
    character = by_package.get(SEED_PACKAGES[1], {})
    output = []
    for entity_id in entity_ids:
        bestiary_row = bestiary.get(entity_id)
        char_row = character.get(entity_id)
        if bestiary_row is None and char_row is None:
            output.append({"requested_id": entity_id, "status": "failed", "reason": "entity_row_not_found_in_maine_tables"})
            continue
        record = {"id": entity_id}
        if bestiary_row is not None:
            record["bestiaryRow"] = entity_id
            record["maineBestiarySource"] = bestiary_row
        if char_row is not None:
            record["characterRow"] = entity_id
            record["maineCharacterDataSource"] = char_row
        output.append({"requested_id": entity_id, "status": "partial", "data": record})
    return output, requested, []


def _status_counts(value: Any, counts: dict[str, int]) -> None:
    if isinstance(value, dict):
        if isinstance(value.get("status"), str):
            status = value["status"]
            counts[status] = counts.get(status, 0) + 1
        for child in value.values():
            _status_counts(child, counts)
    elif isinstance(value, list):
        for child in value:
            _status_counts(child, counts)


def _field_provenance(record: dict[str, Any], registry: dict[str, Any]) -> dict[str, Any]:
    fields = sorted(set(registry.get("fieldGroups", {}).get("identity", []) + registry.get("fieldGroups", {}).get("combat", [])))
    result = {}
    direct_fields = {"id", "bestiaryRow", "characterRow", "blueprint"}
    source_provenance = record.get("provenance", {}) if isinstance(record.get("provenance"), dict) else {}
    for field in fields:
        value = record.get(field)
        if value is None or value == [] or value == {}:
            result[field] = {"kind": "unknown", "status": "unresolved", "reason": "the v1 normalizer did not produce a value; unknown is not coerced to zero"}
        elif field in direct_fields:
            result[field] = {"kind": "direct_from_game", "status": "present", "rule": "selected Unreal row/property"}
        elif field == "stats" and isinstance(value, dict):
            inputs = {}
            for name, child in value.items():
                source = source_provenance.get(name)
                if child is None:
                    inputs[name] = {"kind": "unknown", "status": "unresolved"}
                elif isinstance(source, str) and source:
                    inputs[name] = {"kind": "direct_from_game", "status": "present", "source": source}
                else:
                    inputs[name] = {"kind": "derived_deterministically", "status": "present", "rule": "v1:G2Extractor"}
            result[field] = {"kind": "derived_deterministically", "status": "present", "rule": "v1:G2Extractor.extract_character", "fields": inputs}
        else:
            result[field] = {"kind": "derived_deterministically", "status": "present", "rule": "v1:G2Extractor.extract_character"}
    return result


def _create_engine_tables(db: sqlite3.Connection) -> None:
    db.executescript("""
        CREATE TABLE IF NOT EXISTS data_engine_baselines (
            snapshot_id TEXT NOT NULL, game TEXT NOT NULL, entity_id TEXT NOT NULL,
            category TEXT NOT NULL, registry_version TEXT NOT NULL, normalizer_version TEXT NOT NULL,
            semantic_sha256 TEXT NOT NULL, coverage_status TEXT NOT NULL, record_json TEXT NOT NULL,
            provenance_json TEXT NOT NULL, created_at TEXT NOT NULL,
            PRIMARY KEY(snapshot_id, game, entity_id, category, registry_version, normalizer_version)
        );
        CREATE TABLE IF NOT EXISTS data_engine_runs (
            run_id TEXT PRIMARY KEY, snapshot_id TEXT NOT NULL, game TEXT NOT NULL,
            provider TEXT NOT NULL, status TEXT NOT NULL, elapsed_ms INTEGER NOT NULL,
            entities_processed INTEGER NOT NULL, packages_requested INTEGER NOT NULL,
            packages_exported INTEGER NOT NULL, packages_reused INTEGER NOT NULL,
            materialized_bytes INTEGER NOT NULL, output_bytes INTEGER NOT NULL,
            registry_sha256 TEXT NOT NULL, error_json TEXT NOT NULL, created_at TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS data_engine_baselines_latest ON data_engine_baselines(game,snapshot_id,category,entity_id);
    """)
    db.commit()


def _upsert_baseline(db: sqlite3.Connection, values: tuple[Any, ...]) -> None:
    db.execute(
        """INSERT INTO data_engine_baselines VALUES(?,?,?,?,?,?,?,?,?,?,?)
           ON CONFLICT(snapshot_id,game,entity_id,category,registry_version,normalizer_version)
           DO UPDATE SET semantic_sha256=excluded.semantic_sha256,
                         coverage_status=excluded.coverage_status,
                         record_json=excluded.record_json,
                         provenance_json=excluded.provenance_json,
                         created_at=excluded.created_at
           WHERE data_engine_baselines.coverage_status<>'verified_sample'
              OR excluded.coverage_status='verified_sample'""",
        values,
    )


def _entity_summary(entities: list[dict[str, Any]], discovered: int) -> dict[str, Any]:
    statuses = Counter(str(entity.get("status", "unknown")) for entity in entities)
    unresolved = Counter()
    recovered = Counter()
    failures = Counter()
    for entity in entities:
        if entity.get("status") == "failed":
            failures[str(entity.get("reason", "normalizer_failed"))] += 1
        for field, provenance in entity.get("fieldProvenance", {}).items():
            if provenance.get("status") == "present":
                recovered[field] += 1
            else:
                unresolved[field] += 1
    return {
        "entities_discovered": discovered,
        "entities_processed": len(entities) - statuses.get("failed", 0),
        "complete": statuses.get("verified_sample", 0),
        "partial": statuses.get("partial", 0),
        "failed": statuses.get("failed", 0),
        "failure_reasons": dict(sorted(failures.items())),
        "fields_recovered": dict(sorted(recovered.items())),
        "unresolved_fields": dict(sorted(unresolved.items())),
    }


def _cached_records(db: sqlite3.Connection, snapshot_id: str, game: str, ids: list[str], normalizer_version: str) -> list[dict[str, Any]]:
    rows = []
    for entity_id in ids:
        row = db.execute("SELECT record_json FROM data_engine_baselines WHERE snapshot_id=? AND game=? AND entity_id=? AND category='creature' AND registry_version=? AND normalizer_version=?", (snapshot_id, game, entity_id, REGISTRY_VERSION, normalizer_version)).fetchone()
        if row is None:
            return []
        rows.append(json.loads(row[0]))
    return rows


def _write_detail(config: dict[str, Any], relative: str, result: dict[str, Any]) -> None:
    profile_name = "g1" if result["game"] == "grounded1" else "g2"
    scratch = Path(str(config["readerProfiles"][profile_name]["scratchRoot"])).expanduser().resolve()
    path = Path(relative)
    if path.is_absolute():
        raise RuntimeError("Detailed output path must be relative to the configured scratch directory.")
    target = (scratch / path).resolve()
    if not target.is_relative_to(scratch) or target == scratch:
        raise RuntimeError("Detailed output must remain under local scratch.")
    target.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(target.parent, 0o700)
    with target.open("x", encoding="utf-8") as stream:
        stream.write(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    os.chmod(target, 0o600)


def extract(game: str, entity_ids: list[str], *, provider_name: str = "cue4parse", force: bool = False, detail_path: str | None = None, config_path: Path | None = None) -> dict[str, Any]:
    started = time.perf_counter()
    registry = load_registry()
    registry_hash = hashlib.sha256(REGISTRY_PATH.read_bytes()).hexdigest()
    normalizer_version = NORMALIZER_VERSION
    if game not in ("grounded1", "grounded2"):
        raise ValueError("game must be grounded1 or grounded2")
    if not entity_ids or len(entity_ids) > MAX_ENTITIES:
        raise ValueError(f"Select between 1 and {MAX_ENTITIES} entities.")
    config, active_profile, db, snapshot = load_context(game, config_path)
    try:
        _create_engine_tables(db)
        snap = snapshot_public(snapshot)
        game_registry = registry["games"][game]
        creature_rule = game_registry.get("categories", {}).get("creature", {})
        if game == "grounded2" and not game_registry.get("normalizer"):
            return {"schema": DATA_SCHEMA, "game": game, "snapshot": {"id": snap["id"], "branch": snap["branch"], "build_id": snap["build_id"], "engine": snap["engine"]}, "status": "blocked", "reason": "Grounded 2 semantic normalizer is not registered.", "registry_status": creature_rule.get("status", "unknown"), "entities": []}
        if provider_name not in ("cue4parse", "fmodel"):
            raise ValueError("provider must be cue4parse or fmodel")
        normalizer_version = _normalizer_fingerprint(config) if game == "grounded2" else _maine_adapter_fingerprint()
        source_signature_before = _source_stat_signature(active_profile, game) if provider_name == "cue4parse" else None
        if provider_name == "cue4parse" and not force:
            cached = _cached_records(db, snap["id"], game, entity_ids, normalizer_version)
            if cached and all(item.get("source", {}).get("sourceStatSignature") == source_signature_before for item in cached):
                cached_output = {"schema": DATA_SCHEMA, "game": game, "snapshot": {"id": snap["id"], "branch": snap["branch"], "build_id": snap["build_id"]}, "provider": "cue4parse", "status": "partial" if any(item["status"] != "verified_sample" for item in cached) else "verified_sample", "cache_hit": True, "entities": cached}
                cached_summary = _entity_summary([{"status": item["status"], "reason": item.get("reason"), "fieldProvenance": item.get("fieldProvenance", {})} for item in cached], len(entity_ids))
                if detail_path:
                    _write_detail(config, detail_path, cached_output)
                return {"schema": DATA_SCHEMA, "game": game, "snapshot": cached_output["snapshot"], "provider": "cue4parse", "status": cached_output["status"], "cache_hit": True, "summary": cached_summary, "entities": [{"id": item["entityId"], "status": item["status"], "reason": item.get("reason"), "semantic_sha256": item["semanticSha256"], "fields": {key: value["status"] for key, value in item.get("fieldProvenance", {}).items()}} for item in cached]}
        if provider_name == "cue4parse":
            provider: AssetProvider = Cue4ParseProvider(config, game, snapshot, source_signature_before or "")
        else:
            export_root = Path(str(config.get("paths", {}).get("fmodelExportsG2", ""))).expanduser()
            provider = FModelProvider(export_root)
        provider_errors: list[dict[str, Any]] = []
        normalizer_started = time.perf_counter()
        if game == "grounded1":
            raw_results, packages, unresolved_packages = _maine_table_outputs(provider, entity_ids)
        else:
            raw_results, packages, unresolved_packages = _normalizer_outputs(config, provider, entity_ids, provider_errors)
        normalizer_ms = int((time.perf_counter() - normalizer_started) * 1000)
        if provider_name == "cue4parse":
            _, active_profile_after, check_db, snapshot_after = load_context(game, config_path)
            check_db.close()
            source_signature_after = _source_stat_signature(active_profile_after, game)
            if snapshot_after["snapshot_id"] != snap["id"] or source_signature_after != source_signature_before:
                for package in getattr(provider, "packages_written", set()):
                    provider.package_file(package).unlink(missing_ok=True)
                raise RuntimeError("The installed game or mapping changed during extraction; the mixed-source result was not stored.")
        entities = []
        for item in raw_results:
            record = item.get("data")
            if not isinstance(record, dict):
                reason = item.get("reason", "normalizer_failed")
                failed = {"entityId": item["requested_id"], "category": "creature", "status": "failed", "reason": reason, "fieldProvenance": {}, "availability": {"status": "unknown", "reason": "technical extraction failure does not establish in-game availability"}, "source": {"provider": provider.name, "snapshotId": snap["id"], "sourceStatSignature": source_signature_before, "packages": []}}
                failed["semanticSha256"] = digest_json({"id": item["requested_id"], "status": "failed", "reason": reason, "snapshot": snap["id"], "normalizer": normalizer_version})
                entities.append(failed)
                if provider_name == "cue4parse":
                    _upsert_baseline(db, (snap["id"], game, item["requested_id"], "creature", REGISTRY_VERSION, normalizer_version, failed["semanticSha256"], "failed", canonical_json(failed), "{}", datetime.now(timezone.utc).isoformat(timespec="seconds")))
                continue
            field_provenance = _field_provenance(record, registry)
            status_counts: dict[str, int] = {}
            _status_counts(record, status_counts)
            unknown_fields = sorted(key for key, value in field_provenance.items() if value["status"] != "present")
            coverage_status = "partial" if unknown_fields or provider_errors or unresolved_packages else "verified_sample"
            entity = staging_envelope(item["requested_id"], record, field_provenance)
            entity.update({
                "category": "creature",
                "status": coverage_status,
                "availability": {"status": "present_in_files", "runtime_status": "unknown", "evidence": "referenced_by_active_bestiary_or_character_data", "reason": "file presence does not establish survival, conditional, or Playgrounds availability"},
                "source": {"provider": provider.name, "snapshotId": snap["id"], "sourceStatSignature": source_signature_before, "packages": sorted(packages), "unknownPackages": unresolved_packages, "dependencyErrors": provider_errors},
                "statusCounts": status_counts,
            })
            semantic_hash = digest_json({"data": record, "fieldProvenance": field_provenance, "snapshot": snap["id"], "registry": registry_hash, "normalizer": normalizer_version})
            entity["semanticSha256"] = semantic_hash
            entities.append(entity)
            if provider_name == "cue4parse":
                _upsert_baseline(db, (snap["id"], game, item["requested_id"], "creature", REGISTRY_VERSION, normalizer_version, semantic_hash, coverage_status, canonical_json(entity), canonical_json(field_provenance), datetime.now(timezone.utc).isoformat(timespec="seconds")))
        elapsed_ms = int((time.perf_counter() - started) * 1000)
        exported = len(getattr(provider, "packages_written", set()))
        reused = len(getattr(provider, "packages_reused", set()))
        materialized_bytes = getattr(provider, "bytes_written", 0)
        cache_bytes_total = sum(provider.package_file(package).stat().st_size for package in packages if provider.package_file(package).is_file()) if isinstance(provider, Cue4ParseProvider) else 0
        reused_bytes = getattr(provider, "bytes_reused", 0)
        summary = _entity_summary(entities, len(entity_ids))
        summary["unknown_dependency_packages"] = len(unresolved_packages)
        summary["dependency_errors"] = len(provider_errors)
        summary["dependency_error_reasons"] = dict(sorted(Counter(str(item.get("reason") or item.get("error") or "unknown") for item in provider_errors).items()))
        entity_errors = [{"type": "entity_resolution", "entity_id": item["requested_id"], "reason": item.get("reason", "normalizer_failed")} for item in raw_results if item.get("status") == "failed"]
        all_errors = [*provider_errors, *entity_errors]
        output = {"schema": DATA_SCHEMA, "game": game, "snapshot": {"id": snap["id"], "branch": snap["branch"], "build_id": snap["build_id"], "engine": snap["engine"]}, "provider": provider.name, "normalizer": normalizer_version, "status": "partial" if all_errors or unresolved_packages or any(item.get("status") != "verified_sample" for item in entities) else "verified_sample", "cache_hit": False, "summary": summary, "metrics": {"elapsed_ms": elapsed_ms, "normalizer_ms": normalizer_ms, "entities_processed": summary["entities_processed"], "packages_requested": len(packages), "packages_exported": exported, "packages_reused": reused, "materialized_bytes": materialized_bytes, "cache_bytes_reused": reused_bytes, "cache_bytes_total": cache_bytes_total, "cli_output_bytes": 0}, "entities": entities, "errors": all_errors}
        if provider_name == "cue4parse":
            output_bytes = len(canonical_json(output).encode())
            db.execute("INSERT INTO data_engine_runs VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (uuid.uuid4().hex, snap["id"], game, provider.name, output["status"], elapsed_ms, output["metrics"]["entities_processed"], output["metrics"]["packages_requested"], exported, reused, materialized_bytes, output_bytes, registry_hash, canonical_json(all_errors), datetime.now(timezone.utc).isoformat(timespec="seconds")))
            db.commit()
        if detail_path:
            _write_detail(config, detail_path, output)
        compact_entities = [{"id": item.get("entityId", item.get("id")), "status": item.get("status"), "reason": item.get("reason"), "semantic_sha256": item.get("semanticSha256"), "fields": {key: value["status"] for key, value in item.get("fieldProvenance", {}).items()}, "missing_fields": [key for key, value in item.get("fieldProvenance", {}).items() if value["status"] != "present"], "source_packages": len(item.get("source", {}).get("packages", []))} for item in entities]
        compact = {**{key: value for key, value in output.items() if key != "entities"}, "entities": compact_entities}
        for _ in range(3):
            compact["metrics"]["cli_output_bytes"] = len(json.dumps(compact, ensure_ascii=False, separators=(",", ":")).encode()) + 1
        return compact
    finally:
        db.close()


def coverage(game: str, config_path: Path | None = None) -> dict[str, Any]:
    registry = load_registry()
    game_data = registry.get("games", {}).get(game)
    if game_data is None:
        raise ValueError("game must be grounded1 or grounded2")
    _, _, db, snapshot = load_context(game, config_path)
    try:
        _create_engine_tables(db)
        rows = db.execute("SELECT category,coverage_status,COUNT(*) AS count FROM data_engine_baselines WHERE game=? AND snapshot_id=? GROUP BY category,coverage_status", (game, snapshot["snapshot_id"])).fetchall()
        actual = [{"category": row["category"], "status": row["coverage_status"], "entities": row["count"]} for row in rows]
        return {"game": game, "snapshot": {"id": snapshot["snapshot_id"], "branch": snapshot["branch"], "build_id": snapshot["build_id"]}, "registry_version": REGISTRY_VERSION, "categories": game_data.get("categories", {}), "stored_baselines": actual}
    finally:
        db.close()


def _compact_value(value: Any) -> dict[str, Any]:
    if value is None:
        return {"status": "unknown", "type": "null"}
    if isinstance(value, dict):
        return {"status": "present", "type": "object", "field_count": len(value), "fields": sorted(value)[:40], "semantic_sha256": digest_json(value)}
    if isinstance(value, list):
        types: dict[str, int] = {}
        for item in value:
            name = type(item).__name__
            types[name] = types.get(name, 0) + 1
        return {"status": "present", "type": "array", "count": len(value), "item_types": types, "semantic_sha256": digest_json(value)}
    return {"status": "present", "type": type(value).__name__, "semantic_sha256": digest_json(value)}


def inspect(game: str, entity_id: str, fields: list[str], provenance: bool = False, config_path: Path | None = None, detail_path: str | None = None) -> dict[str, Any]:
    config, _, db, snapshot = load_context(game, config_path)
    try:
        row = db.execute("SELECT record_json FROM data_engine_baselines WHERE game=? AND snapshot_id=? AND entity_id=? ORDER BY created_at DESC LIMIT 1", (game, snapshot["snapshot_id"], entity_id)).fetchone()
        if row is None:
            return {"game": game, "entity_id": entity_id, "status": "unknown", "reason": "No semantic baseline for this entity and active snapshot."}
        entity = json.loads(row[0])
        result = {"game": game, "snapshot_id": snapshot["snapshot_id"], "entity_id": entity_id, "status": entity["status"]}
        data = entity.get("data", {})
        detailed = {"game": game, "snapshot_id": snapshot["snapshot_id"], "entity_id": entity_id, "status": entity["status"]}
        if provenance:
            field_sources = entity.get("fieldProvenance", {})
            result["field_provenance"] = {key: {"kind": value.get("kind"), "status": value.get("status"), "rule": value.get("rule"), "fields": {name: {"kind": detail.get("kind"), "status": detail.get("status"), "source": detail.get("source")} for name, detail in value.get("fields", {}).items()}} for key, value in field_sources.items()}
            source = entity.get("source", {})
            result["source"] = {"provider": source.get("provider"), "snapshot_id": source.get("snapshotId"), "packages": len(source.get("packages", [])), "unknown_packages": len(source.get("unknownPackages", [])), "dependency_errors": len(source.get("dependencyErrors", []))}
            detailed["field_provenance"] = field_sources
            detailed["source"] = source
        if fields:
            selected = {}
            selected_detail = {}
            groups = load_registry().get("fieldGroups", {})
            for field in fields:
                if field in groups:
                    selected[field] = {}
                    expanded = groups[field]
                else:
                    expanded = [field]
                for entry in expanded:
                    value: Any = data
                    for component in entry.split("."):
                        value = value.get(component) if isinstance(value, dict) else None
                    field_status = entity.get("fieldProvenance", {}).get(entry, {})
                    compact_value = _compact_value(value)
                    if field_status.get("status") == "unresolved":
                        compact_value["status"] = "unknown"
                        compact_value["reason"] = field_status.get("reason", "not resolved by the source normalizer")
                    if field in groups:
                        selected[field][entry] = compact_value
                    else:
                        selected[field] = compact_value
                    selected_detail[entry] = value
            result["fields"] = selected
            detailed["fields"] = selected_detail
        if detail_path:
            _write_detail(config, detail_path, detailed)
            result["detail_path"] = detail_path
        return result
    finally:
        db.close()


def unresolved(game: str, limit: int = 25, config_path: Path | None = None) -> dict[str, Any]:
    _, _, db, snapshot = load_context(game, config_path)
    try:
        rows = db.execute("SELECT entity_id,coverage_status,record_json FROM data_engine_baselines WHERE game=? AND snapshot_id=? AND coverage_status<>'verified_sample' ORDER BY entity_id LIMIT ?", (game, snapshot["snapshot_id"], limit)).fetchall()
        items = []
        field_counts: Counter[str] = Counter()
        package_counts: Counter[str] = Counter()
        for row in rows:
            record = json.loads(row["record_json"])
            unknown = [key for key, value in record.get("fieldProvenance", {}).items() if value.get("status") != "present"]
            field_counts.update(unknown)
            package_counts.update(record.get("source", {}).get("unknownPackages", []))
            items.append({"entity_id": row["entity_id"], "coverage_status": row["coverage_status"], "unknown_fields": unknown, "dependency_errors": len(record.get("source", {}).get("dependencyErrors", [])), "unresolved_packages": len(record.get("source", {}).get("unknownPackages", []))})
        return {"game": game, "snapshot_id": snapshot["snapshot_id"], "count_returned": len(items), "unresolved_fields_by_frequency": dict(sorted(field_counts.items())), "unresolved_packages_by_frequency": dict(sorted(package_counts.items())), "items": items}
    finally:
        db.close()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Aphidex v1 normalizer adapter and bounded semantic baseline.")
    sub = parser.add_subparsers(dest="command", required=True)
    extract_parser = sub.add_parser("extract", help="Run a v1 normalizer against a selected game snapshot.")
    extract_parser.add_argument("game", choices=("grounded1", "grounded2"))
    extract_parser.add_argument("entity_id", nargs="?")
    extract_parser.add_argument("--type", dest="entity_type", choices=("creature",))
    extract_parser.add_argument("--provider", choices=("cue4parse", "fmodel"), default="cue4parse")
    extract_parser.add_argument("--limit", type=int, default=5)
    extract_parser.add_argument("--all", action="store_true", help="Discover all creatures in this game's active Bestiary snapshot.")
    extract_parser.add_argument("--refresh", action="store_true")
    extract_parser.add_argument("--out", help="Write full normalized output under local reader scratch.")
    coverage_parser = sub.add_parser("coverage")
    coverage_parser.add_argument("game", choices=("grounded1", "grounded2"))
    inspect_parser = sub.add_parser("inspect")
    inspect_parser.add_argument("game", choices=("grounded1", "grounded2"))
    inspect_parser.add_argument("entity_id")
    inspect_parser.add_argument("--fields", default="")
    inspect_parser.add_argument("--provenance", action="store_true")
    inspect_parser.add_argument("--out", help="Write selected detailed values under local reader scratch.")
    unresolved_parser = sub.add_parser("unresolved")
    unresolved_parser.add_argument("game", choices=("grounded1", "grounded2"))
    unresolved_parser.add_argument("--limit", type=int, default=25)
    args = parser.parse_args(argv)
    try:
        if args.command == "extract":
            if not 1 <= args.limit <= MAX_ENTITIES:
                raise ValueError(f"limit must be 1..{MAX_ENTITIES}")
            if args.all and (args.entity_id or args.entity_type != "creature"):
                raise ValueError("Use --type creature --all together, without ENTITY_ID.")
            if not args.all and bool(args.entity_id) == bool(args.entity_type):
                raise ValueError("Specify either ENTITY_ID or --type creature.")
            if args.entity_id:
                ids = [args.entity_id]
            elif args.all:
                ids = discover_creature_ids(args.game).get("ids", [])
                if not ids:
                    raise RuntimeError("No creature rows with direct Creature package references were found in the active Bestiary.")
            else:
                ids = load_registry()["games"][args.game].get("sampleEntityIds", ["TermiteKing"])[:args.limit]
            result = extract(args.game, ids, provider_name=args.provider, force=args.refresh, detail_path=args.out)
        elif args.command == "coverage":
            result = coverage(args.game)
        elif args.command == "inspect":
            result = inspect(args.game, args.entity_id, [x.strip() for x in args.fields.split(",") if x.strip()], args.provenance, detail_path=args.out)
        else:
            if not 1 <= args.limit <= 250:
                raise ValueError("limit must be 1..250")
            result = unresolved(args.game, args.limit)
        print(json.dumps(result, ensure_ascii=False, separators=(",", ":")))
        return 0 if result.get("status") not in ("failed", "blocked") else 3
    except (OSError, RuntimeError, ValueError, phase2.Phase2Error) as exc:
        print(json.dumps({"status": "blocked", "reason": str(exc)}, ensure_ascii=False, separators=(",", ":")), file=sys.stderr)
        return 3


if __name__ == "__main__":
    raise SystemExit(main())
