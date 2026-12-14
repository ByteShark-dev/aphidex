#!/usr/bin/env python3
"""Direct, snapshot-scoped Unreal localization extraction through CUE4Parse."""
from __future__ import annotations

import hashlib
import json
import os
import re
import sqlite3
import subprocess
import sys
import time
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import data_engine
import phase2
import storage_budget
from shared_extraction_core import canonical_json, digest_json

ROOT = Path(__file__).resolve().parents[2]
SCHEMA_VERSION = "aphidex-localization-v2"
STRING_BUNDLE_RESOLVER_VERSION = "obsidian-string-table-bundle-v2"
RESOLUTION_SEMANTICS_VERSION = "bundle-culture-availability-v1"
MAX_PACKAGES = 250
MAX_RESOLVE_REQUESTS = 100_000
SUPPORTED_SOURCE_TERMS = re.compile(
    r"bestiary|characterdata|allitems|globalitemdata|status|abilit|creature|item|weapon|armor|armour|amulet|trinket|recipe|craft|consum|material|buggy|event|reward|spawn|wave|raid|location|map|quest|research|mutat|resource|keyitem|workbench|upgrade|hatch|incubat|playground|stringtable",
    re.IGNORECASE,
)
EXCLUDED_SOURCE_TERMS = re.compile(r"oneshots?|(?:^|_)audio(?:_|\.)|table_ui_audio", re.IGNORECASE)
SEED_PACKAGE_TAILS = (
    "Table_Bestiary",
    "Table_CharacterData",
    "Table_AllItems",
    "GlobalItemData",
    "Table_StatusEffects",
)
PRIORITY_LOCALES = ("en", "es", "es-MX", "es-ES", "ru", "pt-BR")
STRING_BUNDLE_TAGS = {
    "arsa": "ar-SA", "dede": "de-DE", "en": "en-generic", "enus": "en",
    "eses": "es-ES", "esmx": "es-MX", "frfr": "fr-FR", "itit": "it-IT",
    "jajp": "ja-JP", "kokr": "ko-KR", "plpl": "pl-PL", "ptbr": "pt-BR",
    "ruru": "ru", "thth": "th-TH", "trtr": "tr-TR", "zhch": "zh-CN", "zhtw": "zh-TW",
}


def _now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def _local_root(profile: dict[str, Any], snapshot: sqlite3.Row, signature: str) -> Path:
    root = Path(str(profile["readerProfiles"]["g1" if snapshot["game"] == "grounded1" else "g2"]["scratchRoot"])).expanduser().resolve()
    target = root / "data-engine" / "localization" / str(snapshot["snapshot_id"]) / signature[:20]
    target.mkdir(parents=True, exist_ok=True, mode=0o700)
    if not os.name == "nt":
        target.chmod(0o700)
    return target


def _private_write(path: Path, value: str | bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    if not os.name == "nt":
        path.parent.chmod(0o700)
    data = value.encode("utf-8") if isinstance(value, str) else value
    with path.open("xb") as stream:
        stream.write(data)
        stream.flush()
        os.fsync(stream.fileno())
    if not os.name == "nt":
        path.chmod(0o600)


def _source_signature(config: dict[str, Any], snapshot: sqlite3.Row) -> str:
    return digest_json({
        "schema": SCHEMA_VERSION,
        "snapshot": snapshot["snapshot_id"],
        "sourceFingerprint": snapshot["source_fingerprint"],
        "containerAndMappingStat": data_engine._source_stat_signature(config, str(snapshot["game"])),
        "readerAssemblySha256": _file_hash(ROOT / "tool/game-reader-poc/bin/Debug/net10.0/GameReaderPoc.dll"),
    })


def _file_hash(path: Path) -> str | None:
    if not path.is_file():
        return None
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _profile_name(game: str) -> str:
    return "g1" if game == "grounded1" else "g2"


def _run_reader(profile: dict[str, Any], command: list[str], capture_path: Path | None = None) -> subprocess.CompletedProcess[str]:
    result = phase2._run_reader(profile, command, capture_path)
    if result.returncode != 0:
        detail = result.stderr.strip().splitlines()[-1] if result.stderr.strip() else "reader returned a nonzero exit code"
        raise RuntimeError(f"CUE4Parse localization command failed ({result.returncode}): {detail}")
    return result


def _create_tables(db: sqlite3.Connection) -> None:
    db.executescript("""
        CREATE TABLE IF NOT EXISTS localization_resources (
            snapshot_id TEXT NOT NULL, game TEXT NOT NULL, resource_path TEXT NOT NULL,
            culture TEXT, resource_kind TEXT NOT NULL, size_bytes INTEGER NOT NULL,
            sha256 TEXT NOT NULL, recorded_at TEXT NOT NULL,
            PRIMARY KEY(snapshot_id, resource_path, sha256)
        );
        CREATE INDEX IF NOT EXISTS localization_resources_snapshot
            ON localization_resources(snapshot_id, culture, resource_kind);
        CREATE TABLE IF NOT EXISTS localization_texts (
            snapshot_id TEXT NOT NULL, game TEXT NOT NULL, branch TEXT NOT NULL,
            build_id TEXT NOT NULL, entity_id TEXT NOT NULL, entity_kind TEXT NOT NULL,
            source_package TEXT NOT NULL, source_row TEXT NOT NULL, field_path TEXT NOT NULL,
            identity_kind TEXT NOT NULL, identity_sha256 TEXT NOT NULL,
            namespace TEXT, text_key TEXT, table_id TEXT, table_name TEXT,
            source_text TEXT, requested_culture TEXT NOT NULL, resolved_culture TEXT,
            resolved_text TEXT, origin TEXT, resolution_status TEXT NOT NULL,
            extraction_signature TEXT NOT NULL, created_at TEXT NOT NULL,
            PRIMARY KEY(snapshot_id, source_package, source_row, field_path,
                        identity_sha256, requested_culture)
        );
        CREATE INDEX IF NOT EXISTS localization_texts_entity
            ON localization_texts(game, snapshot_id, entity_id, requested_culture);
        CREATE INDEX IF NOT EXISTS localization_texts_identity
            ON localization_texts(game, snapshot_id, identity_sha256, requested_culture);
        CREATE TABLE IF NOT EXISTS localization_string_values (
            snapshot_id TEXT NOT NULL, game TEXT NOT NULL, identity_sha256 TEXT NOT NULL,
            requested_culture TEXT NOT NULL, resolved_culture TEXT NOT NULL,
            resource_path TEXT NOT NULL, resource_sha256 TEXT NOT NULL,
            resolved_text TEXT NOT NULL, origin TEXT NOT NULL, extraction_signature TEXT NOT NULL,
            table_context TEXT NOT NULL DEFAULT '', bundle_release TEXT NOT NULL DEFAULT '',
            created_at TEXT NOT NULL,
            PRIMARY KEY(snapshot_id, identity_sha256, requested_culture)
        );
        CREATE INDEX IF NOT EXISTS localization_string_values_resource
            ON localization_string_values(snapshot_id, resource_path, requested_culture);
        CREATE TABLE IF NOT EXISTS localization_runtime_values (
            snapshot_id TEXT NOT NULL, game TEXT NOT NULL, branch TEXT NOT NULL, build_id TEXT NOT NULL,
            platform TEXT NOT NULL, requested_culture TEXT NOT NULL, effective_culture TEXT NOT NULL,
            identity_sha256 TEXT NOT NULL, table_id TEXT NOT NULL, string_id TEXT NOT NULL,
            resolved_text TEXT, resolution_status TEXT NOT NULL, request_sha256 TEXT NOT NULL,
            output_sha256 TEXT NOT NULL, captured_at_utc TEXT NOT NULL, imported_at_utc TEXT NOT NULL,
            PRIMARY KEY(snapshot_id, platform, requested_culture, effective_culture, identity_sha256)
        );
        CREATE INDEX IF NOT EXISTS localization_runtime_values_identity
            ON localization_runtime_values(snapshot_id, identity_sha256, requested_culture);
        CREATE TABLE IF NOT EXISTS localization_runs (
            run_id TEXT PRIMARY KEY, snapshot_id TEXT NOT NULL, game TEXT NOT NULL,
            branch TEXT NOT NULL, build_id TEXT NOT NULL, scope_sha256 TEXT NOT NULL,
            cultures_json TEXT NOT NULL, status TEXT NOT NULL, complete INTEGER NOT NULL,
            packages_discovered INTEGER NOT NULL, packages_processed INTEGER NOT NULL,
            entities_discovered INTEGER NOT NULL, identities_discovered INTEGER NOT NULL,
            strings_resolved INTEGER NOT NULL, fallback_count INTEGER NOT NULL,
            unresolved_count INTEGER NOT NULL, ambiguous_count INTEGER NOT NULL,
            packages_reused INTEGER NOT NULL, cache_bytes_reused INTEGER NOT NULL,
            output_bytes INTEGER NOT NULL, elapsed_ms INTEGER NOT NULL, created_at TEXT NOT NULL
        );
    """)
    value_columns = {str(row[1]) for row in db.execute("PRAGMA table_info(localization_string_values)")}
    if "table_context" not in value_columns:
        db.execute("ALTER TABLE localization_string_values ADD COLUMN table_context TEXT NOT NULL DEFAULT ''")
    if "bundle_release" not in value_columns:
        db.execute("ALTER TABLE localization_string_values ADD COLUMN bundle_release TEXT NOT NULL DEFAULT ''")
    db.commit()


def _candidate_packages(db: sqlite3.Connection, snapshot: sqlite3.Row) -> list[str]:
    rows = db.execute(
        "SELECT asset_path FROM snapshot_assets WHERE snapshot_id=? AND lower(asset_path) LIKE '%.uasset'",
        (snapshot["snapshot_id"],),
    ).fetchall()
    candidates: set[str] = set()
    seeds = tuple(seed.casefold() for seed in SEED_PACKAGE_TAILS)
    for row in rows:
        path = str(row[0]).replace("\\", "/")
        base = path.rsplit("/", 1)[-1].removesuffix(".uasset")
        if EXCLUDED_SOURCE_TERMS.search(base):
            continue
        if base.casefold().startswith("table_") and SUPPORTED_SOURCE_TERMS.search(base):
            candidates.add(_indexed_to_virtual(path))
        elif SUPPORTED_SOURCE_TERMS.search(base) and ("stringtable" in base.casefold() or base.casefold() in {"globalitemdata"}):
            candidates.add(_indexed_to_virtual(path))
        elif any(base.casefold() == seed for seed in seeds):
            candidates.add(_indexed_to_virtual(path))
    priorities = sorted(
        (path for path in candidates if any(path.casefold().endswith("/" + seed) for seed in seeds)),
        key=str.casefold,
    )
    remainder = sorted(candidates - set(priorities), key=str.casefold)
    return (priorities + remainder)[:MAX_PACKAGES]


def _cached_references(db: sqlite3.Connection, snapshot: sqlite3.Row, package_count: int) -> list[dict[str, Any]]:
    complete_run = db.execute(
        """SELECT 1 FROM localization_runs WHERE snapshot_id=? AND complete=1
           AND packages_discovered=? AND packages_processed=? ORDER BY created_at DESC LIMIT 1""",
        (snapshot["snapshot_id"], package_count, package_count),
    ).fetchone()
    if not complete_run:
        return []
    rows = db.execute(
        """SELECT DISTINCT entity_id,entity_kind,source_package,source_row,field_path,
                  identity_kind,namespace,text_key,table_id,table_name,source_text,identity_sha256
           FROM localization_texts WHERE snapshot_id=?
           ORDER BY source_package,source_row,field_path""",
        (snapshot["snapshot_id"],),
    ).fetchall()
    return [{
        "entity_id": row["entity_id"], "entity_kind": row["entity_kind"],
        "source_package": row["source_package"], "source_row": row["source_row"],
        "field_path": row["field_path"], "identity_kind": row["identity_kind"],
        "namespace": row["namespace"], "key": row["text_key"], "table_id": row["table_id"],
        "table_name": row["table_name"], "source_text": row["source_text"],
        "identity_sha256": row["identity_sha256"],
    } for row in rows]


def _indexed_to_virtual(path: str) -> str:
    normalized = path.replace("\\", "/")
    if "/Content/" in normalized:
        normalized = normalized.split("/Content/", 1)[1]
    normalized = normalized.removesuffix(".uasset")
    return "/Game/" + normalized.lstrip("/")


def _string_bundle_assets(db: sqlite3.Connection, snapshot: sqlite3.Row) -> dict[str, list[dict[str, Any]]]:
    """Return every indexed culture/release bundle; bundle ID indices are scoped to each asset."""
    rows = db.execute(
        "SELECT asset_path FROM snapshot_assets WHERE snapshot_id=? AND lower(asset_path) LIKE '%/localized/%/text/text_%.uasset'",
        (snapshot["snapshot_id"],),
    ).fetchall()
    matches: dict[str, list[dict[str, Any]]] = {}
    for row in rows:
        path = str(row[0]).replace("\\", "/")
        match = re.search(r"/Exported/(BaseGame|Release_(\d+(?:_\d+)*))/Localized/([a-z]{2,4})/Text/Text_\3\.uasset$", path, re.IGNORECASE)
        if not match:
            continue
        release = match.group(1)
        resource_culture = match.group(3).lower()
        locale = STRING_BUNDLE_TAGS.get(resource_culture)
        if locale is None:
            continue
        if snapshot["game"] == "grounded1" and release.casefold() != "basegame":
            continue
        if snapshot["game"] == "grounded2" and not release.casefold().startswith("release_"):
            continue
        version = tuple(int(part) for part in (match.group(2) or "0").split("_"))
        matches.setdefault(locale, []).append({
            "package": _indexed_to_virtual(path), "bundle_release": release,
            "release_order": version, "resource_tag": resource_culture,
        })
    for candidates in matches.values():
        candidates.sort(key=lambda item: (item["release_order"], item["resource_tag"], item["package"]))
    # G1 has both generic English and en-US packages. Keep both discoverable, but do not
    # silently merge the generic package into the requested en-US culture.
    return matches


def _index_string_bundle(exports: Any) -> dict[str, Any]:
    """Index IDs in one StringTableBundleSet while retaining its local table-key context."""
    if not isinstance(exports, list):
        return {"entries": {}, "ambiguous": [], "table_keys": {}}
    bundle = next((item for item in exports if isinstance(item, dict) and item.get("Type") == "StringTableBundleSet"), None)
    if not bundle:
        return {"entries": {}, "ambiguous": [], "table_keys": {}}
    tables = (bundle.get("Properties") or {}).get("StringTables")
    if not isinstance(tables, list):
        return {"entries": {}, "ambiguous": [], "table_keys": {}}
    lookup: dict[tuple[str, str], dict[str, str]] = {}
    duplicates: set[tuple[str, str]] = set()
    table_keys: dict[str, str] = {}
    for table_id, table in enumerate(tables, start=1):
        table_key = str(table.get("Key") or "") if isinstance(table, dict) else ""
        table_keys[str(table_id)] = table_key
        value = table.get("Value") if isinstance(table, dict) else None
        entries = value.get("Entries") if isinstance(value, dict) else None
        if not isinstance(entries, list):
            continue
        for entry in entries:
            item = entry.get("Value") if isinstance(entry, dict) else None
            if not isinstance(item, dict) or item.get("ID") is None:
                continue
            identity = (str(table_id), str(item["ID"]))
            text = item.get("DefaultText")
            if not isinstance(text, str) or not text:
                continue
            candidate = {"table_key": table_key, "text": text}
            if identity in lookup and lookup[identity] != candidate:
                duplicates.add(identity)
            else:
                lookup[identity] = candidate
    for identity in duplicates:
        lookup.pop(identity, None)
    return {
        "entries": [{"table_id": k[0], "string_id": k[1], **v} for k, v in lookup.items()],
        "ambiguous": [{"table_id": k[0], "string_id": k[1], "table_key": table_keys.get(k[0], "")} for k in duplicates],
        "table_keys": table_keys,
    }


def _select_bundle_value(
    matches: list[tuple[tuple[int, ...], dict[str, Any], dict[str, Any], dict[str, Any]]],
) -> tuple[str, tuple[tuple[int, ...], dict[str, Any], dict[str, Any], dict[str, Any]] | None, set[str]]:
    if not matches:
        return "missing", None, set()
    contexts = {str(item[2].get("table_key") or "") for item in matches}
    ordered = sorted(matches, key=lambda item: (item[0], item[1]["package"]))
    newest = [item for item in ordered if item[0] == ordered[-1][0]]
    if len(contexts) != 1 or any(item[2].get("ambiguous") for item in newest):
        return "ambiguous", None, contexts
    return "resolved", ordered[-1], contexts


def _resolve_string_bundles(
    profile: dict[str, Any], snapshot: sqlite3.Row, db: sqlite3.Connection,
    requests: list[dict[str, Any]], locales: list[str], cache_root: Path,
) -> tuple[dict[tuple[str, str], dict[str, Any]], dict[str, Any]]:
    storage_budget.enforce_write_budget()
    started = time.monotonic()
    assets = _string_bundle_assets(db, snapshot)
    selected = {locale: assets[locale] for locale in locales if locale in assets}
    all_assets = [(locale, asset) for locale, values in assets.items() for asset in values]
    selected_resource_count = sum(len(values) for values in selected.values())
    if not all_assets:
        return {}, {"assets_available": [], "assets_exported": 0, "cache_hit": True, "export_bytes": 0, "resolved_identities": 0}

    packages = sorted({asset["package"] for _, asset in all_assets})
    bundle_scope = digest_json({"snapshot": snapshot["snapshot_id"], "source": snapshot["source_fingerprint"], "resolver": STRING_BUNDLE_RESOLVER_VERSION, "packages": packages})[:16]
    package_dir = cache_root / f"string-bundles-{bundle_scope}"
    manifest_path = package_dir / "export-batch.json"
    out_dir = package_dir / "exports"
    assets_file = package_dir / "packages.txt"
    package_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    out_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    if not assets_file.is_file():
        _private_write(assets_file, "\n".join(packages) + "\n")

    expected_files = [out_dir / "Content" / (package.removeprefix("/Game/") + ".json") for package in packages]
    cache_hit = manifest_path.is_file() and all(path.is_file() for path in expected_files)
    if cache_hit:
        package_report = json.loads(manifest_path.read_text(encoding="utf-8"))
    else:
        profile_name = _profile_name(str(snapshot["game"]))
        scratch = Path(str(profile["readerProfiles"][profile_name]["scratchRoot"])).expanduser().resolve()
        _run_reader(profile, ["export-batch", "--profile", profile_name,
                              "--assets-file", str(assets_file.relative_to(scratch)),
                              "--out-dir", str(out_dir.relative_to(scratch)),
                              "--limit", str(max(1, len(packages)))], manifest_path)
        package_report = json.loads(manifest_path.read_text(encoding="utf-8"))
        manifest_path.chmod(0o600)
        if any(item.get("status") not in {"exported", "reused"} for item in package_report.get("packages", [])):
            raise RuntimeError("One or more localized StringTableBundleSet packages could not be read.")

    by_package: dict[str, dict[str, Any]] = {}
    index_cache_hits = 0
    index_bytes_reused = 0
    for package, path in zip(packages, expected_files):
        raw = path.read_bytes()
        checksum = hashlib.sha256(raw).hexdigest()
        index_path = cache_root / "string-bundle-index" / f"{checksum}.json"
        if index_path.is_file():
            lookup = json.loads(index_path.read_text(encoding="utf-8"))
            index_cache_hits += 1
            index_bytes_reused += index_path.stat().st_size
        else:
            exports = json.loads(raw)
            lookup = _index_string_bundle(exports)
            index_path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
            _private_write(index_path, canonical_json(lookup))
        if not lookup.get("entries") and not lookup.get("ambiguous"):
            raise RuntimeError(f"Localized package {package} is not a readable StringTableBundleSet.")
        by_package[package] = {"lookup": lookup, "sha256": checksum, "size_bytes": len(raw)}

    resolved: dict[tuple[str, str], dict[str, Any]] = {}
    resources = [(locale, asset, by_package[asset["package"]]) for locale, asset in all_assets]
    ambiguous_count = 0
    context_conflict_count = 0
    for locale, candidates in selected.items():
        by_identity: dict[tuple[str, str], list[tuple[tuple[int, ...], dict[str, Any], dict[str, Any], dict[str, Any]]]] = {}
        for asset in candidates:
            package = asset["package"]
            cached = by_package[package]
            info = cached["lookup"]
            for entry in info["entries"]:
                pair = (str(entry["table_id"]), str(entry["string_id"]))
                by_identity.setdefault(pair, []).append((asset["release_order"], asset, entry, cached))
            for entry in info.get("ambiguous", []):
                pair = (str(entry["table_id"]), str(entry["string_id"]))
                by_identity.setdefault(pair, []).append((asset["release_order"], asset, {**entry, "text": None, "ambiguous": True}, cached))
        for request in requests:
            if request.get("identityKind") != "string_table_reference":
                continue
            pair = (str(request.get("tableId")), str(request.get("key")))
            matches = by_identity.get(pair, [])
            if not matches:
                continue
            selection, chosen, table_contexts = _select_bundle_value(matches)
            if selection == "ambiguous":
                ambiguous_count += 1
                resolved[(str(request.get("requestId")), locale)] = {
                    "requestId": request.get("requestId"), "identityKind": "string_table_reference",
                    "tableId": pair[0], "key": pair[1], "requestedCulture": locale,
                    "resolvedCulture": None, "value": None, "origin": "obsidian_string_table_bundle",
                    "status": "ambiguous", "tableContext": sorted(table_contexts),
                }
                continue
            assert chosen is not None
            text_versions = {item[2]["text"] for item in matches if item[2].get("text") is not None}
            if len(text_versions) > 1:
                context_conflict_count += 1
            _, asset, entry, cached = chosen
            resolved[(str(request.get("requestId")), locale)] = {
                "requestId": request.get("requestId"), "identityKind": "string_table_reference",
                "tableId": pair[0], "key": pair[1], "requestedCulture": locale,
                "resolvedCulture": locale, "value": entry["text"],
                "origin": "obsidian_string_table_bundle", "status": "resolved",
                "resourcePath": asset["package"],
                "resourceSha256": cached["sha256"], "tableContext": next(iter(table_contexts)),
                "bundleRelease": asset["bundle_release"],
            }
    with db:
        for locale, asset, cached in resources:
            db.execute(
                "INSERT OR IGNORE INTO localization_resources VALUES(?,?,?,?,?,?,?,?)",
                (snapshot["snapshot_id"], snapshot["game"], asset["package"], locale,
                 "string_table_bundle", cached["size_bytes"], cached["sha256"], _now()),
            )
    return resolved, {
        "assets_available": sorted(assets), "assets_exported": 0 if cache_hit else len(packages),
        "selected_resources": selected_resource_count, "all_resources": len(all_assets),
        "cache_hit": cache_hit, "index_cache_hits": index_cache_hits,
        "index_cache_misses": len(packages) - index_cache_hits, "index_bytes_reused": index_bytes_reused,
        "export_bytes": int(package_report.get("totalBytes", 0)) if cache_hit else sum(x["size_bytes"] for x in by_package.values()),
        "resolved_identities": sum(1 for row in resolved.values() if row.get("status") == "resolved"),
        "ambiguous_identities": ambiguous_count, "changed_text_overrides": context_conflict_count,
        "elapsed_ms": int((time.monotonic() - started) * 1000),
    }


def _text_identity(identity_kind: str, namespace: str | None, key: str | None, table_id: str | None, table_name: str | None, source_text: str | None) -> str:
    return digest_json({"kind": identity_kind, "namespace": namespace, "key": key, "tableId": table_id, "tableName": table_name, "sourceText": source_text})


def _discover_text_references(exports: Any, package: str) -> list[dict[str, Any]]:
    found: dict[tuple[str, str, str, str], dict[str, Any]] = {}
    if not isinstance(exports, list):
        return []
    for export in exports:
        if not isinstance(export, dict):
            continue
        rows = export.get("Rows")
        if isinstance(rows, dict):
            for row_name, row in rows.items():
                _walk_text_nodes(row, str(row_name), str(export.get("Type") or "DataTable"), "Rows." + str(row_name), package, found)
        properties = export.get("Properties")
        if isinstance(properties, dict):
            _walk_text_nodes(properties, str(export.get("Name") or ""), str(export.get("Type") or "Object"), "Properties", package, found)
    return list(found.values())


def _walk_text_nodes(value: Any, entity_id: str, entity_type: str, field_path: str, package: str, found: dict[tuple[str, str, str, str], dict[str, Any]]) -> None:
    if isinstance(value, dict):
        lower = {str(key).casefold(): item for key, item in value.items()}
        namespace = _string(lower.get("namespace"))
        key = _string(lower.get("key")) or _string(lower.get("textkey"))
        table_id = _identity_token(lower.get("stringtableid")) or _identity_token(lower.get("tableid"))
        string_id = _identity_token(lower.get("stringid"))
        table_name = _string(lower.get("stringtablename"))
        history = str(lower.get("historytype") or "").casefold()
        source_text = _string(lower.get("sourcestring")) or _string(lower.get("cultureinvariantstring")) or _string(lower.get("source_text"))
        identity_kind = None
        if namespace and key and (history in {"base", "none", "rawtext", "0", "-1"} or source_text is not None):
            identity_kind = "ftext_namespace_key"
        elif table_id and string_id:
            identity_kind = "string_table_reference"
            # Keep Unreal's table identity intact. A StringTable reference is not
            # a locres namespace/key pair unless a concrete asset proves that mapping.
            key = string_id
        if identity_kind and ((namespace and key) or identity_kind == "string_table_reference"):
            path_key = (package, entity_id, field_path, identity_kind)
            found[path_key] = {
                "entity_id": entity_id,
                "entity_kind": _entity_kind(package, entity_type),
                "source_package": package,
                "source_row": entity_id,
                "field_path": field_path,
                "identity_kind": identity_kind,
                "namespace": namespace,
                "key": key,
                "table_id": table_id,
                "table_name": table_name,
                "source_text": source_text,
            }
        for name, child in value.items():
            _walk_text_nodes(child, entity_id, entity_type, field_path + "." + str(name), package, found)
    elif isinstance(value, list):
        for index, child in enumerate(value):
            _walk_text_nodes(child, entity_id, entity_type, f"{field_path}[{index}]", package, found)


def _string(value: Any) -> str | None:
    if isinstance(value, str) and value.strip():
        cleaned = value.strip()
        return None if cleaned.casefold() in {"none", "null"} else cleaned
    return None


def _resolution_status(complete_scan: bool, tallies: dict[str, int], has_references: bool) -> str:
    if not has_references:
        return "failed"
    unresolved = sum(count for status_name, count in tallies.items() if status_name not in {"resolved", "resolved_same_as_source"})
    return "complete" if complete_scan and unresolved == 0 else "partial"


def _correct_bundle_culture_statuses(
    resolved: dict[tuple[str, str], dict[str, Any]], requests: list[dict[str, Any]],
    bundle_cultures: set[str],
) -> None:
    """An absent numeric entry is unresolved when its StringTable culture bundle exists."""
    request_kinds = {str(row.get("requestId")): str(row.get("identityKind")) for row in requests}
    for (request_id, locale), row in resolved.items():
        if (request_kinds.get(request_id) == "string_table_reference"
                and locale in bundle_cultures and row.get("status") == "culture_unavailable"):
            row["status"] = "string_table_reference_unresolved"


def _identity_token(value: Any) -> str | None:
    if isinstance(value, bool):
        return None
    if isinstance(value, (str, int)):
        return _string(str(value))
    return None


def _entity_kind(package: str, table_type: str) -> str:
    name = package.rsplit("/", 1)[-1].casefold()
    if "bestiary" in name or "characterdata" in name or "creature" in name:
        return "creature_or_variant"
    if "status" in name or "effect" in name:
        return "status_effect"
    if any(term in name for term in ("item", "weapon", "armor", "amulet", "trinket", "recipe", "craft", "resource")):
        return "item_or_recipe"
    if any(term in name for term in ("event", "spawn", "wave", "raid", "location", "map", "buggy", "hatch")):
        return "event_or_location"
    return "table_row"


def _load_package_exports(out_dir: Path, package: str) -> Any | None:
    relative = package.removeprefix("/Game/") + ".json"
    path = out_dir / "Content" / relative
    if not path.is_file():
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None


def _make_requests(references: list[dict[str, Any]], locales: list[str]) -> tuple[list[dict[str, Any]], dict[tuple[str, str], str]]:
    unique: dict[str, dict[str, Any]] = {}
    link_map: dict[tuple[str, str], str] = {}
    for ref in references:
        identity = _text_identity(ref["identity_kind"], ref.get("namespace"), ref.get("key"), ref.get("table_id"), ref.get("table_name"), ref.get("source_text"))
        ref["identity_sha256"] = identity
        for locale in locales:
            link_map[(identity, locale)] = identity
        unique.setdefault(identity, {
            "requestId": identity,
            "identityKind": ref["identity_kind"],
            "namespace": ref.get("namespace"),
            "key": ref.get("key"),
            "tableId": ref.get("table_id"),
            "tableName": ref.get("table_name"),
            "sourceText": ref.get("source_text"),
        })
    return list(unique.values()), link_map


def _resolve_batch(profile: dict[str, Any], snapshot: sqlite3.Row, signature: str, requests: list[dict[str, Any]], locales: list[str]) -> tuple[dict[tuple[str, str], dict[str, Any]], bool, int]:
    if not requests or not locales:
        return {}, True, 0
    profile_name = _profile_name(str(snapshot["game"]))
    cache_root = _local_root(profile, snapshot, signature)
    key = digest_json({"requests": requests, "locales": locales})[:20]
    request_file = cache_root / f"requests-{key}.json"
    result_file = cache_root / f"resolved-{key}.json"
    meta_file = cache_root / f"resolved-{key}.sha256"
    if result_file.is_file() and meta_file.is_file() and _file_hash(result_file) == meta_file.read_text(encoding="ascii").strip():
        rows = json.loads(result_file.read_text(encoding="utf-8"))
        return {(row["requestId"], row["requestedCulture"]): row for row in rows}, True, result_file.stat().st_size
    if not request_file.exists():
        _private_write(request_file, canonical_json(requests))
    relative_requests = str(request_file.relative_to(Path(str(profile["readerProfiles"][profile_name]["scratchRoot"])).expanduser().resolve()))
    relative_result = str(result_file.relative_to(Path(str(profile["readerProfiles"][profile_name]["scratchRoot"])).expanduser().resolve()))
    locale_arg = ",".join(locales)
    _run_reader(profile, ["localization", "--profile", profile_name, "--action", "resolve", "--requests-file", relative_requests, "--locales", locale_arg, "--out", relative_result])
    payload = result_file.read_bytes()
    _private_write(meta_file, hashlib.sha256(payload).hexdigest())
    rows = json.loads(payload)
    return {(row["requestId"], row["requestedCulture"]): row for row in rows}, False, len(payload)


def _persist_results(db: sqlite3.Connection, snapshot: sqlite3.Row, references: list[dict[str, Any]], locales: list[str], resolved: dict[tuple[str, str], dict[str, Any]], signature: str) -> dict[str, int]:
    expected = len(references) * len(locales)
    static_values = {
        (str(row["requestId"]), str(row["requestedCulture"])): row
        for row in resolved.values()
        if row.get("origin") == "obsidian_string_table_bundle" and row.get("status") == "resolved"
    }
    normalized_count = int(db.execute(
        "SELECT COUNT(*) FROM localization_string_values WHERE snapshot_id=? AND extraction_signature=?",
        (snapshot["snapshot_id"], signature),
    ).fetchone()[0])
    existing = int(db.execute(
        "SELECT COUNT(*) FROM localization_texts WHERE snapshot_id=? AND extraction_signature=?",
        (snapshot["snapshot_id"], signature),
    ).fetchone()[0])
    if expected and existing == expected and normalized_count == len(static_values):
        return {str(row["resolution_status"]): int(row["count"]) for row in db.execute(
            "SELECT resolution_status,COUNT(*) AS count FROM localization_texts WHERE snapshot_id=? AND extraction_signature=? GROUP BY resolution_status",
            (snapshot["snapshot_id"], signature),
        )}

    tallies = Counter()
    now = _now()
    def records():
        for ref in references:
            identity = ref["identity_sha256"]
            for locale in locales:
                row = resolved.get((identity, locale))
                if row is None:
                    tallies["unresolved"] += 1
                    continue
                status = str(row.get("status") or "unresolved")
                tallies[status] += 1
                normalized_text = row.get("value") if row.get("origin") != "obsidian_string_table_bundle" else None
                yield (
                    snapshot["snapshot_id"], snapshot["game"], snapshot["branch"], snapshot["build_id"],
                    ref["entity_id"], ref["entity_kind"], ref["source_package"], ref["source_row"], ref["field_path"],
                    ref["identity_kind"], identity, ref.get("namespace"), ref.get("key"), ref.get("table_id"),
                    ref.get("table_name"), ref.get("source_text"), locale, row.get("resolvedCulture"), normalized_text,
                    row.get("origin"), status, signature, now,
                )

    with db:
        for identity, locale in {(ref["identity_sha256"], locale) for ref in references for locale in locales}:
            db.execute(
                "DELETE FROM localization_string_values WHERE snapshot_id=? AND identity_sha256=? AND requested_culture=?",
                (snapshot["snapshot_id"], identity, locale),
            )
        for (request_id, locale), row in static_values.items():
            db.execute(
                """INSERT OR REPLACE INTO localization_string_values
                   (snapshot_id,game,identity_sha256,requested_culture,resolved_culture,
                    resource_path,resource_sha256,resolved_text,origin,extraction_signature,
                    table_context,bundle_release,created_at)
                   VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                (snapshot["snapshot_id"], snapshot["game"], request_id, locale,
                 row.get("resolvedCulture") or locale, row["resourcePath"], row["resourceSha256"],
                 row["value"], row["origin"], signature, row.get("tableContext", ""),
                 row.get("bundleRelease", ""), now),
            )
        db.executemany(
            """INSERT INTO localization_texts VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
               ON CONFLICT(snapshot_id,source_package,source_row,field_path,identity_sha256,requested_culture)
               DO UPDATE SET resolved_culture=excluded.resolved_culture,
                 resolved_text=excluded.resolved_text,origin=excluded.origin,
                 resolution_status=excluded.resolution_status,
                 extraction_signature=excluded.extraction_signature,created_at=excluded.created_at""",
            records(),
        )
    return dict(tallies)


def _latest_snapshot_id(db: sqlite3.Connection, game: str, branch: str, exclude: str | None = None) -> str | None:
    sql = "SELECT snapshot_id FROM snapshots WHERE game=? AND branch=?"
    args: list[Any] = [game, branch]
    if exclude:
        sql += " AND snapshot_id<>?"
        args.append(exclude)
    row = db.execute(sql + " ORDER BY created_at DESC LIMIT 1", args).fetchone()
    return str(row[0]) if row else None


def _default_extraction_cultures(culture_rows: list[dict[str, Any]]) -> list[str]:
    available = {str(item["culture"]) for item in culture_rows
                 if item.get("culture") and (item.get("locresFiles", 0) or item.get("stringTableBundleAvailable"))}
    available.discard("en-generic")
    priority = [locale for locale in PRIORITY_LOCALES if any(value.casefold() == locale.casefold() for value in available)]
    priority_folded = {value.casefold() for value in priority}
    return priority + sorted((value for value in available if value.casefold() not in priority_folded), key=str.casefold)


def extract(game: str, locales: list[str], *, output_mode: str = "summary", detail_path: str | None = None) -> dict[str, Any]:
    if output_mode not in {"summary", "changes", "full"}:
        raise ValueError("output must be summary, changes, or full")
    storage_budget.enforce_write_budget()
    start = time.monotonic()
    config, profile, db, snapshot = data_engine.load_context(game)
    try:
        _create_tables(db)
        source_signature = _source_signature(config, snapshot)
        signature = digest_json({"sourceSignature": source_signature, "resolutionSemantics": RESOLUTION_SEMANTICS_VERSION})
        cache_root = _local_root(profile, snapshot, source_signature)
        manifest_path = cache_root / "resources.manifest.json"
        if manifest_path.is_file():
            manifest_bytes = manifest_path.read_bytes()
            resource_manifest = json.loads(manifest_bytes)
            manifest_cached = True
            manifest_bytes_reused = len(manifest_bytes)
            for item in resource_manifest.get("resources", []):
                db.execute("INSERT OR IGNORE INTO localization_resources VALUES(?,?,?,?,?,?,?,?)", (snapshot["snapshot_id"], game, item["path"], item.get("culture"), item["kind"], int(item["bytes"]), item["sha256"], _now()))
            db.commit()
        else:
            profile_name = _profile_name(game)
            relative_out = str(manifest_path.relative_to(Path(str(profile["readerProfiles"][profile_name]["scratchRoot"])).expanduser().resolve()))
            proc = _run_reader(profile, ["localization", "--profile", profile_name, "--action", "cultures", "--out", relative_out])
            resource_manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
            resource_manifest["summary"] = json.loads(proc.stdout) if proc.stdout.strip() else {}
            manifest_cached = False
            manifest_bytes_reused = 0
            for item in resource_manifest.get("resources", []):
                db.execute("INSERT OR IGNORE INTO localization_resources VALUES(?,?,?,?,?,?,?,?)", (snapshot["snapshot_id"], game, item["path"], item.get("culture"), item["kind"], int(item["bytes"]), item["sha256"], _now()))
            db.commit()

        available_locales = {row["culture"] for row in resource_manifest.get("cultures", []) if row.get("culture") and row.get("locresFiles", 0)}
        packages = _candidate_packages(db, snapshot)
        if not packages:
            raise RuntimeError("Asset Index returned no supported localization source tables.")
        scope_digest = digest_json({"packages": packages, "locales": locales, "schema": SCHEMA_VERSION,
                                    "stringTableResolver": STRING_BUNDLE_RESOLVER_VERSION,
                                    "resolutionSemantics": RESOLUTION_SEMANTICS_VERSION})
        package_scope = digest_json({"packages": packages, "schema": SCHEMA_VERSION})[:16]
        package_dir = cache_root / f"packages-{package_scope}"
        manifest_run = package_dir / "export-batch.json"
        out_dir = package_dir / "exports"
        package_list = package_dir / "packages.txt"
        if not manifest_run.is_file():
            expected = set(packages)
            for candidate in cache_root.glob("packages-*/export-batch.json"):
                try:
                    cached_report = json.loads(candidate.read_text(encoding="utf-8"))
                    cached_rows = cached_report.get("packages", [])
                    cached_names = {str(row.get("package")) for row in cached_rows if row.get("status") in {"exported", "reused"}}
                    cached_out_dir = candidate.parent / "exports"
                    if cached_names == expected and all((cached_out_dir / "Content" / (name.removeprefix("/Game/") + ".json")).is_file() for name in expected):
                        package_dir = candidate.parent
                        manifest_run = candidate
                        out_dir = cached_out_dir
                        package_list = package_dir / "packages.txt"
                        break
                except (OSError, json.JSONDecodeError):
                    continue
        cache_root.mkdir(parents=True, exist_ok=True, mode=0o700)
        package_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
        out_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
        if not package_list.exists():
            _private_write(package_list, "\n".join(packages) + "\n")
        if manifest_run.is_file():
            package_report = json.loads(manifest_run.read_text(encoding="utf-8"))
            packages_cache_hit = True
        else:
            profile_name = _profile_name(game)
            scratch = Path(str(profile["readerProfiles"][profile_name]["scratchRoot"])).expanduser().resolve()
            assets_arg = str(package_list.relative_to(scratch))
            output_arg = str(out_dir.relative_to(scratch))
            _run_reader(profile, ["export-batch", "--profile", profile_name, "--assets-file", assets_arg, "--out-dir", output_arg, "--limit", str(MAX_PACKAGES)], manifest_run)
            if not manifest_run.is_file():
                raise RuntimeError("CUE4Parse did not produce a package export manifest.")
            package_report = json.loads(manifest_run.read_text(encoding="utf-8"))
            manifest_run.chmod(0o600)
            packages_cache_hit = False

        package_rows = package_report.get("packages", [])
        processed_packages = [row.get("package") for row in package_rows if row.get("status") in {"exported", "reused"} and row.get("package")]
        failures = Counter(str(row.get("error") or row.get("status") or "unknown") for row in package_rows if row.get("status") not in {"exported", "reused"})
        references = _cached_references(db, snapshot, len(packages))
        reference_cache_hit = bool(references)
        failed_reads = 0
        if not reference_cache_hit:
            references = []
            for package in processed_packages:
                exports = _load_package_exports(out_dir, str(package))
                if exports is None:
                    failed_reads += 1
                    failures["cached_json_unreadable"] += 1
                    continue
                references.extend(_discover_text_references(exports, str(package)))
            references.sort(key=lambda row: (row["source_package"].casefold(), row["entity_id"].casefold(), row["field_path"].casefold(), row["identity_kind"]))
        unique_requests, _ = _make_requests(references, locales)
        if len(unique_requests) > MAX_RESOLVE_REQUESTS:
            raise RuntimeError(f"Localization batch has {len(unique_requests)} identities; the bounded limit is {MAX_RESOLVE_REQUESTS}.")
        resolve_key = digest_json({"scope": scope_digest, "identities": unique_requests, "locales": locales})[:16]
        resolved_path = cache_root / f"direct-resolution-{resolve_key}.json"
        resolved_hash_path = cache_root / f"direct-resolution-{resolve_key}.sha256"
        if resolved_path.is_file() and resolved_hash_path.is_file() and _file_hash(resolved_path) == resolved_hash_path.read_text(encoding="ascii").strip():
            rows = json.loads(resolved_path.read_text(encoding="utf-8"))
            resolved = {(row["requestId"], row["requestedCulture"]): row for row in rows}
            resolve_cache_hit = True
            resolution_bytes = resolved_path.stat().st_size
        else:
            request_file = cache_root / f"direct-requests-{resolve_key}.json"
            if not request_file.exists():
                _private_write(request_file, canonical_json(unique_requests))
            profile_name = _profile_name(game)
            scratch = Path(str(profile["readerProfiles"][profile_name]["scratchRoot"])).expanduser().resolve()
            requests_arg = str(request_file.relative_to(scratch))
            output_arg = str(resolved_path.relative_to(scratch))
            _run_reader(profile, ["localization", "--profile", profile_name, "--action", "resolve", "--requests-file", requests_arg, "--locales", ",".join(locales), "--out", output_arg])
            data = resolved_path.read_bytes()
            _private_write(resolved_hash_path, hashlib.sha256(data).hexdigest())
            rows = json.loads(data)
            resolved = {(row["requestId"], row["requestedCulture"]): row for row in rows}
            resolve_cache_hit = False
            resolution_bytes = len(data)
        string_table_results, string_table_metrics = _resolve_string_bundles(
            profile, snapshot, db, unique_requests, locales, cache_root,
        )
        resolved.update(string_table_results)
        _correct_bundle_culture_statuses(
            resolved, unique_requests, set(string_table_metrics.get("assets_available", [])),
        )
        available_locales.update(string_table_metrics.get("assets_available", []))
        missing_locales = [locale for locale in locales if locale not in available_locales]
        tallies = _persist_results(db, snapshot, references, locales, resolved, signature)

        elapsed_ms = int((time.monotonic() - start) * 1000)
        failed_cultures = [row.get("culture") for row in resource_manifest.get("cultures", []) if row.get("culture") in locales and not row.get("loaded")]
        unresolved_count = sum(count for status_name, count in tallies.items() if status_name not in {"resolved", "resolved_same_as_source"})
        complete = (
            not failures and not missing_locales and not failed_cultures and failed_reads == 0
            and len(processed_packages) == len(packages) and not package_report.get("truncated")
            and bool(references)
        )
        status = _resolution_status(complete, tallies, bool(references))
        run_id = digest_json({"snapshot": snapshot["snapshot_id"], "scope": scope_digest, "signature": signature, "at": _now()})[:32]
        previous_id = _latest_snapshot_id(db, game, str(snapshot["branch"]), str(snapshot["snapshot_id"]))
        previous_count = int(db.execute("SELECT COUNT(*) FROM localization_texts WHERE snapshot_id=?", (previous_id,)).fetchone()[0]) if previous_id else 0
        db.execute(
            "INSERT OR REPLACE INTO localization_runs VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
            (run_id, snapshot["snapshot_id"], game, snapshot["branch"], snapshot["build_id"], scope_digest,
             json.dumps(locales, separators=(",", ":")), status, int(complete), len(packages), len(processed_packages),
             len({row["entity_id"] for row in references}), len(references), tallies.get("resolved", 0),
             tallies.get("fallback_source", 0), unresolved_count,
             tallies.get("ambiguous", 0), int(package_report.get("reused", 0)) + int(packages_cache_hit) * len(processed_packages),
             manifest_bytes_reused + (int(package_report.get("totalBytes", 0)) if packages_cache_hit else 0),
             resolution_bytes, elapsed_ms, _now()),
        )
        db.commit()
        result = {
            "schema": SCHEMA_VERSION, "game": game,
            "snapshot": {"id": snapshot["snapshot_id"], "branch": snapshot["branch"], "build_id": snapshot["build_id"]},
            "status": status, "cultures_requested": locales, "cultures_available": sorted(available_locales),
            "cultures_not_available": missing_locales, "packages_discovered": len(packages),
            "culture_load_failures": failed_cultures,
            "packages_processed": len(processed_packages), "package_failures_by_type": dict(sorted(failures.items())),
            "entities_associated": len({row["entity_id"] for row in references}),
            "text_references_discovered": len(references), "unique_text_identities": len(unique_requests),
            "coverage": _coverage_summary(references, unique_requests, resolved, locales),
            "resolved_by_status": tallies,
            "unresolved_records": unresolved_count,
            "identity_association": "one-to-many rows retained; association coverage is separate from resource extraction",
            "previous_snapshot_id": previous_id, "previous_snapshot_rows": previous_count,
            "cache": {"resource_manifest_hit": manifest_cached, "package_exports_hit": packages_cache_hit,
                      "reference_index_hit": reference_cache_hit,
                      "direct_resolution_hit": resolve_cache_hit,
                      "string_table_bundles_hit": string_table_metrics["cache_hit"],
                      "string_bundle_index_hits": string_table_metrics.get("index_cache_hits", 0),
                      "string_bundle_index_misses": string_table_metrics.get("index_cache_misses", 0),
                      "cache_bytes_reused": manifest_bytes_reused + (int(package_report.get("totalBytes", 0)) if packages_cache_hit else 0)
                      + (int(string_table_metrics.get("export_bytes", 0)) if string_table_metrics["cache_hit"] else 0)
                      + int(string_table_metrics.get("index_bytes_reused", 0))},
            "metrics": {"elapsed_ms": elapsed_ms, "resource_count": resource_manifest.get("resourceCount", 0),
                        "resource_bytes": sum(int(item.get("bytes", 0)) for item in resource_manifest.get("resources", [])),
                        "string_table_bundle_count": string_table_metrics.get("selected_resources", 0),
                        "string_table_bundles_indexed": string_table_metrics.get("all_resources", 0),
                        "string_table_bundle_bytes": string_table_metrics.get("export_bytes", 0),
                        "string_table_identities_resolved": string_table_metrics["resolved_identities"],
                        "string_table_identities_ambiguous": string_table_metrics.get("ambiguous_identities", 0),
                        "string_table_conflicting_update_values": string_table_metrics.get("changed_text_overrides", 0),
                        "string_table_index_elapsed_ms": string_table_metrics.get("elapsed_ms", 0),
                        "resolution_output_bytes": resolution_bytes, "staged_package_output_bytes": int(package_report.get("totalBytes", 0))},
            "uncertainty": {"source_strings_absent_from_reference_rows": sum(row.get("source_text") is None for row in references),
                            "culture_fallback_is_never_crossed": True,
                            "string_table_references": "numeric table indexes are scoped to each StringTableBundleSet; resolution retains table key and bundle release, unions releases by order, and preserves cross-context collisions as ambiguous",
                            "game_locres_entry_counts": {row["culture"]: row.get("gameEntries", 0) for row in resource_manifest.get("cultures", [])}},
        }
        if output_mode == "changes":
            result["changes"] = _changes(db, snapshot, references, locales, resolved, signature, previous_id)
            result.pop("resolved_by_status", None)
        if output_mode == "full":
            result["records"] = [dict(row) for row in db.execute("""SELECT t.*,
                COALESCE(v.resolved_culture,t.resolved_culture) AS effective_resolved_culture,
                COALESCE(v.resolved_text,t.resolved_text) AS effective_resolved_text,
                COALESCE(v.origin,t.origin) AS effective_origin,
                v.resource_path AS source_text_resource,v.resource_sha256 AS source_text_resource_sha256
                FROM localization_texts t LEFT JOIN localization_string_values v
                  ON v.snapshot_id=t.snapshot_id AND v.identity_sha256=t.identity_sha256
                 AND v.requested_culture=t.requested_culture AND v.extraction_signature=t.extraction_signature
                WHERE t.snapshot_id=? AND t.extraction_signature=?
                ORDER BY t.entity_id,t.source_package,t.field_path,t.requested_culture""", (snapshot["snapshot_id"], signature))]
            target = _detail_path(profile, snapshot, detail_path)
            _private_write(target, json.dumps(result, ensure_ascii=False, separators=(",", ":")))
            result["detail_path"] = str(target.relative_to(Path(str(profile["readerProfiles"][_profile_name(game)]["scratchRoot"])).expanduser().resolve()))
        return result
    finally:
        db.close()


def _detail_path(profile: dict[str, Any], snapshot: sqlite3.Row, detail_path: str | None) -> Path:
    if not detail_path:
        raise ValueError("full output requires --out under the local reader scratch")
    root = Path(str(profile["readerProfiles"][_profile_name(str(snapshot["game"]))]["scratchRoot"])).expanduser().resolve()
    target = (root / detail_path).resolve()
    if not target.is_relative_to(root) or target == root:
        raise ValueError("full output must remain inside local reader scratch")
    return target


def _changes(db: sqlite3.Connection, snapshot: sqlite3.Row, references: list[dict[str, Any]], locales: list[str], resolved: dict[tuple[str, str], dict[str, Any]], signature: str, previous_id: str | None) -> dict[str, Any]:
    if not previous_id:
        return {"status": "no_previous_snapshot", "added": 0, "modified": 0, "removed": 0, "removals_authoritative": False}
    previous = {
        (row["source_package"], row["source_row"], row["field_path"], row["identity_sha256"], row["requested_culture"]): row
        for row in db.execute("""SELECT t.*,COALESCE(v.resolved_text,t.resolved_text) AS resolved_text
            FROM localization_texts t LEFT JOIN localization_string_values v
              ON v.snapshot_id=t.snapshot_id AND v.identity_sha256=t.identity_sha256
             AND v.requested_culture=t.requested_culture AND v.extraction_signature=t.extraction_signature
            WHERE t.snapshot_id=?""", (previous_id,))
    }
    current_keys = set()
    added = modified = 0
    for ref in references:
        for locale in locales:
            key = (ref["source_package"], ref["source_row"], ref["field_path"], ref["identity_sha256"], locale)
            current_keys.add(key)
            old = previous.get(key)
            current = resolved.get((ref["identity_sha256"], locale), {})
            if old is None:
                added += 1
            elif old["resolved_text"] != current.get("value") or old["resolution_status"] != current.get("status"):
                modified += 1
    removed_keys = set(previous) - current_keys
    previous_run = db.execute("SELECT complete FROM localization_runs WHERE snapshot_id=? ORDER BY created_at DESC LIMIT 1", (previous_id,)).fetchone()
    current_run = db.execute("SELECT complete FROM localization_runs WHERE snapshot_id=? ORDER BY created_at DESC LIMIT 1", (snapshot["snapshot_id"],)).fetchone()
    current_run_complete = bool(current_run and current_run[0])
    removals_authoritative = bool(previous_run and previous_run[0] and current_run_complete)
    return {"status": "compared", "added": added, "modified": modified,
            "removed": len(removed_keys) if removals_authoritative else 0,
            "candidate_removed": len(removed_keys), "removals_authoritative": removals_authoritative}


def _visible_text_family(field_path: str) -> str | None:
    field = field_path.rsplit(".", 1)[-1].casefold()
    if "description" in field:
        return "description"
    if field in {"name", "displayname", "localizeddisplayname", "charactername"}:
        return "name"
    return None


def _coverage_summary(
    references: list[dict[str, Any]], requests: list[dict[str, Any]],
    resolved: dict[tuple[str, str], dict[str, Any]], locales: list[str],
) -> dict[str, Any]:
    identity_kinds = {str(row["requestId"]): str(row.get("identityKind") or "unknown") for row in requests}
    by_locale: dict[str, Any] = {}
    for locale in locales:
        statuses: Counter[str] = Counter()
        resolved_ids = set()
        for identity in identity_kinds:
            item = resolved.get((identity, locale))
            status = str(item.get("status") if item else "unresolved")
            statuses[status] += 1
            if status in {"resolved", "resolved_same_as_source"}:
                resolved_ids.add(identity)
        families: dict[tuple[str, str], dict[str, set[str]]] = {}
        for ref in references:
            family = _visible_text_family(str(ref.get("field_path") or ""))
            if family is None:
                continue
            key = (str(ref.get("entity_kind") or "unknown"), family)
            bucket = families.setdefault(key, {
                "identities": set(), "resolved_identities": set(), "entities": set(),
                "resolved_entities": set(), "references": set(),
            })
            identity = str(ref["identity_sha256"])
            entity = str(ref["entity_id"])
            bucket["identities"].add(identity)
            bucket["entities"].add(entity)
            bucket["references"].add("|".join((str(ref["source_package"]), str(ref["source_row"]), str(ref["field_path"]))))
            status = str((resolved.get((identity, locale)) or {}).get("status") or "unresolved")
            if status in {"resolved", "resolved_same_as_source"}:
                bucket["resolved_identities"].add(identity)
                bucket["resolved_entities"].add(entity)
        by_locale[locale] = {
            "unique_identities": len(identity_kinds),
            "resolved_unique_identities": len(resolved_ids),
            "unresolved_unique_identities": len(identity_kinds) - len(resolved_ids),
            "identity_statuses": dict(sorted(statuses.items())),
            "visible_fields": [{
                "entity_kind": key[0], "field_family": key[1],
                "source_references": len(value["references"]),
                "unique_identities": len(value["identities"]),
                "resolved_unique_identities": len(value["resolved_identities"]),
                "entities": len(value["entities"]),
                "entities_with_resolved_text": len(value["resolved_entities"]),
            } for key, value in sorted(families.items())],
        }
    kind_counts = Counter(identity_kinds.values())
    return {
        "source_references": len(references), "unique_identities": len(identity_kinds),
        "unique_identities_by_kind": dict(sorted(kind_counts.items())), "by_culture": by_locale,
    }


def _runtime_request_rows(db: sqlite3.Connection, snapshot: sqlite3.Row, locale: str) -> list[tuple[str, str, str, str, str]]:
    rows = db.execute("""SELECT DISTINCT identity_sha256,table_id,text_key,entity_id,source_package,field_path
        FROM localization_texts WHERE snapshot_id=? AND identity_kind='string_table_reference'
        ORDER BY source_package,entity_id,field_path""", (snapshot["snapshot_id"],)).fetchall()
    static_resolved = {str(row[0]) for row in db.execute(
        "SELECT identity_sha256 FROM localization_string_values WHERE snapshot_id=? AND requested_culture=?",
        (snapshot["snapshot_id"], locale),
    )}
    existing_resolved = {str(row[0]) for row in db.execute("""SELECT DISTINCT identity_sha256 FROM localization_texts
        WHERE snapshot_id=? AND requested_culture=? AND identity_kind='string_table_reference'
        AND resolution_status IN ('resolved','resolved_same_as_source')""", (snapshot["snapshot_id"], locale))}
    pairs: dict[tuple[str, str], tuple[str, str, str]] = {}
    for row in rows:
        identity, table_id, string_id = str(row[0]), str(row[1] or ""), str(row[2] or "")
        if identity in static_resolved or identity in existing_resolved:
            continue
        try:
            table_number, string_number = int(table_id), int(string_id)
        except ValueError:
            continue
        if table_number < 0 or string_number < 0:
            continue
        pair = (str(table_number), str(string_number))
        pairs.setdefault(pair, (str(row[3]), str(row[5]), str(row[4])))
    return [(source.rsplit("/", 1)[-1], entity, field, table_id, string_id)
            for (table_id, string_id), (entity, field, source) in sorted(pairs.items(), key=lambda item: (int(item[0][0]), int(item[0][1])))]


def generate_runtime_requests(game: str, locales: list[str], output_dir: str) -> dict[str, Any]:
    storage_budget.enforce_write_budget()
    config, profile, db, snapshot = data_engine.load_context(game)
    try:
        _create_tables(db)
        available = _string_bundle_assets(db, snapshot)
        if not locales:
            raise ValueError("runtime requests require at least one culture")
        unknown = [locale for locale in locales if locale not in available]
        if unknown:
            raise ValueError("requested culture has no indexed bundle in the active snapshot: " + ", ".join(unknown))
        root = _detail_path(profile, snapshot, output_dir)
        root.mkdir(parents=True, exist_ok=False, mode=0o700)
        if not os.name == "nt":
            root.chmod(0o700)
        generated = []
        for locale in locales:
            rows = _runtime_request_rows(db, snapshot, locale)
            if not rows:
                generated.append({"culture": locale, "request_count": 0, "status": "no_pending_numeric_identity"})
                continue
            safe = re.sub(r"[^A-Za-z0-9_-]", "_", locale)
            request_name = f"requests_{safe}.tsv"
            request_text = "source\tentity\tfield\tstringTableId\tstringId\n" + "".join(
                "\t".join(_tsv_escape(value) for value in row) + "\n" for row in rows
            )
            _private_write(root / request_name, request_text)
            request_hash = hashlib.sha256(request_text.encode("utf-8")).hexdigest()
            run_manifest = {
                "schema": "aphidex-runtime-localization-run-v1", "game": game,
                "snapshotId": snapshot["snapshot_id"], "branch": snapshot["branch"],
                "buildId": snapshot["build_id"], "platform": None, "expectedPlatform": "Win64",
                "platformConfirmed": False, "requestedCulture": locale,
                "effectiveCulture": None, "effectiveCultureConfirmed": False,
                "capturedAtUtc": None, "requestFile": request_name, "requestSha256": request_hash,
                "expectedOutputFile": f"localization_{safe}.tsv",
                "requestPairs": [[row[3], row[4]] for row in rows],
                "status": "owner_runtime_run_pending",
            }
            manifest_name = f"run_{safe}.json"
            _private_write(root / manifest_name, canonical_json(run_manifest))
            generated.append({"culture": locale, "request_count": len(rows), "request_file": request_name, "run_manifest_template": manifest_name, "status": "ready_for_owner_runtime"})
        summary = {
            "game": game, "snapshot": {"id": snapshot["snapshot_id"], "branch": snapshot["branch"], "build_id": snapshot["build_id"]},
            "platform_expected": "Win64", "output_directory": str(root.relative_to(Path(str(profile["readerProfiles"][_profile_name(game)]["scratchRoot"])).expanduser().resolve())),
            "cultures": generated, "status": "generated",
        }
        return summary
    finally:
        db.close()


def _tsv_escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace("\t", "\\t").replace("\r", "\\r").replace("\n", "\\n")


def _tsv_unescape(value: str) -> str:
    result = []
    index = 0
    while index < len(value):
        if value[index] == "\\" and index + 1 < len(value):
            index += 1
            result.append({"t": "\t", "r": "\r", "n": "\n", "\\": "\\"}.get(value[index], "\\" + value[index]))
        else:
            result.append(value[index])
        index += 1
    return "".join(result)


def _runtime_capture_utc(value: str) -> str:
    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if parsed.tzinfo is None or parsed.utcoffset() != timezone.utc.utcoffset(parsed):
        raise ValueError("runtime capture time must include a UTC timezone")
    return value


def import_runtime_results(game: str, manifest_file: str, output_tsv: str) -> dict[str, Any]:
    storage_budget.enforce_write_budget()
    config, profile, db, snapshot = data_engine.load_context(game)
    try:
        _create_tables(db)
        manifest_path = _detail_path(profile, snapshot, manifest_file)
        output_path = _detail_path(profile, snapshot, output_tsv)
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        if manifest.get("schema") != "aphidex-runtime-localization-run-v1" or manifest.get("game") != game:
            raise ValueError("unsupported runtime localization manifest")
        if manifest.get("snapshotId") != snapshot["snapshot_id"] or str(manifest.get("buildId")) != str(snapshot["build_id"]):
            raise ValueError("runtime dump build/snapshot does not match the active game snapshot")
        requested = str(manifest.get("requestedCulture") or "")
        effective = str(manifest.get("effectiveCulture") or "")
        platform = str(manifest.get("platform") or "")
        if not manifest.get("effectiveCultureConfirmed") or not effective or effective.casefold() != requested.casefold():
            raise ValueError("effective culture must be confirmed by the owner and match the request")
        if not manifest.get("platformConfirmed") or platform != manifest.get("expectedPlatform") or not platform:
            raise ValueError("runtime platform must be confirmed in the run manifest")
        captured = str(manifest.get("capturedAtUtc") or "")
        _runtime_capture_utc(captured)
        request_path = (manifest_path.parent / str(manifest.get("requestFile") or "")).resolve()
        if not request_path.is_relative_to(manifest_path.parent.resolve()):
            raise ValueError("runtime request file must remain beside its run manifest")
        request_bytes = request_path.read_bytes()
        request_hash = hashlib.sha256(request_bytes).hexdigest()
        if request_hash != manifest.get("requestSha256"):
            raise ValueError("runtime request file hash does not match the generated manifest")
        allowed_pairs = {(str(a), str(b)) for a, b in manifest.get("requestPairs", [])}
        if not allowed_pairs:
            raise ValueError("runtime manifest contains no request pairs")
        output_hash = _file_hash(output_path)
        if not output_hash:
            raise ValueError("runtime output TSV is empty or missing")
        with output_path.open("r", encoding="utf-8-sig", newline="") as stream:
            parsed = list(__import__("csv").reader(stream, delimiter="\t"))
        if not parsed or parsed[0][:8] != ["culture", "source", "entity", "field", "stringTableId", "stringId", "text", "status"]:
            raise ValueError("unexpected UE4SS localization TSV header")
        outcomes: dict[tuple[str, str], list[tuple[str, str]]] = {}
        for row in parsed[1:]:
            if len(row) < 8:
                continue
            if row[0].casefold() != effective.casefold():
                raise ValueError("runtime TSV culture does not match the owner-confirmed effective culture")
            try:
                pair = (str(int(row[4])), str(int(row[5])))
            except ValueError:
                raise ValueError("runtime TSV contains nonnumeric StringTableID/StringID")
            if pair not in allowed_pairs:
                raise ValueError("runtime TSV contains an identity outside the generated request set")
            text = _tsv_unescape(row[6]) if row[7] == "ok" else ""
            outcomes.setdefault(pair, []).append((text, row[7]))
        records = []
        identity_count = 0
        for table_id, string_id in sorted(allowed_pairs, key=lambda pair: (int(pair[0]), int(pair[1]))):
            pair_rows = outcomes.get((table_id, string_id), [])
            if not pair_rows:
                status, text = "runtime_output_missing", None
            elif len({value for value, status_value in pair_rows if status_value == "ok"}) > 1:
                status, text = "runtime_output_ambiguous", None
            else:
                success = next((value for value, status_value in pair_rows if status_value == "ok" and value), None)
                status, text = ("resolved", success) if success is not None else (pair_rows[0][1], None)
            identities = db.execute("""SELECT DISTINCT identity_sha256 FROM localization_texts
                WHERE snapshot_id=? AND identity_kind='string_table_reference' AND table_id=? AND text_key=?""",
                (snapshot["snapshot_id"], table_id, string_id)).fetchall()
            for identity_row in identities:
                identity_count += 1
                records.append((snapshot["snapshot_id"], game, snapshot["branch"], snapshot["build_id"],
                    platform, requested, effective, identity_row[0], table_id, string_id,
                    text, status, request_hash, output_hash, captured, _now()))
        with db:
            db.executemany("""INSERT OR REPLACE INTO localization_runtime_values
                (snapshot_id,game,branch,build_id,platform,requested_culture,effective_culture,
                 identity_sha256,table_id,string_id,resolved_text,resolution_status,request_sha256,
                 output_sha256,captured_at_utc,imported_at_utc)
                VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)""", records)
        return {"game": game, "snapshot_id": snapshot["snapshot_id"], "build_id": snapshot["build_id"],
            "platform": platform, "requested_culture": requested, "effective_culture": effective,
            "identity_rows_imported": identity_count,
            "resolved_pairs": sum(1 for values in outcomes.values() if any(s == "ok" and t for t, s in values)),
            "runtime_statuses": dict(collections.Counter(row[11] for row in records)),
            "static_values_modified": False, "editorial_values_modified": False}
    finally:
        db.close()


def query(game: str, action: str, entity_id: str | None = None, locale: str | None = None, limit: int = 100) -> dict[str, Any]:
    config, profile, db, snapshot = data_engine.load_context(game)
    try:
        _create_tables(db)
        if action == "cultures":
            manifest, cached, byte_count = _get_manifest(config, profile, db, snapshot)
            static_bundles = _string_bundle_assets(db, snapshot)
            by_culture = {item.get("culture"): {key: value for key, value in item.items() if key != "loadError"}
                          | ({"loadErrorType": str(item.get("loadError", "")).split(":", 1)[0]} if item.get("loadError") else {})
                          for item in manifest.get("cultures", [])}
            for culture, bundle_rows in static_bundles.items():
                by_culture.setdefault(culture, {"culture": culture, "locresFiles": 0, "locmetaFiles": 0, "loaded": False, "entriesLoaded": 0})
                by_culture[culture]["stringTableBundleAvailable"] = True
                by_culture[culture]["stringTableBundleCount"] = len(bundle_rows)
                by_culture[culture]["stringTableBundleResources"] = [
                    {"resource": item["package"], "release": item["bundle_release"], "resourceCultureTag": item["resource_tag"]}
                    for item in bundle_rows
                ]
            public_cultures = sorted(by_culture.values(), key=lambda item: str(item.get("culture", "")).casefold())
            return {"game": game, "snapshot_id": snapshot["snapshot_id"], "cultures": public_cultures, "resource_count": manifest.get("resourceCount", 0), "resource_manifest_cache_hit": cached, "manifest_bytes": byte_count}
        if action == "coverage":
            source_references = int(db.execute("""SELECT COUNT(DISTINCT source_package||'|'||source_row||'|'||field_path||'|'||identity_sha256)
                FROM localization_texts WHERE snapshot_id=?""", (snapshot["snapshot_id"],)).fetchone()[0])
            unique_rows = [dict(row) for row in db.execute("""SELECT identity_kind,COUNT(DISTINCT identity_sha256) AS unique_identities
                FROM localization_texts WHERE snapshot_id=? GROUP BY identity_kind ORDER BY identity_kind""", (snapshot["snapshot_id"],))]
            culture_groups = [dict(row) for row in db.execute("""SELECT requested_culture,identity_kind,
                COUNT(DISTINCT identity_sha256) AS unique_identities,
                COUNT(DISTINCT CASE WHEN resolution_status IN ('resolved','resolved_same_as_source') THEN identity_sha256 END) AS resolved_unique_identities,
                COUNT(DISTINCT CASE WHEN resolution_status='ambiguous' THEN identity_sha256 END) AS ambiguous_unique_identities
                FROM localization_texts WHERE snapshot_id=? GROUP BY requested_culture,identity_kind
                ORDER BY requested_culture,identity_kind""", (snapshot["snapshot_id"],))]
            visible_groups = [dict(row) for row in db.execute("""SELECT requested_culture,entity_kind,
                CASE WHEN lower(field_path) LIKE '%description%' THEN 'description' ELSE 'name' END AS field_family,
                COUNT(DISTINCT source_package||'|'||source_row||'|'||field_path) AS source_references,
                COUNT(DISTINCT identity_sha256) AS unique_identities,
                COUNT(DISTINCT CASE WHEN resolution_status IN ('resolved','resolved_same_as_source') THEN identity_sha256 END) AS resolved_unique_identities,
                COUNT(DISTINCT entity_id) AS entities,
                COUNT(DISTINCT CASE WHEN resolution_status IN ('resolved','resolved_same_as_source') THEN entity_id END) AS entities_with_resolved_text
                FROM localization_texts WHERE snapshot_id=? AND
                 (lower(field_path) LIKE '%description%' OR lower(field_path) LIKE '%.localizeddisplayname' OR lower(field_path) LIKE '%.charactername' OR lower(field_path) LIKE '%.displayname' OR lower(field_path) LIKE '%.name')
                GROUP BY requested_culture,entity_kind,field_family ORDER BY requested_culture,entity_kind,field_family""", (snapshot["snapshot_id"],))]
            runtime = [dict(row) for row in db.execute("""SELECT requested_culture,platform,effective_culture,resolution_status,
                COUNT(DISTINCT identity_sha256) AS unique_identities
                FROM localization_runtime_values WHERE snapshot_id=? GROUP BY requested_culture,platform,effective_culture,resolution_status
                ORDER BY requested_culture,platform,effective_culture""", (snapshot["snapshot_id"],))]
            runs = db.execute("SELECT * FROM localization_runs WHERE snapshot_id=? ORDER BY created_at DESC LIMIT 1", (snapshot["snapshot_id"],)).fetchone()
            return {"game": game, "snapshot_id": snapshot["snapshot_id"],
                "source_references": source_references, "unique_identities_by_kind": unique_rows,
                "culture_identity_coverage": culture_groups, "visible_field_coverage": visible_groups,
                "runtime_coverage_separate": runtime, "latest_run": dict(runs) if runs else None}
        if action == "unresolved":
            rows = db.execute("""SELECT requested_culture,resolution_status,identity_kind,COUNT(*) AS count,
                       COUNT(DISTINCT entity_id) AS entities
                       FROM localization_texts WHERE snapshot_id=? AND resolution_status NOT IN ('resolved','resolved_same_as_source')
                       GROUP BY requested_culture,resolution_status,identity_kind
                       ORDER BY count DESC,requested_culture LIMIT ?""", (snapshot["snapshot_id"], limit)).fetchall()
            return {"game": game, "snapshot_id": snapshot["snapshot_id"], "unresolved_groups": [dict(row) for row in rows]}
        if action == "resolve":
            if not entity_id:
                raise ValueError("resolve requires ENTITY_ID")
            sql = """SELECT t.entity_id,t.entity_kind,t.source_package,t.source_row,t.field_path,
                       t.identity_kind,t.namespace,t.text_key,t.table_id,t.table_name,t.source_text,
                       t.requested_culture,COALESCE(v.resolved_culture,t.resolved_culture) AS resolved_culture,
                       COALESCE(v.resolved_text,t.resolved_text) AS resolved_text,
                       COALESCE(v.origin,t.origin) AS origin,t.resolution_status,
                       v.resource_path AS source_text_resource,v.resource_sha256 AS source_text_resource_sha256,
                       v.table_context AS resolved_table_context,v.bundle_release AS resolved_bundle_release
                       FROM localization_texts t LEFT JOIN localization_string_values v
                         ON v.snapshot_id=t.snapshot_id AND v.identity_sha256=t.identity_sha256
                        AND v.requested_culture=t.requested_culture AND v.extraction_signature=t.extraction_signature
                       WHERE t.snapshot_id=? AND t.entity_id=?"""
            args: list[Any] = [snapshot["snapshot_id"], entity_id]
            if locale:
                sql += " AND t.requested_culture=?"
                args.append(locale)
            rows = db.execute(sql + " ORDER BY t.source_package,t.field_path,t.requested_culture LIMIT ?", [*args, limit]).fetchall()
            runtime_sql = """SELECT DISTINCT t.identity_sha256,t.table_id,t.text_key,t.field_path,rv.platform,
                rv.requested_culture,rv.effective_culture,rv.resolved_text,rv.resolution_status,rv.captured_at_utc,
                rv.output_sha256 FROM localization_texts t JOIN localization_runtime_values rv
                 ON rv.snapshot_id=t.snapshot_id AND rv.identity_sha256=t.identity_sha256
                WHERE t.snapshot_id=? AND t.entity_id=?"""
            runtime_args: list[Any] = [snapshot["snapshot_id"], entity_id]
            if locale:
                runtime_sql += " AND rv.requested_culture=?"
                runtime_args.append(locale)
            runtime_rows = db.execute(runtime_sql + " ORDER BY rv.requested_culture,t.field_path LIMIT ?", [*runtime_args, limit]).fetchall()
            return {"game": game, "snapshot_id": snapshot["snapshot_id"], "entity_id": entity_id,
                "count": len(rows), "texts": [dict(row) for row in rows],
                "runtime_texts": [dict(row) for row in runtime_rows],
                "static_and_runtime_sources_separate": True}
        if action == "diff":
            previous_id = _latest_snapshot_id(db, game, str(snapshot["branch"]), str(snapshot["snapshot_id"]))
            return {"game": game, "snapshot_id": snapshot["snapshot_id"], "previous_snapshot_id": previous_id,
                    "status": "no_previous_snapshot" if not previous_id else "requires extraction on both snapshots",
                    "removals_are_only_authoritative_for_complete_runs": True}
        raise ValueError("unsupported localization query")
    finally:
        db.close()


def _get_manifest(config: dict[str, Any], profile: dict[str, Any], db: sqlite3.Connection, snapshot: sqlite3.Row) -> tuple[dict[str, Any], bool, int]:
    signature = _source_signature(config, snapshot)
    cache_root = _local_root(profile, snapshot, signature)
    path = cache_root / "resources.manifest.json"
    if path.is_file():
        payload = json.loads(path.read_text(encoding="utf-8"))
        return payload, True, path.stat().st_size
    profile_name = _profile_name(str(snapshot["game"]))
    relative = str(path.relative_to(Path(str(profile["readerProfiles"][profile_name]["scratchRoot"])).expanduser().resolve()))
    proc = _run_reader(profile, ["localization", "--profile", profile_name, "--action", "cultures", "--out", relative])
    payload = json.loads(path.read_text(encoding="utf-8"))
    payload["summary"] = json.loads(proc.stdout) if proc.stdout.strip() else {}
    for item in payload.get("resources", []):
        db.execute("INSERT OR IGNORE INTO localization_resources VALUES(?,?,?,?,?,?,?,?)", (snapshot["snapshot_id"], snapshot["game"], item["path"], item.get("culture"), item["kind"], int(item["bytes"]), item["sha256"], _now()))
    db.commit()
    return payload, False, path.stat().st_size


def _parser() -> Any:
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("cultures", "extract", "resolve", "coverage", "unresolved", "diff", "runtime-requests", "runtime-import"))
    parser.add_argument("game", choices=("grounded1", "grounded2"))
    parser.add_argument("entity_id", nargs="?")
    parser.add_argument("--locale")
    parser.add_argument("--all-locales", action="store_true")
    parser.add_argument("--output", choices=("summary", "changes", "full"), default="summary")
    parser.add_argument("--out")
    parser.add_argument("--run-manifest")
    parser.add_argument("--output-tsv")
    parser.add_argument("--limit", type=int, default=100)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = _parser().parse_args(argv)
    try:
        if not 1 <= args.limit <= 500:
            raise ValueError("limit must be 1..500")
        if args.action == "extract":
            if bool(args.locale) == bool(args.all_locales):
                raise ValueError("extract requires exactly one of --locale or --all-locales")
            if args.all_locales:
                culture_result = query(args.game, "cultures")
                locales = _default_extraction_cultures(culture_result["cultures"])
            else:
                locales = [args.locale]
            result = extract(args.game, locales, output_mode=args.output, detail_path=args.out)
        elif args.action == "runtime-requests":
            if bool(args.locale) and bool(args.all_locales):
                raise ValueError("runtime-requests accepts either --locale or --all-locales")
            if args.locale:
                locales = [args.locale]
            else:
                config, profile, db, snapshot = data_engine.load_context(args.game)
                try:
                    locales = sorted(set(_string_bundle_assets(db, snapshot)) - {"en-generic"}, key=str.casefold)
                finally:
                    db.close()
            result = generate_runtime_requests(args.game, locales, args.out or f"localization-runtime/requests-{args.game}")
        elif args.action == "runtime-import":
            if not args.run_manifest or not args.output_tsv:
                raise ValueError("runtime-import requires --run-manifest and --output-tsv under the local reader scratch")
            result = import_runtime_results(args.game, args.run_manifest, args.output_tsv)
        elif args.action == "resolve":
            result = query(args.game, "resolve", args.entity_id, args.locale, args.limit)
        elif args.action == "cultures":
            result = query(args.game, "cultures")
        else:
            result = query(args.game, args.action, args.entity_id, args.locale, args.limit)
        print(json.dumps(result, ensure_ascii=False, separators=(",", ":")))
        return 0 if result.get("status") not in {"failed", "blocked"} else 3
    except (OSError, RuntimeError, ValueError, phase2.Phase2Error, sqlite3.Error) as exc:
        print(json.dumps({"status": "blocked", "reason": str(exc)}, ensure_ascii=False, separators=(",", ":")), file=sys.stderr)
        return 3


if __name__ == "__main__":
    raise SystemExit(main())
