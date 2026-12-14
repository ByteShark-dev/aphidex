#!/usr/bin/env python3
"""Bounded, local semantic extraction using CUE4Parse and v1 normalizers."""
from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import importlib
import importlib.util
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
REGISTRY_VERSION = "1.4.0"
DATA_SCHEMA = "aphidex-data-engine-v1"
NORMALIZER_VERSION = "5.1.1"
MAINE_ADAPTER_VERSION = "maine-table-evidence-1"
FULL_NORMALIZER_PIPELINE_VERSION = "selective-full-v1"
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


def _indexed_packages(db: sqlite3.Connection, snapshot_id: str) -> set[str]:
    rows = db.execute("SELECT asset_path FROM snapshot_assets WHERE snapshot_id=?", (snapshot_id,)).fetchall()
    packages = set()
    for row in rows:
        path = str(row[0]).replace("\\", "/")
        if "/Content/" in path:
            path = path.split("/Content/", 1)[1]
        suffix = Path(path).suffix.casefold()
        if suffix in (".uasset", ".umap"):
            packages.add("/Game/" + path[:-len(suffix)])
    return packages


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

    def __init__(self, config: dict[str, Any], game: str, snapshot: sqlite3.Row, source_signature: str, known_packages: set[str] | None = None):
        import storage_budget
        storage_budget.enforce_write_budget()
        profile_name = "g1" if game == "grounded1" else "g2"
        local_profile = config.get("readerProfiles", {}).get(profile_name, {})
        self.scratch = Path(str(local_profile.get("scratchRoot", ""))).expanduser().resolve()
        if not self.scratch.is_dir():
            raise RuntimeError("The configured reader scratch directory is unavailable.")
        # Isolate materialized packages when container metadata changes even if
        # Steam's build ID or the mapping snapshot ID has not changed.
        cache_schema = "cue4parse-profile-v2" if game == "grounded2" else "cue4parse"
        mapping_tag = str(snapshot["mapping_sha256"])[:12] if "mapping_sha256" in snapshot.keys() else "unknown-map"
        self.cache_root = self.scratch / "data-engine" / f"{snapshot['snapshot_id']}-{source_signature[:16]}" / f"{cache_schema}-{mapping_tag}"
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
        self.known_packages = known_packages
        self.unknown_references: set[str] = set()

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
        profile_path = batch_dir / "profile.json"
        profile_path.write_text(json.dumps(self.config, ensure_ascii=False), encoding="utf-8")
        os.chmod(profile_path, 0o600)
        try:
            out_rel = self.cache_root.relative_to(self.scratch)
            list_rel = list_path.relative_to(self.scratch)
            proc = subprocess.run(
                [str(dotnet), str(cli), "export-batch", "--profile", self.profile_name, "--assets-file", list_rel.as_posix(), "--out-dir", out_rel.as_posix(), "--limit", "250", "--config", str(profile_path)],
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


def _dependency_closure_status(known: set[str], materialized: set[str], references: set[str],
                               scheduled: set[str], *, rounds: int, max_rounds: int,
                               max_dependencies: int) -> dict[str, Any]:
    """Make out-of-index and budget-limited references explicit, never silently complete."""
    unavailable = references - known
    pending_known = (references & known) - materialized
    over_budget = pending_known - scheduled if len(scheduled) >= max_dependencies else set()
    exhausted_rounds = pending_known if rounds >= max_rounds else set()
    pending = pending_known | unavailable
    return {"complete": not pending, "unavailable": sorted(unavailable),
            "pending": sorted(pending_known), "budget_limited": sorted(over_budget),
            "round_limited": sorted(exhausted_rounds)}


def _record_references(value: Any) -> set[str]:
    text = json.dumps(value, ensure_ascii=False, separators=(",", ":"))
    packages = set()
    for match in UNREAL_REFERENCE.findall(text):
        package = match.split(".", 1)[0].rstrip("/")
        if package.startswith("/Game/"):
            packages.add(package)
    return packages


def _known_reference_partition(references: set[str], known_packages: set[str] | None) -> tuple[set[str], set[str]]:
    if known_packages is None:
        return set(references), set()
    return references & known_packages, references - known_packages


def _value_diff(before: Any, after: Any, path: str = "") -> list[dict[str, Any]]:
    if before == after:
        return []
    if isinstance(before, dict) and isinstance(after, dict):
        changes = []
        for key in sorted(before.keys() | after.keys()):
            child = f"{path}.{key}" if path else str(key)
            if key not in before:
                changes.append({"field": child, "change": "added", "after": after[key]})
            elif key not in after:
                changes.append({"field": child, "change": "removed", "before": before[key]})
            else:
                changes.extend(_value_diff(before[key], after[key], child))
        return changes
    return [{"field": path or "$", "change": "modified", "before": before, "after": after}]


def _entity_changes(entities: list[dict[str, Any]], previous_records: dict[str, dict[str, Any]]) -> list[dict[str, Any]]:
    changes = []
    for entity in entities:
        entity_id = str(entity.get("entityId", ""))
        before = previous_records.get(entity_id)
        if before is None:
            changes.append({"id": entity_id, "change": "new", "after": entity.get("data")})
            continue
        differences = _value_diff(before.get("data"), entity.get("data"), "data")
        differences.extend(_value_diff(before.get("fieldProvenance", {}), entity.get("fieldProvenance", {}), "fieldProvenance"))
        if differences:
            changes.append({"id": entity_id, "change": "modified", "fields": differences})
    return changes


def _maine_blueprint_evidence(exports: list[dict[str, Any]]) -> dict[str, Any]:
    default = next((item for item in exports if str(item.get("Name", "")).startswith("Default__")), None)
    if not isinstance(default, dict):
        return {}
    props = default.get("Properties", {})
    class_export = next((item for item in exports if item.get("Type") == "BlueprintGeneratedClass"), {})
    parent = class_export.get("SuperStruct") if isinstance(class_export, dict) else None
    result: dict[str, Any] = {"parentClass": parent.get("ObjectName") if isinstance(parent, dict) else None}
    if isinstance(props, dict):
        result["defaultProperties"] = {key: props[key] for key in ("CharacterData", "CharacterName", "CharacterTags", "LiteData", "AbilityDataList", "DefaultAttackComboData") if key in props}
        components = {}
        for item in exports:
            name = str(item.get("Name", ""))
            comp_props = item.get("Properties")
            if name in {"HealthComponent", "StatusEffectComponent", "AttackHandlerComponent"} and isinstance(comp_props, dict):
                components[name] = comp_props
        if components:
            result["components"] = components
            health = components.get("HealthComponent", {}).get("MaxHealth")
            if isinstance(health, (int, float)):
                result["stats"] = {"health": health}
                result.setdefault("provenance", {})["health"] = "Blueprint.DefaultObject.HealthComponent.MaxHealth"
            immunity_tags = components.get("StatusEffectComponent", {}).get("ImmunityTags")
            if isinstance(immunity_tags, list):
                result["immunities"] = immunity_tags
                result.setdefault("provenance", {})["immunities"] = "Blueprint.DefaultObject.StatusEffectComponent.ImmunityTags"
            default_effects = components.get("StatusEffectComponent", {}).get("DefaultStatusEffects")
            if isinstance(default_effects, list):
                result["statusEffectRefs"] = default_effects
                result.setdefault("provenance", {})["statusEffectRefs"] = "Blueprint.DefaultObject.StatusEffectComponent.DefaultStatusEffects"
        abilities = props.get("AbilityDataList")
        if isinstance(abilities, list):
            combo = props.get("DefaultAttackComboData", {})
            attacks = combo.get("Attacks", []) if isinstance(combo, dict) else []
            result["abilityRefs"] = abilities
            result["attackRefs"] = attacks if isinstance(attacks, list) else []
            result.setdefault("provenance", {})["abilityRefs"] = "Blueprint.DefaultObject.AbilityDataList"
            result["provenance"]["attackRefs"] = "Blueprint.DefaultObject.DefaultAttackComboData.Attacks"
    return result


def _normalizer_outputs(config: dict[str, Any], provider: AssetProvider, entity_ids: list[str], provider_errors: list[dict[str, Any]]) -> tuple[list[dict[str, Any]], set[str], list[str]]:
    core = _load_v1_core(config)
    results: list[dict[str, Any]] = []
    requested_packages = set(SEED_PACKAGES)
    failed_packages: set[str] = set()
    extractor = None
    unresolved_all: set[str] = set()
    unknown_references: set[str] = set()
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
            entity_references = _record_references({
                "record": record,
                "character_row": extractor.character_rows.get(character_row),
                "bestiary_row": bestiary,
            })
            if isinstance(provider, Cue4ParseProvider) and provider.known_packages is not None:
                unknown_references.update(entity_references - provider.known_packages)
                entity_references.intersection_update(provider.known_packages)
            results.append({"requested_id": entity_id, "status": "partial", "data": record, "source_packages": sorted(set(SEED_PACKAGES) | entity_references)})
            references.update(entity_references)
        if isinstance(provider, FModelProvider):
            break
        materialized = {package for package in requested_packages if provider.package_file(package).is_file()}
        if isinstance(provider, Cue4ParseProvider) and provider.known_packages is not None:
            references, unknown = _known_reference_partition(references, provider.known_packages)
            unknown_references.update(unknown)
        unresolved = references - materialized - failed_packages
        unresolved = {package for package in unresolved if package not in requested_packages}
        if not unresolved or round_number == MAX_DEPENDENCY_ROUNDS:
            unresolved_all.update(unresolved)
            break
        to_fetch = _next_dependency_batch(unresolved, len(requested_packages))
        if not to_fetch:
            unresolved_all.update(unresolved)
            break
        requested_packages.update(to_fetch)
    unresolved_all.update(unknown_references)
    if isinstance(provider, Cue4ParseProvider):
        provider.unknown_references.update(unknown_references)
    return results, requested_packages, sorted(unresolved_all)


def discover_creature_ids(game: str, config_path: Path | None = None) -> dict[str, Any]:
    """Discover technical creature keys from the active game's own tables."""
    config, profile, db, snapshot = load_context(game, config_path)
    try:
        source_signature = _source_stat_signature(profile, game)
        provider = Cue4ParseProvider(profile, game, snapshot, source_signature, _indexed_packages(db, snapshot["snapshot_id"]))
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


def _resolve_maine_refs(refs: Any, combat_tables: dict[str, dict[str, Any]]) -> list[dict[str, Any]] | None:
    if not isinstance(refs, list):
        return None
    resolved = []
    for ref in refs:
        name = ref.get("RowName") if isinstance(ref, dict) else None
        table_ref = ref.get("DataTable", {}) if isinstance(ref, dict) else {}
        table_path = table_ref.get("ObjectPath") if isinstance(table_ref, dict) else None
        package = str(table_path).split(".", 1)[0] if isinstance(table_path, str) else ""
        row = combat_tables.get(package, {}).get(name) if name else None
        resolved.append({"row": name, "table": package or None, "status": "resolved" if isinstance(row, dict) else "unresolved", "data": row})
    return resolved


def _maine_table_outputs(provider: AssetProvider, entity_ids: list[str]) -> tuple[list[dict[str, Any]], set[str], list[str]]:
    """Normalize Maine identity and Blueprint defaults using Maine-only evidence."""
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
    def asset_path(value: Any) -> str | None:
        path = value.get("AssetPathName") if isinstance(value, dict) else None
        if not isinstance(path, str) or not path.startswith("/Game/"):
            return None
        return path.split(".", 1)[0]
    characters_by_actor: dict[str, list[tuple[str, dict[str, Any]]]] = {}
    characters_by_bestiary_item: dict[str, list[tuple[str, dict[str, Any]]]] = {}
    for key, value in character.items():
        actor = asset_path(value.get("PlacementData", {}).get("Actor")) if isinstance(value, dict) else None
        if actor:
            characters_by_actor.setdefault(actor, []).append((key, value))
        item_row = value.get("BestiaryItem", {}).get("RowName") if isinstance(value, dict) and isinstance(value.get("BestiaryItem"), dict) else None
        if isinstance(item_row, str) and item_row:
            characters_by_bestiary_item.setdefault(item_row, []).append((key, value))
    requested_rows = {key: bestiary.get(key) for key in entity_ids}
    requested_bestiary_items = {
        str(row.get("BestiaryItem", {}).get("RowName"))
        for row in requested_rows.values()
        if isinstance(row, dict) and isinstance(row.get("BestiaryItem"), dict)
        and row["BestiaryItem"].get("RowName")
    }
    # Maine CharacterData rows commonly point at the item row `Bestiary<id>`,
    # while the creature's Bestiary row itself has no BestiaryItem property.
    requested_bestiary_items.update(
        item_key for entity_id in entity_ids for item_key in (entity_id, f"Bestiary{entity_id}")
    )
    blueprint_packages = {path for row in requested_rows.values() if isinstance(row, dict) and (path := asset_path(row.get("Creature")))}
    # Include every CharacterData actor linked through BestiaryItem, not only
    # the actor referenced by Bestiary.Creature. This is required for shared
    # Bestiary entries whose variants carry independent default stats.
    for item_key in requested_bestiary_items:
        for _, linked_row in characters_by_bestiary_item.get(item_key, []):
            actor = asset_path(linked_row.get("PlacementData", {}).get("Actor"))
            if actor:
                blueprint_packages.add(actor)
    blueprint_errors = provider.ensure_packages(blueprint_packages).get("errors", []) if blueprint_packages else []
    def blueprint_evidence(package: str) -> dict[str, Any]:
        path = provider.package_file(package)
        if not path.is_file():
            return {}
        try:
            exports = json.loads(path.read_text(encoding="utf-8-sig"))
        except (OSError, json.JSONDecodeError):
            return {}
        return _maine_blueprint_evidence(exports)
    blueprints = {package: blueprint_evidence(package) for package in blueprint_packages}
    combat_refs: set[str] = set()
    for evidence in blueprints.values():
        combat_refs.update(_record_references({key: evidence.get(key) for key in ("abilityRefs", "attackRefs", "statusEffectRefs")}))
    combat_packages = {p for p in combat_refs if any(token in p.casefold() for token in ("table_abilities", "creatureattacks", "table_status"))}
    combat_errors = provider.ensure_packages(combat_packages).get("errors", []) if combat_packages else []
    errors.extend(combat_errors)
    combat_tables: dict[str, dict[str, Any]] = {}
    for package in combat_packages:
        path = provider.package_file(package)
        if not path.is_file():
            continue
        try:
            exports = json.loads(path.read_text(encoding="utf-8-sig"))
        except (OSError, json.JSONDecodeError):
            continue
        table = next((item for item in exports if isinstance(item, dict) and isinstance(item.get("Rows"), dict)), None)
        if table:
            combat_tables[package] = table["Rows"]
    for package, evidence in blueprints.items():
        for output_name, ref_name in (("abilities", "abilityRefs"), ("attacks", "attackRefs"), ("statusEffects", "statusEffectRefs")):
            resolved = _resolve_maine_refs(evidence.get(ref_name), combat_tables)
            if resolved is not None:
                evidence[output_name] = resolved
    output = []
    for entity_id in entity_ids:
        bestiary_row = bestiary.get(entity_id)
        creature_path = asset_path(bestiary_row.get("Creature")) if isinstance(bestiary_row, dict) else None
        matches = characters_by_actor.get(creature_path or "", [])
        item_row = bestiary_row.get("BestiaryItem", {}).get("RowName") if isinstance(bestiary_row, dict) and isinstance(bestiary_row.get("BestiaryItem"), dict) else f"Bestiary{entity_id}"
        item_matches = characters_by_bestiary_item.get(str(item_row), [])
        linked_candidates = [candidate for candidate in item_matches if candidate in matches] or item_matches
        class_data = blueprints.get(creature_path or "", {})
        default_properties = class_data.get("defaultProperties", {}) if isinstance(class_data, dict) else {}
        direct_character = default_properties.get("CharacterData", {}).get("RowName") if isinstance(default_properties.get("CharacterData"), dict) else None
        if isinstance(direct_character, str) and direct_character in character:
            char_key, char_row = direct_character, character[direct_character]
        elif entity_id in character:
            char_key, char_row = entity_id, character[entity_id]
        elif len(linked_candidates) == 1:
            char_key, char_row = linked_candidates[0]
        elif len(matches) == 1:
            char_key, char_row = matches[0]
        else:
            char_key, char_row = None, None
        if bestiary_row is None and char_row is None:
            output.append({"requested_id": entity_id, "status": "failed", "reason": "entity_row_not_found_in_maine_tables"})
            continue
        record = {"id": entity_id}
        if bestiary_row is not None:
            record["bestiaryRow"] = entity_id
            record["maineBestiarySource"] = bestiary_row
        # Keep all independently evidenced CharacterData links. A Bestiary row
        # may describe multiple actors/variants; the legacy scalar field remains
        # the selected primary for compatibility with existing consumers.
        linked_rows = list(linked_candidates)
        if direct_character and direct_character in character:
            direct_pair = (direct_character, character[direct_character])
            if direct_pair not in linked_rows:
                linked_rows.insert(0, direct_pair)
        if char_key and char_row and all(key != char_key for key, _ in linked_rows):
            linked_rows.insert(0, (char_key, char_row))
        if linked_rows:
            record["characterRelations"] = [
                {"characterRow": key, "actor": asset_path(value.get("PlacementData", {}).get("Actor")),
                 "stats": blueprints.get(asset_path(value.get("PlacementData", {}).get("Actor")) or "", {}).get("stats"),
                 "blueprint": blueprints.get(asset_path(value.get("PlacementData", {}).get("Actor")) or "", {}).get("parentClass")}
                for key, value in linked_rows
            ]
            record.setdefault("provenance", {})["characterRelations"] = "CharacterData.BestiaryItem and PlacementData.Actor; Blueprint default CharacterData where present"
        if char_row is not None and char_key is not None:
            record["characterRow"] = char_key
            record["maineCharacterDataSource"] = char_row
            if isinstance(char_row.get("CharacterTags"), list):
                record["characterTags"] = char_row["CharacterTags"]
            record["provenance"] = {"characterRow": f"CharacterData row {char_key}", "characterTags": f"CharacterData.{char_key}.CharacterTags"}
        if creature_path:
            record["blueprint"] = creature_path
            record["maineBlueprintSource"] = blueprints.get(creature_path, {})
            record.setdefault("provenance", {}).update(blueprints.get(creature_path, {}).get("provenance", {}))
            if "stats" in record["maineBlueprintSource"]:
                record["stats"] = record["maineBlueprintSource"]["stats"]
            if "immunities" in record["maineBlueprintSource"]:
                record["immunities"] = record["maineBlueprintSource"]["immunities"]
            for field in ("abilities", "attacks", "statusEffects"):
                values = record["maineBlueprintSource"].get(field)
                if isinstance(values, list):
                    record[field] = values
                    record.setdefault("provenance", {})[field] = f"Blueprint.DefaultObject -> referenced Maine DataTable ({field})"
        entity_packages = set(SEED_PACKAGES[:2]) | blueprint_packages | combat_packages
        if creature_path:
            entity_packages.add(creature_path)
        output.append({"requested_id": entity_id, "status": "partial", "data": record, "source_packages": sorted(entity_packages)})
    return output, requested | blueprint_packages | combat_packages, errors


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
        source = source_provenance.get(field)
        if value is None:
            result[field] = {"kind": "unknown", "status": "unresolved", "reason": "the v1 normalizer did not produce a value; unknown is not coerced to zero"}
        elif value == [] or value == {}:
            if isinstance(source, str) and source:
                result[field] = {"kind": "direct_from_game" if source.startswith(("Blueprint.", "CharacterData.", "Bestiary.")) else "derived_deterministically", "status": "present", "source": source, "rule": "explicit empty serialized value"}
            else:
                result[field] = {"kind": "unknown", "status": "unresolved", "reason": "empty container has no source evidence"}
        elif field in direct_fields:
            result[field] = {"kind": "direct_from_game", "status": "present", "rule": "selected Unreal row/property"}
        elif field == "stats" and isinstance(value, dict):
            inputs = {}
            input_kinds = []
            for name, child in value.items():
                source = source_provenance.get(name)
                if child is None:
                    inputs[name] = {"kind": "unknown", "status": "unresolved"}
                elif isinstance(source, str) and source:
                    kind = "direct_from_game" if source.startswith(("Blueprint.", "CharacterData.", "Bestiary.")) else "derived_deterministically"
                    inputs[name] = {"kind": kind, "status": "present", "source": source}
                    input_kinds.append(kind)
                else:
                    inputs[name] = {"kind": "derived_deterministically", "status": "present", "rule": "v1:G2Extractor"}
                    input_kinds.append("derived_deterministically")
            direct = bool(input_kinds) and all(kind == "direct_from_game" for kind in input_kinds)
            result[field] = {"kind": "direct_from_game" if direct else "derived_deterministically", "status": "present", "rule": "serialized Maine Blueprint defaults" if direct else "v1:G2Extractor.extract_character", "fields": inputs}
        elif isinstance(source, str) and source:
            result[field] = {"kind": "direct_from_game" if source.startswith(("Blueprint.", "CharacterData.", "Bestiary.")) else "derived_deterministically", "status": "present", "source": source}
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


def extract(game: str, entity_ids: list[str], *, provider_name: str = "cue4parse", force: bool = False, detail_path: str | None = None, output_mode: str = "summary", config_path: Path | None = None) -> dict[str, Any]:
    started = time.perf_counter()
    registry = load_registry()
    registry_hash = hashlib.sha256(REGISTRY_PATH.read_bytes()).hexdigest()
    normalizer_version = NORMALIZER_VERSION
    if game not in ("grounded1", "grounded2"):
        raise ValueError("game must be grounded1 or grounded2")
    if not entity_ids or len(entity_ids) > MAX_ENTITIES:
        raise ValueError(f"Select between 1 and {MAX_ENTITIES} entities.")
    if output_mode not in {"summary", "changes", "entity", "full"}:
        raise ValueError("output_mode must be summary, changes, entity, or full")
    if output_mode in {"entity", "full"} and len(entity_ids) != 1:
        raise ValueError(f"{output_mode} output requires exactly one entity")
    if output_mode == "full" and not detail_path:
        raise ValueError("full output requires --out to persist details locally")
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
        previous_records: dict[str, dict[str, Any]] = {}
        if provider_name == "cue4parse":
            rows = db.execute("SELECT entity_id FROM data_engine_baselines WHERE snapshot_id=? AND game=? AND category='creature' AND normalizer_version<>? GROUP BY entity_id", (snap["id"], game, normalizer_version)).fetchall()
            for row in rows:
                previous = db.execute("SELECT record_json FROM data_engine_baselines WHERE snapshot_id=? AND game=? AND entity_id=? AND category='creature' AND normalizer_version<>? ORDER BY created_at DESC LIMIT 1", (snap["id"], game, row["entity_id"], normalizer_version)).fetchone()
                if previous:
                    try:
                        previous_records[str(row["entity_id"])] = json.loads(previous[0])
                    except (TypeError, json.JSONDecodeError):
                        pass
        if provider_name == "cue4parse" and not force:
            cached = _cached_records(db, snap["id"], game, entity_ids, normalizer_version)
            if cached and all(item.get("source", {}).get("sourceStatSignature") == source_signature_before for item in cached):
                cached_output = {"schema": DATA_SCHEMA, "game": game, "snapshot": {"id": snap["id"], "branch": snap["branch"], "build_id": snap["build_id"]}, "provider": "cue4parse", "status": "partial" if any(item["status"] != "verified_sample" for item in cached) else "verified_sample", "cache_hit": True, "entities": cached}
                cached_summary = _entity_summary([{"status": item["status"], "reason": item.get("reason"), "fieldProvenance": item.get("fieldProvenance", {})} for item in cached], len(entity_ids))
                if detail_path:
                    _write_detail(config, detail_path, cached_output)
                items = _entity_changes(cached, previous_records)
                changes = {"new": sum(item["change"] == "new" for item in items), "changed": sum(item["change"] == "modified" for item in items), "unchanged": len(cached) - len(items), "entity_ids": [item["id"] for item in items], "items": items}
                return _format_extraction_output({"schema": DATA_SCHEMA, "game": game, "snapshot": cached_output["snapshot"], "provider": "cue4parse", "status": cached_output["status"], "cache_hit": True, "summary": cached_summary, "entities": cached, "changes": changes}, output_mode, detail_path)
        if provider_name == "cue4parse":
            provider: AssetProvider = Cue4ParseProvider(active_profile, game, snapshot, source_signature_before or "", _indexed_packages(db, snap["id"]))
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
                "source": {"provider": provider.name, "snapshotId": snap["id"], "sourceStatSignature": source_signature_before, "packages": item.get("source_packages", sorted(packages)), "unknownPackages": unresolved_packages, "dependencyErrors": provider_errors},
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
        items = _entity_changes(entities, previous_records)
        output["changes"] = {"new": sum(item["change"] == "new" for item in items), "changed": sum(item["change"] == "modified" for item in items), "unchanged": len(entities) - len(items), "entity_ids": [item["id"] for item in items], "items": items}
        return _format_extraction_output(output, output_mode, detail_path)
    finally:
        db.close()


def _domain_baseline_rows(db: sqlite3.Connection, snapshot_id: str, game: str, domain: str) -> dict[str, dict[str, Any]]:
    rows = db.execute("SELECT entity_id,record_json FROM data_engine_baselines WHERE snapshot_id=? AND game=? AND category=? ORDER BY created_at", (snapshot_id, game, domain)).fetchall()
    return {str(row["entity_id"]): json.loads(row["record_json"]) for row in rows}


def _summarize_domain_output(output: dict[str, Any], mode: str, detail_path: str | None) -> dict[str, Any]:
    compact = {key: value for key, value in output.items() if key not in ("entities", "data")}
    if mode == "changes":
        change_set = output.get("changes", {"new": 0, "changed": 0, "unchanged": 0, "items": []})
        items = []
        for item in change_set.get("items", []):
            row = {key: value for key, value in item.items() if key != "fields"}
            if isinstance(item.get("fields"), list):
                def compact_field(field: dict[str, Any]) -> dict[str, Any]:
                    result = {}
                    for key, value in field.items():
                        if key in ("before", "after") and not (value is None or isinstance(value, (bool, int, float)) or isinstance(value, str) and len(value) <= 256):
                            result[key] = _compact_value(value)
                        else:
                            result[key] = value
                    return result
                row["fields"] = [compact_field(field) for field in item["fields"]]
            items.append(row)
        compact["changes"] = {**{key: value for key, value in change_set.items() if key != "items"}, "items": items}
    elif mode == "full":
        compact["detail_path"] = detail_path
        compact.pop("changes", None)
    else:
        compact.pop("changes", None)
    unknown_packages = compact.pop("unknown_packages", None)
    if isinstance(unknown_packages, list):
        compact["dependencies"] = {"unresolved_package_count": len(unknown_packages), "samples": unknown_packages[:20], "omitted": max(0, len(unknown_packages) - 20)}
    return compact


def _domain_normalizer_fingerprint(config: dict[str, Any], domain: str) -> str:
    root = Path(str(config.get("paths", {}).get("extractorV1", ""))).expanduser()
    if domain == "loot":
        paths = [root / "modules/phase1/modules/loot/loot_domain_probe_v1_fast.py", root / "modules/phase1/modules/core/extract_g2_v5_1_1.py"]
    else:
        paths = [root / "modules/equipment/weapon/weapon_domain_current_v2.py", root / "baselines/equipment/probes/grounded2_enhancement_system_probe_v2.json", root / "baselines/equipment/probes/grounded2_enhancement_core_probe_v3.json"]
    digest = hashlib.sha256()
    for path in paths:
        if not path.is_file():
            raise RuntimeError(f"A required source for the {domain} normalizer is unavailable.")
        digest.update(path.name.encode())
        digest.update(path.read_bytes())
    digest.update(Path(__file__).read_bytes())
    return f"v1-{domain}+{digest.hexdigest()[:16]}"


def _full_input_fingerprint(config: dict[str, Any], source_signature: str, snapshot_id: str) -> str:
    source = Path(str(config.get("paths", {}).get("extractorV1", ""))).expanduser()
    digest = hashlib.sha256()
    for path in (source / "modules/phase1/modules/core/extract_g2_v5_1_1.py", source / "modules/phase1/modules/core/combat_domains_v5_1_1.py", Path(__file__).with_name("shared_extraction_core.py"), REGISTRY_PATH):
        if not path.is_file():
            raise RuntimeError("A required source for the v1 full input cache is unavailable.")
        digest.update(path.name.encode())
        digest.update(path.read_bytes())
    return digest_json({"normalizer": digest.hexdigest(), "pipeline": FULL_NORMALIZER_PIPELINE_VERSION, "source": source_signature, "snapshot": snapshot_id, "rounds": MAX_DEPENDENCY_ROUNDS, "dependencies": MAX_DEPENDENCIES})


def _find_cached_full_input(scratch: Path, fingerprint: str, snapshot_id: str) -> Path | None:
    metadata_files = []
    for directory in (scratch / "phase3e", scratch / "phase3g"):
        if directory.is_dir():
            metadata_files.extend(directory.glob("*.meta.json"))
    for meta_path in sorted(metadata_files, key=lambda path: path.stat().st_mtime_ns, reverse=True):
        try:
            meta = json.loads(meta_path.read_text(encoding="utf-8"))
            candidate = meta_path.with_name(meta_path.name.removesuffix(".meta.json") + ".json")
            if meta.get("fingerprint") == fingerprint and meta.get("snapshot_id") == snapshot_id and candidate.is_file() and hashlib.sha256(candidate.read_bytes()).hexdigest() == meta.get("sha256"):
                return candidate
        except (OSError, json.JSONDecodeError):
            continue
    return None


def _dependency_class(package: str) -> str:
    lowered = package.casefold()
    if package in ("/Game/Blueprints", "/Game/R"):
        return "malformed_or_truncated"
    if "/audio/" in lowered or "/sfx/" in lowered:
        return "audio"
    if "/art/" in lowered or "/effects/" in lowered or "/materials/" in lowered:
        return "presentation_fx_materials"
    return "behavior_combat"


def _compact_dependency_summary(dependencies: dict[str, Any]) -> dict[str, Any]:
    unavailable = sorted(set(dependencies.get("unavailable_packages", [])))
    groups: dict[str, list[str]] = {}
    for package in unavailable:
        groups.setdefault(_dependency_class(package), []).append(package)
    errors = dependencies.get("errors", [])
    error_reasons = Counter(str(item.get("reason") or item.get("error") or "unknown") for item in errors)
    closure = dependencies.get("closure", {})
    return {
        "unavailable_count": len(unavailable),
        "deferred_count": len(dependencies.get("deferred_packages", [])),
        "closure_complete": bool(closure.get("complete")),
        "round_limited_count": len(closure.get("round_limited", [])),
        "budget_limited_count": len(closure.get("budget_limited", [])),
        "groups": {name: {"count": len(packages), "samples": packages[:2]} for name, packages in sorted(groups.items())},
        "export_errors": {"count": len(errors), "by_reason": dict(sorted(error_reasons.items())), "samples": errors[:5]},
    }


def _domain_entity_rows(data: dict[str, Any], domain: str) -> list[dict[str, Any]]:
    if domain == "loot":
        technical = data.get("technicalCreatures", {})
        if isinstance(technical, dict):
            return [{"technicalId": key, "lootProfiles": value} for key, value in technical.items()]
        return [item for item in technical if isinstance(item, dict)] if isinstance(technical, list) else []
    return [item for item in [*(data.get("weapons", []) or []), *(data.get("shields", []) or [])] if isinstance(item, dict)]


def _run_weapon_domain(config: dict[str, Any], profile: dict[str, Any], snapshot: sqlite3.Row, db: sqlite3.Connection, source_signature: str) -> tuple[dict[str, Any], Cue4ParseProvider]:
    source = Path(str(config.get("paths", {}).get("extractorV1", ""))).expanduser()
    module_path = source / "modules/equipment/weapon/weapon_domain_current_v2.py"
    system = source / "baselines/equipment/probes/grounded2_enhancement_system_probe_v2.json"
    core_path = source / "baselines/equipment/probes/grounded2_enhancement_core_probe_v3.json"
    if not all(path.is_file() for path in (module_path, system, core_path)):
        raise RuntimeError("The configured v1 weapon normalizer or its audited enhancement inputs are unavailable.")
    spec = importlib.util.spec_from_file_location("aphidex_weapon_domain_v1", module_path)
    if spec is None or spec.loader is None:
        raise RuntimeError("Could not load the existing v1 weapon normalizer.")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    known = _indexed_packages(db, str(snapshot["snapshot_id"]))
    provider = Cue4ParseProvider(config, "grounded2", snapshot, source_signature, known)
    seed_names = ("/Game/Blueprints/Items/Table_AllItems", "/Game/Blueprints/Global/GlobalItemData")
    seeds = {package for package in known if any(package.casefold().endswith(name.casefold()) for name in seed_names)}
    if len(seeds) != len(seed_names):
        raise RuntimeError("The indexed snapshot is missing Table_AllItems or GlobalItemData.")
    report = provider.ensure_packages(seeds)
    if report.get("errors"):
        raise RuntimeError(f"Weapon seed packages failed to materialize: {len(report['errors'])}")
    result: dict[str, Any] = {}
    for _ in range(MAX_DEPENDENCY_ROUNDS):
        result = module.build(provider.content_root, system, core_path)
        references = _record_references(result) & known
        pending = references - (provider.packages_written | provider.packages_reused)
        if not pending:
            break
        report = provider.ensure_packages(set(sorted(pending)[:MAX_PROVIDER_BATCH]))
        if report.get("errors"):
            break
    return result, provider


def _run_loot_domain(config_path: Path | None, config: dict[str, Any], profile: dict[str, Any], snapshot: sqlite3.Row, db: sqlite3.Connection, source_signature: str) -> tuple[dict[str, Any], Cue4ParseProvider, dict[str, Any]]:
    source = Path(str(config.get("paths", {}).get("extractorV1", ""))).expanduser()
    script = source / "modules/phase1/modules/loot/loot_domain_probe_v1_fast.py"
    if not script.is_file():
        raise RuntimeError("The configured v1 loot normalizer is unavailable.")
    scratch = Path(str(config["readerProfiles"]["g2"]["scratchRoot"])).expanduser()
    run_root = scratch / "data-engine" / "domain-runs" / uuid.uuid4().hex
    run_root.mkdir(parents=True, mode=0o700)
    os.chmod(run_root, 0o700)
    input_fingerprint = _full_input_fingerprint(config, source_signature, str(snapshot["snapshot_id"]))
    full_file = _find_cached_full_input(scratch, input_fingerprint, str(snapshot["snapshot_id"]))
    if full_file is None:
        full_path = f"phase3g/v1-loot-input-{uuid.uuid4().hex}.json"
        extract_v1_full(provider_name="cue4parse", detail_path=full_path, config_path=config_path)
        full_file = scratch / full_path
        meta_path = full_file.with_suffix(".meta.json")
        meta_path.write_text(json.dumps({"fingerprint": input_fingerprint, "snapshot_id": snapshot["snapshot_id"], "sha256": hashlib.sha256(full_file.read_bytes()).hexdigest()}, separators=(",", ":")), encoding="utf-8")
        os.chmod(meta_path, 0o600)
    full = json.loads(full_file.read_text(encoding="utf-8"))
    if full.get("provider") != "cue4parse" or full.get("snapshot", {}).get("id") != snapshot["snapshot_id"]:
        raise RuntimeError("Loot input does not match the active CUE4Parse snapshot.")
    bestiary = run_root / "bestiary.json"
    bestiary.write_text(canonical_json(full.get("data", {})), encoding="utf-8")
    os.chmod(bestiary, 0o600)
    provider = Cue4ParseProvider(config, "grounded2", snapshot, source_signature, _indexed_packages(db, str(snapshot["snapshot_id"])))
    output_root = run_root / "loot-output"
    command = [sys.executable, str(script), "--export-root", str(provider.content_root), "--bestiary", str(bestiary), "--output", str(output_root), "--quiet-heartbeat"]
    result = subprocess.run(command, capture_output=True, text=True, timeout=300, check=False)
    (run_root / "loot-normalizer.stdout.log").write_text(result.stdout, encoding="utf-8")
    (run_root / "loot-normalizer.stderr.log").write_text(result.stderr, encoding="utf-8")
    os.chmod(run_root / "loot-normalizer.stdout.log", 0o600)
    os.chmod(run_root / "loot-normalizer.stderr.log", 0o600)
    if result.returncode != 0:
        raise RuntimeError("The existing v1 loot normalizer failed; inspect its private local log for details.")
    domain_file = output_root / "grounded2_loot_domain_v1.json"
    if not domain_file.is_file():
        raise RuntimeError("The existing v1 loot normalizer completed without its expected domain JSON.")
    return json.loads(domain_file.read_text(encoding="utf-8")), provider, full.get("metrics", {})


def _extract_existing_domain(game: str, domain: str, detail_path: str | None, output_mode: str, config_path: Path | None) -> dict[str, Any]:
    started = time.perf_counter()
    config, profile, db, snapshot = load_context(game, config_path)
    try:
        _create_engine_tables(db)
        source_signature = _source_stat_signature(profile, game)
        source_metrics: dict[str, Any] = {}
        if domain == "loot":
            data, provider, source_metrics = _run_loot_domain(config_path, config, profile, snapshot, db, source_signature)
        else:
            data, provider = _run_weapon_domain(config, profile, snapshot, db, source_signature)
        if domain == "loot":
            rows = _domain_entity_rows(data, domain)
            id_for = lambda item: str(item.get("technicalId") or item.get("characterRow") or item.get("creatureId") or item.get("entityId") or "")
            quality = data.get("qa", {})
        else:
            rows = _domain_entity_rows(data, domain)
            id_for = lambda item: str(item.get("technicalId") or item.get("id") or "")
            quality = data.get("qualityGate", {})
        known_packages = _indexed_packages(db, str(snapshot["snapshot_id"]))
        previous = _domain_baseline_rows(db, str(snapshot["snapshot_id"]), game, domain)
        normalizer = _domain_normalizer_fingerprint(config, domain)
        now = datetime.now(timezone.utc).isoformat(timespec="seconds")
        entities = []
        changes = []
        unknown_packages: set[str] = set()
        for item in rows:
            entity_id = id_for(item)
            if not entity_id:
                continue
            envelope = staging_envelope(entity_id, item, {"domain": {"kind": "derived_deterministically", "status": "present", "rule": f"existing v1 {domain} normalizer"}})
            references = _record_references(item)
            unknown_for_item = sorted(references - known_packages)
            unknown_packages.update(unknown_for_item)
            envelope.update({"category": domain, "status": "partial" if quality.get("pass") is False else "verified_sample", "availability": {"status": "present_in_files", "runtime_status": "unknown"}, "source": {"provider": "cue4parse", "snapshotId": snapshot["snapshot_id"], "sourceStatSignature": source_signature, "packages": sorted(references), "unknownPackages": unknown_for_item}})
            semantic_hash = digest_json({"data": item, "normalizer": normalizer, "snapshot": snapshot["snapshot_id"]})
            envelope["semanticSha256"] = semantic_hash
            _upsert_baseline(db, (snapshot["snapshot_id"], game, entity_id, domain, REGISTRY_VERSION, normalizer, semantic_hash, envelope["status"], canonical_json(envelope), canonical_json(envelope["fieldProvenance"]), now))
            before = previous.get(entity_id)
            if before is None:
                changes.append({"id": entity_id, "change": "new"})
            elif digest_json(before.get("data")) != digest_json(item):
                changes.append({"id": entity_id, "change": "modified", "fields": _value_diff(before.get("data"), item, "data")})
            entities.append({"id": entity_id, "status": envelope["status"], "semantic_sha256": semantic_hash})
        db.commit()
        elapsed_ms = int((time.perf_counter() - started) * 1000)
        output = {"schema": DATA_SCHEMA, "game": game, "domain": domain, "provider": "cue4parse", "snapshot": snapshot_public(snapshot), "status": "partial" if quality.get("pass") is False or len(entities) != len(rows) else "executed", "summary": {**data.get("summary", {}), "entities_discovered": len(rows), "entities_processed": len(entities), "unresolved_reference_packages": len(unknown_packages)}, "metrics": {"elapsed_ms": elapsed_ms, "entities_discovered": len(rows), "entities_processed": len(entities), "packages_exported": source_metrics.get("packages_exported", len(provider.packages_written)), "packages_reused": source_metrics.get("packages_reused", len(provider.packages_reused)), "materialized_bytes": source_metrics.get("materialized_bytes", provider.bytes_written), "cache_bytes_reused": source_metrics.get("cache_bytes_reused", provider.bytes_reused)}, "quality": quality, "unknown_packages": sorted(unknown_packages), "changes": {"new": sum(item["change"] == "new" for item in changes), "changed": sum(item["change"] == "modified" for item in changes), "unchanged": len(entities) - len(changes), "items": changes}, "entities": entities, "data": data}
        if output_mode == "full" and detail_path is None:
            detail_path = f"phase3g/{domain}-{uuid.uuid4().hex}.json"
        if detail_path:
            _write_detail(config, detail_path, output)
        return _summarize_domain_output(output, output_mode, detail_path)
    finally:
        db.close()


def extract_all_domains(game: str, *, detail_path: str | None = None, output_mode: str = "summary", config_path: Path | None = None) -> dict[str, Any]:
    if game == "grounded1":
        discovered = discover_creature_ids(game, config_path).get("ids", [])
        if not discovered:
            raise RuntimeError("No Maine creature rows were discovered in the active snapshot.")
        target = detail_path or (f"phase3g/grounded1-creatures-{uuid.uuid4().hex}.json" if output_mode == "full" else None)
        result = extract(game, discovered, provider_name="cue4parse", detail_path=target, output_mode=output_mode, config_path=config_path)
        return {"game": game, "status": result.get("status", "partial"), "domains": [{"domain": "creature_combat_evidence", **result}]}
    if game != "grounded2":
        raise ValueError("game must be grounded1 or grounded2")
    target = detail_path or (f"phase3g/grounded2-v1-full-{uuid.uuid4().hex}.json" if output_mode == "full" else None)
    creature_result = extract_v1_full(provider_name="cue4parse", detail_path=target, config_path=config_path)
    for group in creature_result.get("dependencies", {}).get("groups", {}).values():
        group.pop("samples", None)
    domain_result = extract_domain(game, "all", output_mode=output_mode, config_path=config_path)
    domains = [{"domain": "creature_variants", **creature_result}, *domain_result.get("domains", [])]
    status = "partial" if creature_result.get("status") != "executed" or domain_result.get("status") != "executed" else "executed"
    return {"game": game, "status": status, "domains": domains}


def extract_domain(game: str, domain: str, *, detail_path: str | None = None, output_mode: str = "summary", config_path: Path | None = None) -> dict[str, Any]:
    """Run a permanently registered v1 domain adapter through the active direct reader."""
    if game != "grounded2" or domain not in ("buggies", "loot", "weapons", "all"):
        raise ValueError("Supported domain adapters: grounded2 buggies, loot, weapons, all")
    if domain in ("loot", "weapons"):
        return _extract_existing_domain(game, domain, detail_path, output_mode, config_path)
    if domain == "all":
        outputs = [extract_domain(game, name, detail_path=None, output_mode=output_mode, config_path=config_path) for name in ("buggies", "loot", "weapons")]
        return {"game": game, "status": "partial" if any(item.get("status") != "executed" for item in outputs) else "executed", "domains": outputs}
    started = time.perf_counter()
    config, active_profile, db, snapshot = load_context(game, config_path)
    try:
        _create_engine_tables(db)
        snapshot_id = str(snapshot["snapshot_id"])
        known = _indexed_packages(db, snapshot_id)
        source_signature = _source_stat_signature(active_profile, game)
        provider = Cue4ParseProvider(active_profile, game, snapshot, source_signature, known)
        seeds = {path for path in known if path.endswith("/DA_BuggyBuffing")}
        if len(seeds) != 1:
            raise RuntimeError(f"Expected one indexed DA_BuggyBuffing seed; found {len(seeds)}")
        core = _load_v1_core(config)
        pending = set(seeds)
        errors: list[dict[str, Any]] = []
        result: dict[str, Any] = {}
        unresolved_packages: set[str] = set()
        unknown: set[str] = set()
        for _ in range(MAX_DEPENDENCY_ROUNDS + 1):
            report = provider.ensure_packages(pending) if pending else {"errors": []}
            errors.extend(report.get("errors", []))
            extractor = core.G2Extractor(provider.cache_root, core.Logger(quiet=True))
            result = extractor.extract_buggies()
            references = _record_references(result)
            resolvable, unknown = _known_reference_partition(references, known)
            tracked = provider.packages_written | provider.packages_reused
            unresolved_packages = resolvable - tracked
            pending = _next_dependency_batch(unresolved_packages, 0)
            if not pending:
                break
        unknown_refs = sorted(unknown)
        _invalidate_missing_caches(extractor)
        result = extractor.extract_buggies()
        entity_rows = result.get("buggies", []) if isinstance(result.get("buggies"), list) else []
        previous = _domain_baseline_rows(db, snapshot_id, game, domain)
        fingerprint = _normalizer_fingerprint(config)
        now = datetime.now(timezone.utc).isoformat(timespec="seconds")
        entity_summaries = []
        change_items = []
        for item in entity_rows:
            identity = item.get("identity", {}) if isinstance(item, dict) else {}
            entity_id = identity.get("characterRow")
            if not isinstance(entity_id, str) or not entity_id:
                continue
            quality = item.get("quality", {})
            unresolved = sorted(key for key, value in quality.items() if value is False)
            status = "partial" if unresolved else "verified_sample"
            envelope = staging_envelope(entity_id, item, {"domain": {"kind": "derived_deterministically", "status": "present", "rule": "v1:G2Extractor.extract_buggies"}})
            item_packages = sorted(set(seeds) | _record_references(item))
            envelope.update({"category": domain, "status": status, "availability": {"status": "present_in_files", "runtime_status": "unknown", "reason": "package records do not prove survival availability"}, "source": {"provider": "cue4parse", "snapshotId": snapshot_id, "sourceStatSignature": source_signature, "packages": item_packages, "unknownPackages": unknown_refs, "dependencyErrors": errors}})
            semantic_hash = digest_json({"data": item, "snapshot": snapshot_id, "normalizer": fingerprint})
            envelope["semanticSha256"] = semantic_hash
            _upsert_baseline(db, (snapshot_id, game, entity_id, domain, REGISTRY_VERSION, fingerprint, semantic_hash, status, canonical_json(envelope), canonical_json(envelope["fieldProvenance"]), now))
            entity_summaries.append({"id": entity_id, "status": status, "unresolved_quality": unresolved})
            before = previous.get(entity_id)
            if before is None:
                change_items.append({"id": entity_id, "change": "new"})
            elif digest_json(before.get("data")) != digest_json(item):
                change_items.append({"id": entity_id, "change": "modified", "fields": _value_diff(before.get("data"), item, "data")})
        db.commit()
        elapsed_ms = int((time.perf_counter() - started) * 1000)
        output = {"schema": DATA_SCHEMA, "game": game, "domain": domain, "snapshot": snapshot_public(snapshot), "status": "partial" if errors or unknown_refs or unresolved_packages or any(item["status"] != "verified_sample" for item in entity_summaries) else "executed", "summary": {"entities_discovered": result.get("buggyCount", len(entity_rows)), "entities_processed": len(entity_summaries), "quality": result.get("quality", {}), "unresolved_references": len(unknown_refs), "unresolved_packages": len(unresolved_packages), "dependency_errors": len(errors)}, "metrics": {"elapsed_ms": elapsed_ms, "packages_exported": len(provider.packages_written), "packages_reused": len(provider.packages_reused), "materialized_bytes": provider.bytes_written, "cache_bytes_reused": provider.bytes_reused}, "changes": {"new": sum(item["change"] == "new" for item in change_items), "changed": sum(item["change"] == "modified" for item in change_items), "unchanged": len(entity_summaries) - len(change_items), "items": change_items}, "entities": entity_summaries, "errors": errors, "unknown_references": unknown_refs}
        if output_mode == "full" and detail_path is None:
            detail_path = f"phase3g/{domain}-{uuid.uuid4().hex}.json"
        if detail_path:
            _write_detail(config, detail_path, {**output, "data": result})
        return _summarize_domain_output(output, output_mode, detail_path)
    finally:
        db.close()


def extract_v1_full(*, provider_name: str = "cue4parse", detail_path: str | None = None, config_path: Path | None = None) -> dict[str, Any]:
    """Run the unchanged full G2 v1 normalizer over selectively materialized CUE4Parse packages."""
    game = "grounded2"
    config, profile, db, snapshot = load_context(game, config_path)
    started = time.perf_counter()
    try:
        source_signature = _source_stat_signature(profile, game) if provider_name == "cue4parse" else "historical-fmodel"
        if provider_name == "cue4parse":
            scratch = Path(str(config["readerProfiles"]["g2"]["scratchRoot"])).expanduser()
            cached_file = _find_cached_full_input(scratch, _full_input_fingerprint(config, source_signature, str(snapshot["snapshot_id"])), str(snapshot["snapshot_id"]))
            if cached_file is not None:
                cached = json.loads(cached_file.read_text(encoding="utf-8"))
                if cached.get("provider") == "cue4parse" and cached.get("snapshot", {}).get("id") == snapshot["snapshot_id"]:
                    stored_target = str(cached_file.relative_to(scratch))
                    target = detail_path or stored_target
                    if detail_path and detail_path != stored_target:
                        _write_detail(config, detail_path, cached)
                        copied_file = scratch / detail_path
                        sidecar = copied_file.with_suffix(".meta.json")
                        sidecar.write_text(json.dumps({"fingerprint": _full_input_fingerprint(config, source_signature, str(snapshot["snapshot_id"])), "snapshot_id": snapshot["snapshot_id"], "sha256": hashlib.sha256(copied_file.read_bytes()).hexdigest()}, separators=(",", ":")), encoding="utf-8")
                        os.chmod(sidecar, 0o600)
                    compact = {key: value for key, value in cached.items() if key != "data"}
                    compact["dependencies"] = _compact_dependency_summary(cached["dependencies"])
                    compact["detail_path"] = target
                    compact["cache"] = {"full_result_hit": True, "cached_bytes": cached_file.stat().st_size, "lookup_elapsed_ms": int((time.perf_counter() - started) * 1000)}
                    return compact
        known = _indexed_packages(db, str(snapshot["snapshot_id"])) if provider_name == "cue4parse" else None
        provider: AssetProvider = (Cue4ParseProvider(profile, game, snapshot, source_signature, known)
                                   if provider_name == "cue4parse" else FModelProvider(Path(str(config["paths"]["fmodelExportsG2"])).expanduser()))
        core = _load_v1_core(config)
        requested: set[str] = set()
        errors: list[dict[str, Any]] = []
        seen_batches: set[str] = set()
        result: dict[str, Any] = {}
        rounds = 0
        unresolved: set[str] = set()
        deferred: set[str] = set()
        max_rounds = MAX_DEPENDENCY_ROUNDS if provider_name == "cue4parse" else 1
        for rounds in range(1, max_rounds + 1):
            # v1 performs filesystem enumeration for global tables, asset-name
            # searches and encounter proximity. Populate table packages first,
            # then follow serialized references discovered by its unchanged rules.
            if provider_name == "cue4parse" and rounds == 1:
                seeds = {p for p in known if any(token in p.casefold() for token in ("/datatable", "/datatables/", "/table_"))}
                requested.update(sorted(seeds)[:MAX_DEPENDENCIES])
            pending = requested - (provider.packages_written | provider.packages_reused) if isinstance(provider, Cue4ParseProvider) else set()
            while pending:
                batch = set(sorted(pending)[:MAX_PROVIDER_BATCH])
                report = provider.ensure_packages(batch)
                errors.extend(report.get("errors", []))
                pending -= batch
            normalizer_root = provider.cache_root if isinstance(provider, Cue4ParseProvider) else provider.content_root
            extractor = core.G2Extractor(normalizer_root, core.Logger(quiet=True))
            result = extractor.extract_bestiary(include_buggies=False)
            refs = _record_references(result)
            resolvable = refs & known if known is not None else set()
            unresolved = refs - known if known is not None else set()
            missing = {p for p in resolvable if isinstance(provider, Cue4ParseProvider) and not provider.package_file(p).is_file()}
            next_batch = _next_dependency_batch(missing, len(requested))
            signature = digest_json(sorted(next_batch))
            if not next_batch or signature in seen_batches:
                deferred.update(missing - next_batch)
                break
            seen_batches.add(signature)
            requested.update(next_batch)
            if rounds == max_rounds:
                deferred.update(missing)
        refs = _record_references(result)
        materialized = {p for p in known or set() if provider.package_file(p).is_file()} if isinstance(provider, Cue4ParseProvider) else set()
        closure = _dependency_closure_status(known or set(), materialized, refs, requested,
                                             rounds=rounds, max_rounds=max_rounds,
                                             max_dependencies=MAX_DEPENDENCIES)
        unresolved = set(closure["unavailable"])
        deferred.update(closure["pending"])
        snap = snapshot_public(snapshot)
        summary = result.get("summary", {})
        creatures = result.get("creatures", []) if isinstance(result.get("creatures"), list) else []
        variant_fields = ("encounterVariants", "contextVariants", "summonedVariants", "technicalVariants")
        output = {
            "schema": "aphidex-v1-full-data-engine-v1", "game": game,
            "snapshot": snap, "provider": provider.name,
            "status": "partial" if errors or unresolved or deferred or summary.get("attacksUnresolved", 0) or summary.get("unresolvedBestiaryToCharacter", 0) else "executed",
            "summary": {"normalizer": core.VERSION, "bestiary_rows": summary.get("bestiaryRows", 0),
                "creatures": len(creatures), "encounter_variants": sum(len(c.get("encounterVariants", []) or []) for c in creatures),
                "context_variants": sum(len(c.get("contextVariants", []) or []) for c in creatures),
                "summoned_variants": sum(len(c.get("summonedVariants", []) or []) for c in creatures),
                "technical_variants": sum(len(c.get("technicalVariants", []) or []) for c in creatures),
                "bosses_with_phases": summary.get("bossesWithStructuredPhases", 0),
                "attacks_resolved": summary.get("attacksResolved", 0), "attacks_total": summary.get("attacksTotal", 0),
                "variant_attacks_resolved": sum(summary.get(k, 0) for k in ("encounterVariantAttacksResolved", "contextVariantAttacksResolved", "summonedVariantAttacksResolved")),
                "spawn_references": summary.get("spawnReferencesDetected", 0),
                "unresolved_references": len(unresolved), "deferred_dependencies": len(deferred),
                "dependency_errors": len(errors), "dependency_rounds": rounds},
            "metrics": {"elapsed_ms": int((time.perf_counter()-started)*1000), "packages_requested": len(requested),
                "packages_exported": len(getattr(provider, "packages_written", set())), "packages_reused": len(getattr(provider, "packages_reused", set())),
                "materialized_bytes": getattr(provider, "bytes_written", 0), "cache_bytes_reused": getattr(provider, "bytes_reused", 0)},
            "dependencies": {"unavailable_packages": sorted(unresolved), "deferred_packages": sorted(deferred),
                             "closure": closure, "errors": errors},
            "data": result,
        }
        target = detail_path or f"phase3e/v1-full-{snapshot['snapshot_id']}-{uuid.uuid4().hex[:8]}.json"
        _write_detail(config, target, output)
        if provider_name == "cue4parse":
            full_file = Path(str(config["readerProfiles"]["g2"]["scratchRoot"])) / target
            fingerprint = _full_input_fingerprint(config, _source_stat_signature(profile, game), str(snapshot["snapshot_id"]))
            sidecar = full_file.with_suffix(".meta.json")
            sidecar.write_text(json.dumps({"fingerprint": fingerprint, "snapshot_id": snapshot["snapshot_id"], "sha256": hashlib.sha256(full_file.read_bytes()).hexdigest()}, separators=(",", ":")), encoding="utf-8")
            os.chmod(sidecar, 0o600)
        compact = {key: value for key, value in output.items() if key != "data"}
        compact["dependencies"] = _compact_dependency_summary(output["dependencies"])
        compact["detail_path"] = target
        return compact
    finally:
        db.close()


def _format_extraction_output(output: dict[str, Any], mode: str, detail_path: str | None) -> dict[str, Any]:
    entities = output.get("entities", [])
    summaries = [{"id": item.get("entityId", item.get("id")), "status": item.get("status"), "reason": item.get("reason"), "semantic_sha256": item.get("semanticSha256"), "fields": {key: value["status"] for key, value in item.get("fieldProvenance", {}).items()}, "missing_fields": [key for key, value in item.get("fieldProvenance", {}).items() if value["status"] not in ("present", "not_applicable", "absent_confirmed")], "source_packages": len(item.get("source", {}).get("packages", []))} for item in entities]
    compact = {key: value for key, value in output.items() if key != "entities"}
    if mode == "entity":
        compact.pop("changes", None)
        compact["entity"] = entities[0] if entities else None
    elif mode == "changes":
        prior = output.get("changes", {})
        compact["changes"] = {key: value for key, value in prior.items() if key != "entity_ids"}
        compact["changes"].pop("entity_ids", None)
    elif mode == "full":
        compact["detail_path"] = detail_path
    else:
        compact.pop("changes", None)
    for _ in range(3):
        if "metrics" in compact:
            compact["metrics"]["cli_output_bytes"] = len(json.dumps(compact, ensure_ascii=False, separators=(",", ":")).encode()) + 1
    return compact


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
    extract_parser.add_argument("--output", choices=("summary", "changes", "entity", "full"), default="summary")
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
    domain_parser = sub.add_parser("extract-domain", help="Run an existing audited domain normalizer.")
    domain_parser.add_argument("game", choices=("grounded2",))
    domain_parser.add_argument("domain", choices=("buggies", "loot", "weapons", "all"))
    domain_parser.add_argument("--out", help="Write full domain output under local reader scratch.")
    domain_parser.add_argument("--output", choices=("summary", "changes", "full"), default="summary")
    all_parser = sub.add_parser("extract-all", help="Run all currently supported semantic domains for a game.")
    all_parser.add_argument("game", choices=("grounded1", "grounded2"))
    all_parser.add_argument("--out", help="Write detailed results under local reader scratch.")
    all_parser.add_argument("--output", choices=("summary", "changes", "full"), default="summary")
    full_parser = sub.add_parser("extract-v1-full", help="Run the complete existing G2 v1 normalizer through CUE4Parse.")
    full_parser.add_argument("--provider", choices=("cue4parse", "fmodel"), default="cue4parse")
    full_parser.add_argument("--out", help="Write full normalized output under local reader scratch.")
    localization_parser = sub.add_parser("localization", help="Discover and resolve localized text by technical identity.")
    localization_parser.add_argument("localization_args", nargs=argparse.REMAINDER)
    args = parser.parse_args(argv)
    try:
        if args.command == "localization":
            import localization_engine
            return localization_engine.main(args.localization_args)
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
            result = extract(args.game, ids, provider_name=args.provider, force=args.refresh, detail_path=args.out, output_mode=args.output)
        elif args.command == "coverage":
            result = coverage(args.game)
        elif args.command == "inspect":
            result = inspect(args.game, args.entity_id, [x.strip() for x in args.fields.split(",") if x.strip()], args.provenance, detail_path=args.out)
        elif args.command == "extract-domain":
            result = extract_domain(args.game, args.domain, detail_path=args.out, output_mode=args.output)
        elif args.command == "extract-all":
            result = extract_all_domains(args.game, detail_path=args.out, output_mode=args.output)
        elif args.command == "extract-v1-full":
            result = extract_v1_full(provider_name=args.provider, detail_path=args.out)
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
