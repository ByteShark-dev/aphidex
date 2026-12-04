#!/usr/bin/env python3
"""Bounded cross-game structure comparison for known shared Grounded assets."""
from __future__ import annotations

import argparse
import json
import os
import sqlite3
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

import phase2
from shared_extraction_core import compare_exports, compare_name_sets, digest_json, reference_packages, row_shapes, table_entity_rows

ROOT = Path(__file__).resolve().parents[2]
CORE_VERSION = "4"
EXPORT_CACHE_VERSION = "2"
BASE_PACKAGES = (
    "/Game/Blueprints/Creatures/BlackOxBeetle/Base/BP_BlackOxBeetle",
    "/Game/Blueprints/Creatures/Ominent/BlackOx/BP_BlackOxBeetle_ORC",
    "/Game/Blueprints/DataTables/Table_Bestiary",
    "/Game/Blueprints/DataTables/Table_CharacterData",
)
MAX_SHARED_CREATURE_ROWS = 100


class GameAdapter:
    game: str
    profile: str

    def __init__(self, config: dict[str, Any], db: sqlite3.Connection):
        self.profile_config, self.snapshot = phase2._active_reader_profile(config, db, self.game)
        self.snapshot_id = str(self.snapshot["snapshot_id"])

    def cache_root(self, config: dict[str, Any], label: str = "sample") -> Path:
        definition = config["readerProfiles"][self.profile]
        suffix = f"-core{EXPORT_CACHE_VERSION}" if label == "sample" else f"-core{EXPORT_CACHE_VERSION}-{label}"
        return Path(definition["scratchRoot"]).expanduser().resolve() / "data-engine" / "structure-matrix" / f"{self.snapshot_id}{suffix}"


class MaineAdapter(GameAdapter):
    game = "grounded1"
    profile = "g1"


class AugustaAdapter(GameAdapter):
    game = "grounded2"
    profile = "g2"


ADAPTERS = (MaineAdapter, AugustaAdapter)


def _private_write(path: Path, content: str, *, create_only: bool = True) -> None:
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(path.parent, 0o700)
    mode = "x" if create_only else "w"
    with path.open(mode, encoding="utf-8") as stream:
        stream.write(content)
    os.chmod(path, 0o600)


def _export_snapshot(config: dict[str, Any], adapter: GameAdapter, requested_packages: tuple[str, ...] | list[str] = BASE_PACKAGES, label: str = "sample") -> tuple[dict[str, list[dict[str, Any]]], dict[str, Any]]:
    scratch = Path(config["readerProfiles"][adapter.profile]["scratchRoot"]).expanduser().resolve()
    if not scratch.is_dir():
        raise RuntimeError(f"Configured {adapter.profile} scratch directory is unavailable.")
    if not requested_packages:
        return {}, {"elapsed_ms": 0, "requested": 0, "exported": 0, "reused": 0, "failed": 0, "materialized_bytes": 0}
    if len(requested_packages) > 150:
        raise RuntimeError("Structural extraction batch exceeds the 150-package limit.")
    cache_root = adapter.cache_root(config, label)
    cache_root.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(cache_root, 0o700)
    input_path = cache_root / "targets.txt"
    package_text = "\n".join(requested_packages) + "\n"
    if not input_path.exists():
        _private_write(input_path, package_text)
    elif input_path.read_text(encoding="utf-8") != package_text:
        raise RuntimeError("Cached structural query list does not match this tool version.")
    output_root = cache_root / "exports"
    output_root.mkdir(mode=0o700, exist_ok=True)
    os.chmod(output_root, 0o700)
    dotnet = Path(str(config.get("paths", {}).get("dotnetSdk", ""))).expanduser() / "dotnet"
    if not dotnet.is_file():
        raise RuntimeError("The isolated .NET SDK configured for Aphidex is unavailable.")
    command = [
        str(dotnet), "run", "--no-build", "--project", str(ROOT / "tool/game-reader-poc/GameReaderPoc.csproj"), "--",
        "export-batch", "--profile", adapter.profile,
        "--assets-file", str(input_path.relative_to(scratch)),
        "--out-dir", str(output_root.relative_to(scratch)), "--limit", str(max(4, len(requested_packages))),
    ]
    started = time.perf_counter()
    process = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, timeout=240)
    elapsed_ms = int((time.perf_counter() - started) * 1000)
    if process.returncode:
        reason = process.stderr.strip().splitlines()[-1] if process.stderr.strip() else "reader batch failed"
        raise RuntimeError(f"{adapter.profile} reader could not export the bounded structural sample: {reason}")
    batch = json.loads(process.stdout.strip().splitlines()[-1])
    packages: dict[str, list[dict[str, Any]]] = {}
    for package in requested_packages:
        path = output_root / "Content" / Path(package.removeprefix("/Game/") + ".json")
        if not path.is_file():
            packages[package] = []
            continue
        packages[package] = json.loads(path.read_text(encoding="utf-8-sig"))
    return packages, {
        "elapsed_ms": elapsed_ms,
        "requested": batch.get("requested", 0),
        "exported": batch.get("exported", 0),
        "reused": batch.get("reused", 0),
        "failed": batch.get("failed", 0),
        "materialized_bytes": batch.get("totalBytes", 0),
    }


def _one_export(exports: list[dict[str, Any]], name: str) -> dict[str, Any] | None:
    return next((item for item in exports if item.get("Name") == name), None)


def _table_export(exports: list[dict[str, Any]]) -> dict[str, Any] | None:
    return next((item for item in exports if item.get("Class") == "UScriptClass'DataTable'"), None)


def _row_evidence(exports: list[dict[str, Any]], terms: tuple[str, ...]) -> dict[str, Any]:
    table = _table_export(exports)
    if not table:
        return {"present": False, "rows": {}, "references": {}, "count": 0}
    rows = table_entity_rows(table, terms)
    all_rows = row_shapes(table)
    raw_rows = table.get("Rows", {})
    if isinstance(raw_rows, dict):
        all_row_values = raw_rows
    elif isinstance(raw_rows, list):
        all_row_values = {str(row.get("Name") or row.get("Key") or row.get("RowName") or index): row.get("Value", row) for index, row in enumerate(raw_rows) if isinstance(row, dict)}
    else:
        all_row_values = {}
    row_values = {name: all_row_values[name] for name in rows if name in all_row_values}
    creature_assets = {}
    for name, value in all_row_values.items():
        creature = value.get("Creature") if isinstance(value, dict) else None
        path = creature.get("AssetPathName") if isinstance(creature, dict) else None
        if isinstance(path, str) and path.startswith("/Game/"):
            creature_assets[name] = path.split(".", 1)[0].rstrip("/")
    return {
        "present": True,
        "count": len(raw_rows) if isinstance(raw_rows, (dict, list)) else 0,
        "rows": rows,
        "all_rows": all_rows,
        "creature_asset_paths": creature_assets,
        "references": {name: sorted(reference_packages(value)) for name, value in row_values.items()},
    }


def _compare_rows(left: dict[str, Any], right: dict[str, Any]) -> dict[str, Any]:
    names = compare_name_sets(set(left), set(right))
    differences = []
    identical_shapes = []
    for name in names["identical"]:
        a, b = left[name], right[name]
        if a == b:
            identical_shapes.append(name)
            continue
        a_fields = set(a.get("fields", {})) if a.get("type") == "object" else set(a.get("keys", []))
        b_fields = set(b.get("fields", {})) if b.get("type") == "object" else set(b.get("keys", []))
        fields = compare_name_sets(a_fields, b_fields)
        differences.append({"row": name, "fields": fields, "field_shapes_differ": True})
    names["field_differences"] = differences
    names["identical_shapes"] = identical_shapes
    return names


def _blueprint_exports(exports: list[dict[str, Any]]) -> tuple[dict[str, Any] | None, dict[str, Any] | None]:
    classes = [item for item in exports if item.get("Class") == "UScriptClass'BlueprintGeneratedClass'" and not str(item.get("Name", "")).startswith("Default__")]
    if not classes:
        return None, None
    generated = sorted(classes, key=lambda item: str(item.get("Name", "")).casefold())[0]
    default = next((item for item in exports if item.get("Name") == f"Default__{generated.get('Name')}"), None)
    return generated, default


def _shared_creature_crosswalk(maine: dict[str, str], augusta: dict[str, str]) -> list[dict[str, str]]:
    return [
        {"row": row, "maine_package": maine[row], "augusta_package": augusta[row], "package_path_equal": str(maine[row]).casefold() == str(augusta[row]).casefold()}
        for row in sorted(set(maine) & set(augusta), key=str.casefold)
    ]


def _snapshot_public(adapter: GameAdapter) -> dict[str, str]:
    return {key: str(adapter.snapshot[key]) for key in ("game", "branch", "build_id", "engine") if key in adapter.snapshot.keys()}


def compare(config_path: Path | None = None) -> dict[str, Any]:
    started = time.perf_counter()
    config_path = config_path or ROOT / "docs/extractor-v2/device.local.json"
    config = json.loads(config_path.read_text(encoding="utf-8"))
    db_path = Path(config["phase2"]["databasePath"]).expanduser()
    db = phase2.init_db(db_path)
    try:
        adapters = [adapter_type(config, db) for adapter_type in ADAPTERS]
    finally:
        db.close()
    packages: dict[str, dict[str, list[dict[str, Any]]]] = {}
    metrics: dict[str, Any] = {}
    for adapter in adapters:
        packages[adapter.game], metrics[adapter.game] = _export_snapshot(config, adapter)

    creature_package, variant_package, bestiary_package, character_package = BASE_PACKAGES
    g1_creature = packages["grounded1"][creature_package]
    g2_creature = packages["grounded2"][creature_package]
    g1_variant = packages["grounded1"][variant_package]
    g2_variant = packages["grounded2"][variant_package]
    bp_class_name, cdo_name = "BP_BlackOxBeetle_C", "Default__BP_BlackOxBeetle_C"
    blueprint_comparisons = {}
    for name in (bp_class_name, cdo_name):
        left, right = _one_export(g1_creature, name), _one_export(g2_creature, name)
        blueprint_comparisons[name] = compare_exports(left, right) if left and right else {"relation": "missing_from_one_or_both", "maine_present": bool(left), "augusta_present": bool(right)}
    for name in ("BP_BlackOxBeetle_ORC_C", "Default__BP_BlackOxBeetle_ORC_C"):
        left, right = _one_export(g1_variant, name), _one_export(g2_variant, name)
        blueprint_comparisons[name] = compare_exports(left, right) if left and right else {"relation": "missing_from_one_or_both", "maine_present": bool(left), "augusta_present": bool(right)}

    row_comparisons = {}
    availability = {}
    bestiary_rows: tuple[dict[str, Any], dict[str, Any]] | None = None
    for table_package in (bestiary_package, character_package):
        table_name = table_package.rsplit("/", 1)[-1]
        left_rows = _row_evidence(packages["grounded1"][table_package], ("blackox", "black_ox", "termiteking"))
        right_rows = _row_evidence(packages["grounded2"][table_package], ("blackox", "black_ox", "termiteking"))
        row_comparisons[table_name] = {
            "maine_row_count": left_rows["count"],
            "augusta_row_count": right_rows["count"],
            "entity_rows": _compare_rows(left_rows["rows"], right_rows["rows"]),
            "all_rows": _compare_rows(left_rows["all_rows"], right_rows["all_rows"]),
            "entity_row_references": {"maine": left_rows["references"], "augusta": right_rows["references"]},
        }
        if table_name == "Table_Bestiary":
            bestiary_rows = left_rows, right_rows
            availability = {
                "asset_packages_present_in_both": {creature_package: bool(g1_creature and g2_creature), variant_package: bool(g1_variant and g2_variant)},
                "bestiary_row_matches": {"maine": sorted(left_rows["rows"]), "augusta": sorted(right_rows["rows"])},
                "gameplay_availability": "not_inferred_from_asset_or_bestiary_presence; spawn/runtime evidence required",
            }

    if bestiary_rows is None:
        raise RuntimeError("The selected snapshots did not export their Bestiary tables.")
    shared_creature_rows = _shared_creature_crosswalk(
        bestiary_rows[0]["creature_asset_paths"],
        bestiary_rows[1]["creature_asset_paths"],
    )[:MAX_SHARED_CREATURE_ROWS]
    base_package_set = set(BASE_PACKAGES)
    extra_packages = {
        "grounded1": tuple(sorted({item["maine_package"] for item in shared_creature_rows} - base_package_set)),
        "grounded2": tuple(sorted({item["augusta_package"] for item in shared_creature_rows} - base_package_set)),
    }
    for adapter in adapters:
        extra, batch_metrics = _export_snapshot(config, adapter, extra_packages[adapter.game], label="shared-creatures")
        packages[adapter.game].update(extra)
        metrics[adapter.game]["shared_creature_batch"] = batch_metrics

    relation_counts: dict[str, dict[str, int]] = {"class": {}, "default_object": {}}
    shared_creature_matrix: dict[str, Any] = {}
    for pair in shared_creature_rows:
        m_class, m_default = _blueprint_exports(packages["grounded1"].get(pair["maine_package"], []))
        a_class, a_default = _blueprint_exports(packages["grounded2"].get(pair["augusta_package"], []))
        entries = {}
        for key, left, right in (("class", m_class, a_class), ("default_object", m_default, a_default)):
            if left is None or right is None:
                result = {"relation": "missing_from_one_or_both", "maine_present": left is not None, "augusta_present": right is not None}
            else:
                result = compare_exports(left, right)
            entries[key] = result
            relation = result["relation"]
            relation_counts[key][relation] = relation_counts[key].get(relation, 0) + 1
        shared_creature_matrix[pair["row"]] = {**pair, **entries}

    verify_db = phase2.init_db(db_path)
    try:
        verified = [adapter_type(config, verify_db) for adapter_type in ADAPTERS]
        if any(before.snapshot_id != after.snapshot_id for before, after in zip(adapters, verified)):
            raise RuntimeError("A game snapshot changed while building the structural matrix; no matrix was saved.")
    finally:
        verify_db.close()

    report = {
        "schema": "aphidex-structure-matrix-v1",
        "core_version": CORE_VERSION,
        "entity_crosswalk": {"technical_family": "shared Bestiary row keys", "maine_catalog_key": "BlackOx", "match_basis": "shared Bestiary row key plus each game's own Creature AssetPathName reference", "availability_claim": False},
        "snapshots": {adapter.game: _snapshot_public(adapter) for adapter in adapters},
        "source_packages": list(BASE_PACKAGES),
        "blueprint_comparisons": blueprint_comparisons,
        "table_row_comparisons": row_comparisons,
        "shared_creature_blueprints": {"rows_discovered": len(shared_creature_rows), "relation_counts": relation_counts, "by_row": shared_creature_matrix},
        "availability": availability,
        "metrics": {"per_game": metrics, "elapsed_ms": int((time.perf_counter() - started) * 1000)},
        "limitations": [
            "Bestiary rows are shape-compared automatically; Blueprint class/default-object comparisons are limited to shared rows with direct Creature package references.",
            "Properties and references describe static package structure; no gameplay values are copied across games.",
            "Presence of a package or Bestiary row does not establish spawn or runtime availability.",
            "The Game Reader export reflects each locally active build and its configured mapping.",
        ],
    }
    stable_content = {key: value for key, value in report.items() if key != "metrics"}
    report["matrix_sha256"] = digest_json(stable_content)
    outdir = Path(config["readerProfiles"]["g1"]["scratchRoot"]).expanduser().resolve() / "data-engine" / "structure-matrix-baselines"
    outdir.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(outdir, 0o700)
    outpath = outdir / f"{adapters[0].snapshot_id}-{adapters[1].snapshot_id}-core{CORE_VERSION}.json"
    if outpath.exists():
        existing = json.loads(outpath.read_text(encoding="utf-8"))
        if existing.get("matrix_sha256") != report["matrix_sha256"]:
            raise RuntimeError("A structural matrix already exists for these snapshots but differs; it was preserved.")
        report["cache_hit"] = True
    else:
        report["cache_hit"] = False
        _private_write(outpath, json.dumps(report, ensure_ascii=False, sort_keys=True, indent=2) + "\n")
    report["local_baseline"] = "persisted" if not report["cache_hit"] else "reused"
    return report


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Generate a bounded Maine/Augusta structure matrix.")
    parser.add_argument("compare", choices=("compare",))
    parser.add_argument("--config")
    args = parser.parse_args(argv)
    try:
        result = compare(Path(args.config).expanduser() if args.config else None)
        compact = {
            "schema": result["schema"],
            "matrix_sha256": result["matrix_sha256"],
            "cache_hit": result["cache_hit"],
            "snapshots": {game: {"branch": info.get("branch"), "build_id": info.get("build_id"), "engine": info.get("engine")} for game, info in result["snapshots"].items()},
            "blueprints": {name: {"relation": value.get("relation"), "identical_properties": len(value.get("properties", {}).get("identical", [])), "maine_only": len(value.get("properties", {}).get("maine_exclusive", [])), "augusta_only": len(value.get("properties", {}).get("augusta_exclusive", [])), "shared_references": len(value.get("references", {}).get("shared", [])), "maine_references": len(value.get("references", {}).get("maine_exclusive", [])), "augusta_references": len(value.get("references", {}).get("augusta_exclusive", []))} for name, value in result["blueprint_comparisons"].items()},
            "tables": {name: {"maine_rows": value["maine_row_count"], "augusta_rows": value["augusta_row_count"], "entity_rows_identical": value["entity_rows"]["identical"], "maine_only": value["entity_rows"]["maine_exclusive"], "augusta_only": value["entity_rows"]["augusta_exclusive"], "row_reference_counts": {side: {row: len(refs) for row, refs in value["entity_row_references"][side].items()} for side in ("maine", "augusta")}} for name, value in result["table_row_comparisons"].items()},
            "all_table_row_shapes": {name: {"same_name_rows": len(value["all_rows"]["identical"]), "maine_only": len(value["all_rows"]["maine_exclusive"]), "augusta_only": len(value["all_rows"]["augusta_exclusive"]), "field_shape_differences": len(value["all_rows"]["field_differences"])} for name, value in result["table_row_comparisons"].items()},
            "shared_creature_blueprints": {"rows_compared": result["shared_creature_blueprints"]["rows_discovered"], "same_package_path": sum(1 for item in result["shared_creature_blueprints"]["by_row"].values() if item["package_path_equal"]), "different_package_path": sum(1 for item in result["shared_creature_blueprints"]["by_row"].values() if not item["package_path_equal"]), "class_relations": result["shared_creature_blueprints"]["relation_counts"]["class"], "default_object_relations": result["shared_creature_blueprints"]["relation_counts"]["default_object"]},
            "availability": result["availability"],
            "metrics": result["metrics"],
        }
        print(json.dumps(compact, ensure_ascii=False, separators=(",", ":")))
        return 0
    except (OSError, RuntimeError, ValueError, sqlite3.Error, phase2.Phase2Error, subprocess.SubprocessError) as exc:
        print(json.dumps({"status": "blocked", "reason": str(exc)}, ensure_ascii=False), file=sys.stderr)
        return 3


if __name__ == "__main__":
    raise SystemExit(main())
