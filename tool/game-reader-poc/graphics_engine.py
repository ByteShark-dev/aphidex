#!/usr/bin/env python3
"""Selective graphics discovery, CUE4Parse export, validation and archival."""
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import os
import shutil
import sqlite3
import struct
import subprocess
import sys
import tarfile
import tempfile
import time
import zlib
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CONFIG = ROOT / "docs/extractor-v2/device.local.json"
DECODER_VERSION = "CUE4Parse-Conversion/1.2.2.202612"
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
GAME_ALIASES = {"g1": "grounded1", "maine": "grounded1", "grounded1": "grounded1",
                "g2": "grounded2", "augusta": "grounded2", "grounded2": "grounded2"}

GRAPHIC_TYPES = ("creature-card", "gold-card", "item-icon", "map", "texture")


def connect(config: dict[str, Any]) -> sqlite3.Connection:
    db_path = Path(config["phase2"]["databasePath"]).expanduser()
    db_path.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(db_path, timeout=30)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA busy_timeout=30000")
    db.execute("""CREATE TABLE IF NOT EXISTS graphics_assets (
        snapshot_id TEXT NOT NULL, game TEXT NOT NULL, asset_path TEXT NOT NULL,
        entity_id TEXT NOT NULL DEFAULT '', resource_type TEXT NOT NULL,
        source_mip_sha256 TEXT, decoded_rgba_sha256 TEXT, png_sha256 TEXT,
        width INTEGER, height INTEGER, mip_count INTEGER, alpha_pixels INTEGER,
        source_pixel_format TEXT, decoded_pixel_format TEXT,
        decoder_version TEXT NOT NULL, validation_status TEXT NOT NULL,
        active_path TEXT, archived_path TEXT, metadata_path TEXT, metadata_json TEXT NOT NULL,
        created_at TEXT NOT NULL,
        PRIMARY KEY(snapshot_id, asset_path, entity_id, resource_type, decoder_version)
    )""")
    columns = {row[1] for row in db.execute("PRAGMA table_info(graphics_assets)")}
    if "metadata_path" not in columns:
        db.execute("ALTER TABLE graphics_assets ADD COLUMN metadata_path TEXT")
    db.execute("""CREATE TABLE IF NOT EXISTS graphics_archive_runs (
        archive_id TEXT PRIMARY KEY, game TEXT NOT NULL, snapshot_id TEXT NOT NULL,
        archive_path TEXT NOT NULL, archive_sha256 TEXT NOT NULL, file_count INTEGER NOT NULL,
        bytes INTEGER NOT NULL, evicted_count INTEGER NOT NULL, status TEXT NOT NULL,
        created_at TEXT NOT NULL, verified_at TEXT
    )""")
    # Normalize earlier rows only when their game-rooted path has an exact Asset Index match.
    for game, prefix in (("grounded1", "Maine/"), ("grounded2", "Augusta/")):
        db.execute("""UPDATE graphics_assets AS g SET asset_path=? || g.asset_path
            WHERE g.game=? AND substr(g.asset_path,1,?)<>?
              AND EXISTS (SELECT 1 FROM snapshot_assets a WHERE a.snapshot_id=g.snapshot_id
                          AND a.asset_path=? || g.asset_path)""",
                   (prefix, game, len(prefix), prefix, prefix))
    db.commit()
    return db


def config_read(path: Path) -> dict[str, Any]:
    data = json.loads(path.read_text(encoding="utf-8"))
    if not data.get("storageBudget", {}).get("rootPath"):
        raise ValueError("private device config has no extractor storage root")
    return data


def selected_snapshot(db: sqlite3.Connection, game_arg: str, snapshot_id: str | None = None) -> sqlite3.Row:
    game = GAME_ALIASES.get(game_arg.casefold())
    if not game:
        raise ValueError(f"unknown game: {game_arg}")
    if snapshot_id:
        row = db.execute("SELECT * FROM snapshots WHERE snapshot_id=? AND game=?", (snapshot_id, game)).fetchone()
    else:
        row = db.execute("SELECT * FROM snapshots WHERE game=? ORDER BY last_seen DESC LIMIT 1", (game,)).fetchone()
    if row is None:
        raise ValueError(f"no indexed snapshot for {game}")
    return row


def classify_asset(asset_path: str) -> set[str]:
    path = asset_path.casefold().replace("\\", "/")
    result: set[str] = set()
    if "/creaturecards/gold/" in path:
        result.add("gold-card")
    elif "/creaturecards/" in path:
        result.add("creature-card")
    if "/icons/" in path or "/icon_" in path or "/icons_" in path:
        result.add("item-icon")
    if "/ui/map/" in path or "/ui/images/map" in path or "mapoverlay" in path:
        result.add("map")
    base_name = path.rsplit("/", 1)[-1]
    if path.endswith((".uasset", ".uexp")) and ("/textures/" in path or base_name.startswith(("t_", "texture_"))):
        result.add("texture")
    return result


def _reference_index(db: sqlite3.Connection, snapshot_id: str) -> dict[str, list[str]]:
    refs: dict[str, list[str]] = {}
    rows = db.execute("""SELECT e.target_path, n.package_path, n.object_name
        FROM graph_edges e LEFT JOIN graph_nodes n
          ON n.snapshot_id=e.snapshot_id AND n.node_id=e.source_node
        WHERE e.snapshot_id=? AND e.target_path IS NOT NULL""", (snapshot_id,))
    for target, source_package, source_object in rows:
        if not target:
            continue
        normalized = str(target).replace("\\", "/").strip()
        for prefix in ("/Game/", "/Augusta/", "/Maine/"):
            if normalized.casefold().startswith(prefix.casefold()):
                normalized = normalized[len(prefix):]
                break
        normalized = normalized.removesuffix(".uasset")
        if source_package:
            refs.setdefault(normalized.casefold(), []).append(f"{source_package}.{source_object or ''}".rstrip("."))
    return refs


def discover(db: sqlite3.Connection, snapshot: sqlite3.Row, kind: str, limit: int = 20) -> dict[str, Any]:
    refs = _reference_index(db, snapshot["snapshot_id"])
    counts = {item: 0 for item in GRAPHIC_TYPES}
    samples: list[dict[str, Any]] = []
    rows = db.execute("SELECT asset_path FROM snapshot_assets WHERE snapshot_id=? ORDER BY asset_path", (snapshot["snapshot_id"],))
    for (asset_path,) in rows:
        kinds = classify_asset(asset_path)
        for item in kinds:
            counts[item] += 1
        matches = kinds if kind == "all" else ({kind} & kinds)
        if not matches or len(samples) >= limit:
            continue
        asset_key = str(asset_path).replace("\\", "/").removesuffix(".uasset").casefold()
        referring_nodes = refs.get(asset_key, [])
        samples.append({"asset": asset_path, "candidateTypes": sorted(matches),
                        "graphReferences": referring_nodes[:8],
                        "associationVerified": bool(referring_nodes),
                        "status": "direct_graph_reference" if referring_nodes else "path_candidate_class_unverified"})
    return {"game": snapshot["game"], "snapshot": snapshot["snapshot_id"], "branch": snapshot["branch"],
            "build": snapshot["build_id"], "candidateCounts": counts, "sampleLimit": limit,
            "samples": samples, "note": "Path inventory narrows candidates; only CUE4Parse export validation establishes Texture2D."}


def validate_png(path: Path) -> dict[str, Any]:
    data = path.read_bytes()
    if not data.startswith(PNG_SIGNATURE):
        raise ValueError("output is not a PNG")
    offset = len(PNG_SIGNATURE)
    width = height = color_type = bit_depth = None
    idat: list[bytes] = []
    ended = False
    while offset < len(data):
        if offset + 12 > len(data):
            raise ValueError("truncated PNG chunk header")
        length = struct.unpack_from(">I", data, offset)[0]
        kind = data[offset + 4:offset + 8]
        end = offset + 12 + length
        if end > len(data):
            raise ValueError("truncated PNG chunk body")
        payload = data[offset + 8:offset + 8 + length]
        expected_crc = struct.unpack_from(">I", data, offset + 8 + length)[0]
        if zlib.crc32(kind + payload) & 0xffffffff != expected_crc:
            raise ValueError(f"PNG CRC mismatch in {kind!r}")
        if kind == b"IHDR":
            if len(payload) != 13:
                raise ValueError("invalid PNG IHDR size")
            width, height, bit_depth, color_type = struct.unpack_from(">IIBB", payload)
        elif kind == b"IDAT":
            idat.append(payload)
        elif kind == b"IEND":
            ended = True
            break
        offset = end
    if not ended or not width or not height or not idat:
        raise ValueError("PNG missing dimensions, image data or IEND")
    pixels = zlib.decompress(b"".join(idat))
    channels = {0: 1, 2: 3, 4: 2, 6: 4}.get(color_type)
    if channels is None or bit_depth != 8:
        raise ValueError("PNG channel format is unsupported for validated export")
    if len(pixels) != height * (1 + width * channels):
        raise ValueError("PNG decompressed pixel payload has inconsistent dimensions")
    alpha_pixels = 0
    if color_type == 6:
        for row in range(height):
            start = row * (1 + width * channels) + 1
            alpha_pixels += sum(1 for alpha in pixels[start + 3:start + width * channels:4] if alpha != 255)
    return {"width": width, "height": height, "bitDepth": bit_depth, "colorType": color_type,
            "channelCount": channels, "alphaPixels": alpha_pixels, "pngSha256": hashlib.sha256(data).hexdigest(),
            "bytes": len(data)}


def _safe_asset_path(asset: str) -> str:
    path = PurePosixPath(asset.replace("\\", "/"))
    if path.is_absolute() or ".." in path.parts:
        raise ValueError("asset path must be a relative indexed path")
    return str(path)


def run_texture(config: dict[str, Any], snapshot: sqlite3.Row, asset_path: str,
                resource_type: str, entity_id: str, object_name: str | None,
                config_path: Path) -> dict[str, Any]:
    import storage_budget
    storage_budget.enforce_write_budget(config_path)
    asset_path = _safe_asset_path(asset_path)
    if resource_type not in GRAPHIC_TYPES:
        raise ValueError(f"unsupported graphics type: {resource_type}")
    storage = Path(config["storageBudget"]["rootPath"]).expanduser().resolve()
    output_root = storage / "scratch" / "graphics" / snapshot["game"] / snapshot["snapshot_id"]
    output_root.mkdir(parents=True, exist_ok=True, mode=0o700)
    basename = hashlib.sha256(f"{asset_path}|{resource_type}|{entity_id}".encode()).hexdigest()[:20]
    out_path = output_root / f"{basename}.png"
    metadata_path = Path(str(out_path) + ".json")
    if out_path.exists() or metadata_path.exists():
        raise FileExistsError(f"refusing to overwrite existing graphics output: {out_path.name}")
    config_reader = config.get("readerProfiles", {}).get("g1" if snapshot["game"] == "grounded1" else "g2", {})
    dotnet_root = Path(config["paths"]["dotnetSdk"]).expanduser() if config.get("paths", {}).get("dotnetSdk") else None
    dotnet = (dotnet_root / "dotnet") if dotnet_root else Path(shutil.which("dotnet") or "")
    if not dotnet.is_file():
        raise FileNotFoundError("configured .NET SDK executable is unavailable")
    profile = "g1" if snapshot["game"] == "grounded1" else "g2"
    project_prefix = "Maine/" if snapshot["game"] == "grounded1" else "Augusta/"
    reader_asset = asset_path[len(project_prefix):] if asset_path.startswith(project_prefix) else asset_path
    if reader_asset.startswith("Engine/"):
        reader_asset = "/" + reader_asset
    build_root = storage / "scratch" / "phase5" / "build"
    package_cache = storage / "packages"
    env = os.environ.copy()
    env["NUGET_PACKAGES"] = str(package_cache)
    env["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1"
    env["DOTNET_NOLOGO"] = "1"
    project = ROOT / "tool/game-reader-poc/GameReaderPoc.csproj"
    reader_dll = build_root / "bin/Debug/net10.0/GameReaderPoc.dll"
    sources = [project, ROOT / "tool/game-reader-poc/Program.cs", ROOT / "tool/game-reader-poc/Directory.Packages.props"]
    if not reader_dll.is_file() or any(path.stat().st_mtime_ns > reader_dll.stat().st_mtime_ns for path in sources):
        build_cmd = [str(dotnet), "build", str(project), "--no-restore", "--verbosity", "quiet",
                     "-p:BaseIntermediateOutputPath=" + str(build_root / "obj") + "/",
                     "-p:MSBuildProjectExtensionsPath=" + str(build_root / "obj") + "/",
                     "-p:BaseOutputPath=" + str(build_root / "bin") + "/"]
        built = subprocess.run(build_cmd, cwd=ROOT, env=env, capture_output=True, text=True, timeout=900)
        if built.returncode != 0:
            raise RuntimeError("CUE4Parse reader build failed; detailed diagnostics are available from the build command")
    cmd = [str(dotnet), str(reader_dll), "texture", "--profile", profile,
           "--asset", reader_asset, "--out", str(out_path.relative_to(storage / "scratch"))]
    if object_name:
        cmd.extend(["--object", object_name])
    started = time.monotonic()
    result = subprocess.run(cmd, cwd=ROOT, env=env, capture_output=True, text=True, timeout=900)
    log_root = storage / "scratch" / "graphics" / "logs"
    log_root.mkdir(parents=True, exist_ok=True, mode=0o700)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    (log_root / f"{stamp}-{basename}.log").write_text(result.stdout + "\n--- stderr ---\n" + result.stderr, encoding="utf-8")
    if result.returncode != 0:
        for path in (out_path, metadata_path):
            if path.exists() and path.is_file():
                path.unlink()
        raise RuntimeError(f"CUE4Parse texture export failed ({result.returncode}); detailed log kept locally")
    metadata = json.loads(next(line for line in reversed(result.stdout.splitlines()) if line.startswith("{")))
    png_validation = validate_png(out_path)
    if (metadata["width"], metadata["height"]) != (png_validation["width"], png_validation["height"]):
        raise ValueError("PNG dimensions do not match CUE4Parse decoded dimensions")
    if metadata["pngSha256"] != png_validation["pngSha256"]:
        raise ValueError("PNG checksum does not match CUE4Parse metadata")
    metadata["validation"] = png_validation
    metadata["elapsedMs"] = round((time.monotonic() - started) * 1000)
    metadata["entityId"] = entity_id or None
    metadata["resourceType"] = resource_type
    metadata["indexedAsset"] = asset_path
    metadata["snapshot"] = snapshot["snapshot_id"]
    metadata["activePath"] = str(out_path)
    metadata["metadataPath"] = str(metadata_path)
    metadata_path.write_text(json.dumps(metadata, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    return metadata


def run_texture_batch(config: dict[str, Any], db: sqlite3.Connection, snapshot: sqlite3.Row,
                      resource_type: str, limit: int, config_path: Path) -> dict[str, Any]:
    import storage_budget
    if not 1 <= limit <= 250:
        raise ValueError("batch limit must be between 1 and 250 assets")
    storage_budget.enforce_write_budget(config_path)
    storage = Path(config["storageBudget"]["rootPath"]).expanduser().resolve()
    scratch = storage / "scratch"
    output_root = scratch / "graphics" / snapshot["game"] / snapshot["snapshot_id"]
    output_root.mkdir(parents=True, exist_ok=True, mode=0o700)
    assets = []
    cached = 0
    for (asset,) in db.execute("SELECT asset_path FROM snapshot_assets WHERE snapshot_id=? ORDER BY asset_path", (snapshot["snapshot_id"],)):
        if resource_type not in classify_asset(asset):
            continue
        existing = db.execute("""SELECT active_path FROM graphics_assets WHERE snapshot_id=? AND asset_path=?
            AND resource_type=? AND validation_status='validated' ORDER BY created_at DESC LIMIT 1""",
            (snapshot["snapshot_id"], asset, resource_type)).fetchone()
        if existing and existing["active_path"] and Path(existing["active_path"]).is_file():
            cached += 1
            continue
        assets.append(asset)
    selected = assets[:limit]
    if not selected:
        return {"game": snapshot["game"], "snapshot": snapshot["snapshot_id"], "type": resource_type,
                "candidates": len(assets) + cached, "processed": 0, "validated": 0, "failed": 0,
                "cached": cached, "failuresByCause": {}, "elapsedMs": 0}

    profile = "g1" if snapshot["game"] == "grounded1" else "g2"
    project_prefix = "Maine/" if snapshot["game"] == "grounded1" else "Augusta/"
    requests = []
    output_by_asset: dict[str, tuple[Path, Path]] = {}
    for asset in selected:
        basename = hashlib.sha256(f"{asset}|{resource_type}|".encode()).hexdigest()[:20]
        image = output_root / f"{basename}.png"
        metadata = Path(str(image) + ".json")
        if image.exists() or metadata.exists():
            raise FileExistsError(f"refusing to overwrite existing batch graphics output: {basename}")
        reader_asset = asset[len(project_prefix):] if asset.startswith(project_prefix) else asset
        if reader_asset.startswith("Engine/"):
            reader_asset = "/" + reader_asset
        requests.append({"asset": reader_asset, "object": None,
                         "out": str(image.relative_to(scratch))})
        output_by_asset[asset] = (image, metadata)

    request_id = hashlib.sha256((snapshot["snapshot_id"] + resource_type + str(time.time_ns())).encode()).hexdigest()[:16]
    request_path = scratch / "graphics" / "requests" / f"{request_id}.json"
    request_path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    request_path.write_text(json.dumps(requests, separators=(",", ":")), encoding="utf-8")
    env = os.environ.copy()
    env["NUGET_PACKAGES"] = str(storage / "packages")
    env["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1"
    env["DOTNET_NOLOGO"] = "1"
    dotnet = Path(config["paths"]["dotnetSdk"]).expanduser() / "dotnet"
    build_root = storage / "scratch" / "phase5" / "build"
    reader_dll = build_root / "bin/Debug/net10.0/GameReaderPoc.dll"
    project = ROOT / "tool/game-reader-poc/GameReaderPoc.csproj"
    sources = [project, ROOT / "tool/game-reader-poc/Program.cs", ROOT / "tool/game-reader-poc/Directory.Packages.props"]
    if not reader_dll.is_file() or any(path.stat().st_mtime_ns > reader_dll.stat().st_mtime_ns for path in sources):
        build = subprocess.run([str(dotnet), "build", str(project), "--no-restore", "--verbosity", "quiet",
                                "-p:BaseIntermediateOutputPath=" + str(build_root / "obj") + "/",
                                "-p:MSBuildProjectExtensionsPath=" + str(build_root / "obj") + "/",
                                "-p:BaseOutputPath=" + str(build_root / "bin") + "/"],
                               cwd=ROOT, env=env, capture_output=True, text=True, timeout=900)
        if build.returncode:
            raise RuntimeError("CUE4Parse batch texture build failed; diagnostics remain local to the build environment")
    command = [str(dotnet), str(reader_dll), "texture-batch", "--profile", profile,
               "--requests-file", str(request_path.relative_to(scratch))]
    started = time.monotonic()
    run = subprocess.run(command, cwd=ROOT, env=env, capture_output=True, text=True, timeout=1800)
    elapsed_ms = round((time.monotonic() - started) * 1000)
    log_root = storage / "scratch" / "graphics" / "logs"
    log_root.mkdir(parents=True, exist_ok=True, mode=0o700)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    log_path = log_root / f"{stamp}-batch-{request_id}.jsonl"
    log_path.write_text(run.stdout + "\n--- stderr ---\n" + run.stderr, encoding="utf-8")
    request_path.unlink(missing_ok=True)
    if run.returncode:
        for image, metadata in output_by_asset.values():
            image.unlink(missing_ok=True)
            metadata.unlink(missing_ok=True)
        raise RuntimeError(f"CUE4Parse batch command failed ({run.returncode}); detailed log kept locally")

    failures: dict[str, int] = {}
    validated = 0
    rows = [json.loads(line) for line in run.stdout.splitlines() if line.startswith("{")]
    with db:
        for row in rows:
            asset = next((candidate for candidate in selected
                          if output_by_asset[candidate][0].relative_to(scratch).as_posix() == row.get("output")), None)
            if asset is None:
                failures["unmatched_batch_result"] = failures.get("unmatched_batch_result", 0) + 1
                continue
            image, metadata_path = output_by_asset[asset]
            if row.get("status") != "ok":
                cause = row.get("errorType", "unknown") + ": " + row.get("error", "")[:120]
                failures[cause] = failures.get(cause, 0) + 1
                image.unlink(missing_ok=True)
                metadata_path.unlink(missing_ok=True)
                continue
            metadata = row["result"]
            try:
                validation = validate_png(image)
                if (metadata["width"], metadata["height"]) != (validation["width"], validation["height"]):
                    raise ValueError("PNG dimensions differ from CUE4Parse")
                if metadata["pngSha256"] != validation["pngSha256"]:
                    raise ValueError("PNG checksum differs from CUE4Parse")
            except (OSError, ValueError, KeyError, zlib.error) as exc:
                cause = type(exc).__name__ + ": " + str(exc)[:120]
                failures[cause] = failures.get(cause, 0) + 1
                image.unlink(missing_ok=True)
                metadata_path.unlink(missing_ok=True)
                continue
            metadata.update({"validation": validation, "elapsedMs": elapsed_ms,
                             "entityId": None, "resourceType": resource_type,
                             "snapshot": snapshot["snapshot_id"], "activePath": str(image),
                             "metadataPath": str(metadata_path), "indexedAsset": asset})
            duplicate = db.execute("""SELECT snapshot_id,active_path FROM graphics_assets
                WHERE source_mip_sha256=? AND decoded_rgba_sha256=? AND png_sha256=? AND decoder_version=?
                  AND validation_status='validated' AND active_path IS NOT NULL ORDER BY created_at LIMIT 1""",
                (metadata.get("sourceMipSha256"), metadata["decodedRgbaSha256"], metadata["pngSha256"], DECODER_VERSION)).fetchone()
            if duplicate and Path(duplicate["active_path"]).is_file() and Path(duplicate["active_path"]).resolve() != image.resolve():
                image.unlink()
                metadata["activePath"] = duplicate["active_path"]
                metadata["contentCacheReused"] = True
                metadata["contentCacheSourceSnapshot"] = duplicate["snapshot_id"]
            metadata_path.write_text(json.dumps(metadata, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
            record_result(db, snapshot, metadata, commit=False)
            validated += 1
    return {"game": snapshot["game"], "snapshot": snapshot["snapshot_id"], "type": resource_type,
            "candidates": len(assets) + cached, "selected": len(selected), "processed": len(rows),
            "validated": validated, "failed": sum(failures.values()), "cached": cached,
            "failuresByCause": failures, "elapsedMs": elapsed_ms, "log": str(log_path)}


def record_result(db: sqlite3.Connection, snapshot: sqlite3.Row, result: dict[str, Any], commit: bool = True) -> None:
    db.execute("""INSERT OR REPLACE INTO graphics_assets(
        snapshot_id,game,asset_path,entity_id,resource_type,source_mip_sha256,decoded_rgba_sha256,png_sha256,
        width,height,mip_count,alpha_pixels,source_pixel_format,decoded_pixel_format,decoder_version,
        validation_status,active_path,archived_path,metadata_path,metadata_json,created_at)
        VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)""", (
        snapshot["snapshot_id"], snapshot["game"], result.get("indexedAsset", result["package"]), result.get("entityId") or "",
        result["resourceType"], result.get("sourceMipSha256"), result.get("decodedRgbaSha256"),
        result["pngSha256"], result["width"], result["height"], result["mipCount"], result["alphaPixels"],
        result["sourcePixelFormat"], result["decodedPixelFormat"], DECODER_VERSION,
        "validated" if result["validation"]["width"] == result["width"] else "failed",
        result["activePath"], None, result.get("metadataPath"), json.dumps(result, ensure_ascii=False, separators=(",", ":")),
        datetime.now(timezone.utc).isoformat()))
    if commit:
        db.commit()


def _hash_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _verify_tar(path: Path) -> tuple[list[dict[str, Any]], int]:
    with tarfile.open(path, "r:gz") as archive:
        members = archive.getmembers()
        manifest_member = next((item for item in members if item.name == "manifest.json"), None)
        if manifest_member is None:
            raise ValueError("archive lacks manifest.json")
        manifest_stream = archive.extractfile(manifest_member)
        manifest = json.load(manifest_stream)
        validated = []
        total_bytes = 0
        for record in manifest["files"]:
            name = record["archiveName"]
            if PurePosixPath(name).is_absolute() or ".." in PurePosixPath(name).parts:
                raise ValueError("archive manifest contains an unsafe path")
            member = archive.getmember(name)
            source = archive.extractfile(member)
            digest = hashlib.sha256()
            size = 0
            while chunk := source.read(1024 * 1024):
                digest.update(chunk)
                size += len(chunk)
            if digest.hexdigest() != record["sha256"] or size != record["bytes"]:
                raise ValueError(f"archive content verification failed for {name}")
            total_bytes += size
            validated.append(record)
        return validated, total_bytes


def archive_outputs(db: sqlite3.Connection, snapshot: sqlite3.Row, archive_root: Path,
                    evict: bool = False) -> dict[str, Any]:
    archive_root = archive_root.expanduser().resolve()
    archive_root.mkdir(parents=True, exist_ok=True)
    rows = db.execute("""SELECT * FROM graphics_assets WHERE snapshot_id=? AND archived_path IS NULL
        AND validation_status='validated' AND active_path IS NOT NULL ORDER BY asset_path""",
        (snapshot["snapshot_id"],)).fetchall()
    if not rows:
        return {"status": "empty", "game": snapshot["game"], "files": 0}
    sources: list[tuple[Path, str, dict[str, Any]]] = []
    seen_images: set[str] = set()
    for row in rows:
        source = Path(row["active_path"])
        metadata = Path(row["metadata_path"]) if row["metadata_path"] else source.with_name(source.name + ".json")
        if not source.is_file() or not metadata.is_file():
            raise FileNotFoundError(f"active image or metadata missing for indexed export {source.name}")
        source_key = str(source.resolve())
        if source_key not in seen_images:
            sources.append((source, str(Path("images") / source.name), {"sha256": _hash_file(source), "bytes": source.stat().st_size}))
            seen_images.add(source_key)
        sources.append((metadata, str(Path("metadata") / metadata.name), {"sha256": _hash_file(metadata), "bytes": metadata.stat().st_size}))
    archive_id = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ") + "-" + hashlib.sha256(snapshot["snapshot_id"].encode()).hexdigest()[:8]
    dest_dir = archive_root / snapshot["game"] / snapshot["snapshot_id"]
    dest_dir.mkdir(parents=True, exist_ok=True)
    final_path = dest_dir / f"graphics-{archive_id}.tar.gz"
    fd, temp_name = tempfile.mkstemp(prefix=".aphidex-graphics-", suffix=".tmp", dir=dest_dir)
    os.close(fd)
    temp_path = Path(temp_name)
    manifest_files = []
    try:
        with tarfile.open(temp_path, "w:gz", compresslevel=6) as archive:
            for source, archive_name, meta in sources:
                info = tarfile.TarInfo(archive_name)
                info.size = meta["bytes"]
                info.mtime = int(source.stat().st_mtime)
                with source.open("rb") as stream:
                    archive.addfile(info, stream)
                manifest_files.append({"archiveName": archive_name, "sha256": meta["sha256"], "bytes": meta["bytes"],
                                       "sourceName": source.name})
            payload = json.dumps({"schema": "aphidex-graphics-archive-v1", "game": snapshot["game"],
                                  "snapshot": snapshot["snapshot_id"], "sourceBuild": snapshot["build_id"],
                                  "decoder": DECODER_VERSION, "files": manifest_files},
                                 ensure_ascii=False, separators=(",", ":")).encode("utf-8")
            info = tarfile.TarInfo("manifest.json")
            info.size = len(payload)
            info.mtime = int(time.time())
            import io
            archive.addfile(info, io.BytesIO(payload))
        with temp_path.open("rb") as stream:
            os.fsync(stream.fileno())
        verified, verified_bytes = _verify_tar(temp_path)
        temp_hash = _hash_file(temp_path)
        os.replace(temp_path, final_path)
        final_hash = _hash_file(final_path)
        if final_hash != temp_hash:
            raise ValueError("archive checksum changed during atomic placement")
        if len(verified) != len(manifest_files):
            raise ValueError("archive file count differs after verification")
        evicted = 0
        with db:
            db.execute("INSERT INTO graphics_archive_runs VALUES(?,?,?,?,?,?,?,?,?,?,?)", (
                archive_id, snapshot["game"], snapshot["snapshot_id"], str(final_path), final_hash,
                len(manifest_files), verified_bytes, 0, "verified", datetime.now(timezone.utc).isoformat(),
                datetime.now(timezone.utc).isoformat()))
            for row in rows:
                db.execute("UPDATE graphics_assets SET archived_path=? WHERE snapshot_id=? AND asset_path=? AND entity_id=? AND resource_type=? AND decoder_version=?",
                            (str(final_path), row["snapshot_id"], row["asset_path"], row["entity_id"], row["resource_type"], row["decoder_version"]))
        if evict:
            for row in rows:
                active = row["active_path"]
                source = Path(active)
                shared_elsewhere = db.execute("""SELECT 1 FROM graphics_assets WHERE active_path=?
                    AND (archived_path IS NULL OR archived_path<>?) LIMIT 1""", (active, str(final_path))).fetchone()
                if source.exists() and not shared_elsewhere:
                    source.unlink()
                    evicted += 1
                metadata = Path(row["metadata_path"]) if row["metadata_path"] else source.with_name(source.name + ".json")
                if metadata.exists():
                    metadata.unlink()
                    evicted += 1
            db.execute("UPDATE graphics_archive_runs SET evicted_count=? WHERE archive_id=?", (evicted, archive_id))
            db.commit()
            db.execute("""UPDATE graphics_assets SET active_path=CASE WHEN EXISTS(SELECT 1 FROM graphics_assets other
                WHERE other.active_path=graphics_assets.active_path AND other.archived_path IS DISTINCT FROM graphics_assets.archived_path)
                THEN active_path ELSE NULL END,
                metadata_path=NULL WHERE snapshot_id=? AND archived_path=?""", (snapshot["snapshot_id"], str(final_path)))
            db.commit()
        return {"status": "verified", "archive": str(final_path), "sha256": final_hash,
                "files": len(manifest_files), "uncompressedBytes": verified_bytes,
                "archiveBytes": final_path.stat().st_size, "evictedFiles": evicted, "evictionRequested": evict}
    except Exception:
        temp_path.unlink(missing_ok=True)
        raise


def restore_archive(archive_path: Path, scratch_root: Path) -> dict[str, Any]:
    verified, total = _verify_tar(archive_path)
    target_root = scratch_root / "graphics" / "restored" / _hash_file(archive_path)[:16]
    target_root.mkdir(parents=True, exist_ok=False)
    restored = 0
    with tarfile.open(archive_path, "r:gz") as archive:
        for record in verified:
            name = PurePosixPath(record["archiveName"])
            if name.is_absolute() or ".." in name.parts:
                raise ValueError("unsafe archive entry")
            target = target_root.joinpath(*name.parts)
            target.parent.mkdir(parents=True, exist_ok=True)
            src = archive.extractfile(record["archiveName"])
            digest = hashlib.sha256()
            with target.open("xb") as out:
                while chunk := src.read(1024 * 1024):
                    digest.update(chunk)
                    out.write(chunk)
            if digest.hexdigest() != record["sha256"] or target.stat().st_size != record["bytes"]:
                raise ValueError(f"restored file verification failed: {record['archiveName']}")
            restored += 1
    return {"status": "verified", "restoredFiles": restored, "bytes": total, "destination": str(target_root)}


def backup_active_database(config: dict[str, Any]) -> dict[str, Any]:
    source_path = Path(config["phase2"]["databasePath"]).expanduser().resolve()
    archive_root_value = config.get("paths", {}).get("graphicsArchiveRoot")
    if not archive_root_value:
        raise ValueError("configure the private graphicsArchiveRoot before database backup")
    archive_root = Path(archive_root_value).expanduser().resolve()
    db_dir = archive_root / "database"
    db_dir.mkdir(parents=True, exist_ok=True)
    source = sqlite3.connect(source_path, timeout=30)
    page_size = source.execute("PRAGMA page_size").fetchone()[0]
    page_count = source.execute("PRAGMA page_count").fetchone()[0]
    required = page_size * page_count
    if shutil.disk_usage(db_dir).free < required + 128 * 1024 * 1024:
        source.close()
        raise OSError("archive destination lacks space for a consistent SQLite backup plus reserve")
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    final_path = db_dir / f"index-{stamp}.sqlite"
    temp_path = db_dir / f".{final_path.name}.partial"
    if temp_path.exists() or final_path.exists():
        source.close()
        raise FileExistsError("refusing to overwrite an existing database backup")
    target = sqlite3.connect(temp_path)
    try:
        source.backup(target, pages=2048, sleep=0.05)
        target.commit()
        check = target.execute("PRAGMA integrity_check").fetchone()[0]
        if check != "ok":
            raise sqlite3.DatabaseError(f"SQLite backup integrity check failed: {check}")
        backed_up_pages = target.execute("PRAGMA page_count").fetchone()[0]
        if backed_up_pages < page_count:
            raise sqlite3.DatabaseError("SQLite backup page count is smaller than its consistent source snapshot")
    except Exception:
        target.close()
        source.close()
        temp_path.unlink(missing_ok=True)
        raise
    target.close()
    source.close()
    with temp_path.open("rb") as stream:
        os.fsync(stream.fileno())
    digest = _hash_file(temp_path)
    os.replace(temp_path, final_path)
    manifest = {"schema": "aphidex-sqlite-backup-v1", "createdAtUtc": datetime.now(timezone.utc).isoformat(),
                "backup": final_path.name, "sha256": digest, "bytes": final_path.stat().st_size,
                "pageSize": page_size, "pageCount": backed_up_pages, "integrity": "ok",
                "method": "sqlite3.Connection.backup"}
    manifest_path = final_path.with_suffix(".json")
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    with manifest_path.open("rb") as stream:
        os.fsync(stream.fileno())
    return manifest | {"archivePath": str(final_path), "manifestPath": str(manifest_path)}


def command(args: argparse.Namespace) -> dict[str, Any]:
    config = config_read(args.config)
    budget_script = ROOT / "tool/game-reader-poc/storage_budget.py"
    if args.action == "doctor":
        root = Path(config["storageBudget"]["rootPath"]).expanduser()
        db = connect(config)
        integrity = db.execute("PRAGMA integrity_check").fetchone()[0]
        db.close()
        sdk = Path(config.get("paths", {}).get("dotnetSdk", "")) / "dotnet"
        report = subprocess.run([sys.executable, str(budget_script), "--no-record", "--config", str(args.config)], capture_output=True, text=True)
        budget = json.loads(report.stdout)
        return {"status": "ready" if integrity == "ok" and sdk.is_file() and report.returncode == 0 else "blocked",
                "dotnetConfigured": sdk.is_file(), "sqliteIntegrity": integrity, "storageBudget": budget["status"],
                "usedBytes": budget["used_bytes"]["allocated"], "archiveRootConfigured": bool(config.get("paths", {}).get("graphicsArchiveRoot"))}
    if args.action == "restore":
        root = Path(config["storageBudget"]["rootPath"]).expanduser()
        import storage_budget
        storage_budget.enforce_write_budget(args.config)
        return restore_archive(args.archive, root / "scratch")
    if args.action == "backup-db":
        return backup_active_database(config)
    db = connect(config)
    try:
        snapshot = selected_snapshot(db, args.game, getattr(args, "snapshot", None))
        if args.action == "discover":
            return discover(db, snapshot, args.type, args.limit)
        if args.action == "extract":
            expected = db.execute("SELECT 1 FROM snapshot_assets WHERE snapshot_id=? AND asset_path=?",
                                  (snapshot["snapshot_id"], _safe_asset_path(args.asset))).fetchone()
            if not expected:
                raise ValueError("asset is not present in the selected snapshot Asset Index")
            cached = db.execute("""SELECT metadata_json,active_path FROM graphics_assets
                WHERE snapshot_id=? AND asset_path=? AND entity_id=? AND resource_type=?
                  AND decoder_version=? AND validation_status='validated'""",
                (snapshot["snapshot_id"], _safe_asset_path(args.asset), args.entity_id or "", args.type, DECODER_VERSION)).fetchone()
            if cached and cached["active_path"] and Path(cached["active_path"]).is_file():
                old = json.loads(cached["metadata_json"])
                return {"status": "cached", "type": args.type, "width": old["width"], "height": old["height"],
                        "mips": old["mipCount"], "alphaPixels": old["alphaPixels"],
                        "sourceMipSha256": old.get("sourceMipSha256"), "decodedRgbaSha256": old["decodedRgbaSha256"],
                        "pngSha256": old["pngSha256"], "elapsedMs": 0,
                        "output": Path(cached["active_path"]).name, "cacheReused": True}
            result = run_texture(config, snapshot, args.asset, args.type, args.entity_id or "", args.object, args.config)
            duplicate = db.execute("""SELECT snapshot_id,active_path FROM graphics_assets
                WHERE source_mip_sha256=? AND decoded_rgba_sha256=? AND png_sha256=? AND decoder_version=?
                  AND validation_status='validated' AND active_path IS NOT NULL
                ORDER BY created_at LIMIT 1""",
                (result.get("sourceMipSha256"), result["decodedRgbaSha256"], result["pngSha256"], DECODER_VERSION)).fetchone()
            if duplicate and Path(duplicate["active_path"]).is_file():
                fresh_image = Path(result["activePath"])
                if fresh_image.resolve() != Path(duplicate["active_path"]).resolve():
                    fresh_image.unlink()
                    result["activePath"] = duplicate["active_path"]
                    result["contentCacheReused"] = True
                    result["contentCacheSourceSnapshot"] = duplicate["snapshot_id"]
                    Path(result["metadataPath"]).write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
            record_result(db, snapshot, result)
            return {"status": "validated", "type": args.type, "width": result["width"], "height": result["height"],
                    "mips": result["mipCount"], "alphaPixels": result["alphaPixels"], "sourceMipSha256": result.get("sourceMipSha256"),
                    "decodedRgbaSha256": result["decodedRgbaSha256"], "pngSha256": result["pngSha256"],
                    "elapsedMs": result["elapsedMs"], "output": Path(result["activePath"]).name,
                    "contentCacheReused": bool(result.get("contentCacheReused")),
                    "association": "owner/entity id supplied" if result.get("entityId") else "asset-level only"}
        if args.action == "extract-batch":
            if args.type not in ("creature-card", "gold-card", "item-icon", "map"):
                raise ValueError("batch extraction is limited to indexed Aphidex-oriented categories; generic textures are intentionally excluded")
            result = run_texture_batch(config, db, snapshot, args.type, args.limit, args.config)
            return result
        if args.action == "coverage":
            groups = [dict(row) for row in db.execute("SELECT resource_type,validation_status,count(*) AS records FROM graphics_assets WHERE snapshot_id=? GROUP BY resource_type,validation_status ORDER BY resource_type,validation_status", (snapshot["snapshot_id"],))]
            return {"game": snapshot["game"], "snapshot": snapshot["snapshot_id"], "records": groups}
        if args.action == "unresolved":
            candidates = discover(db, snapshot, args.type, args.limit)
            found = {row[0] for row in db.execute("SELECT asset_path FROM graphics_assets WHERE snapshot_id=? AND validation_status='validated'", (snapshot["snapshot_id"],))}
            unresolved = [item for item in candidates["samples"] if item["asset"] not in found]
            return {"game": snapshot["game"], "snapshot": snapshot["snapshot_id"], "candidateSampleLimit": args.limit,
                    "unresolvedSample": unresolved, "candidateCounts": candidates["candidateCounts"]}
        if args.action == "diff":
            previous = db.execute("SELECT * FROM snapshots WHERE game=? AND snapshot_id<>? ORDER BY last_seen DESC LIMIT 1", (snapshot["game"], snapshot["snapshot_id"])).fetchone()
            if previous is None:
                return {"status": "no_previous_snapshot", "snapshot": snapshot["snapshot_id"]}
            now = {r["asset_path"]: r for r in db.execute("SELECT * FROM graphics_assets WHERE snapshot_id=?", (snapshot["snapshot_id"],))}
            old = {r["asset_path"]: r for r in db.execute("SELECT * FROM graphics_assets WHERE snapshot_id=?", (previous["snapshot_id"],))}
            common = now.keys() & old.keys()
            changed = [p for p in sorted(common) if now[p]["source_mip_sha256"] and old[p]["source_mip_sha256"] and now[p]["source_mip_sha256"] != old[p]["source_mip_sha256"]]
            return {"game": snapshot["game"], "fromSnapshot": previous["snapshot_id"], "toSnapshot": snapshot["snapshot_id"],
                    "sameBuild": previous["build_id"] == snapshot["build_id"], "added": len(now.keys() - old.keys()),
                    "removed": len(old.keys() - now.keys()), "changedSourceMip": changed,
                    "notComparable": [p for p in sorted(common) if not now[p]["source_mip_sha256"] or not old[p]["source_mip_sha256"]]}
        if args.action == "archive":
            import storage_budget
            storage_budget.enforce_write_budget(args.config)
            archive_root = Path(config.get("paths", {}).get("graphicsArchiveRoot", ""))
            if not str(archive_root):
                raise ValueError("configure ignored paths.graphicsArchiveRoot before archival")
            return archive_outputs(db, snapshot, archive_root, args.evict)
        raise ValueError("unknown graphics action")
    finally:
        db.close()


def make_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("doctor")
    sub.add_parser("backup-db")
    for action in ("discover", "coverage", "unresolved", "diff", "archive"):
        item = sub.add_parser(action)
        item.add_argument("game")
        if action not in ("coverage", "diff", "archive"):
            item.add_argument("--type", choices=("all", *GRAPHIC_TYPES), default="all")
            item.add_argument("--limit", type=int, default=20)
        item.add_argument("--snapshot")
        if action == "archive":
            item.add_argument("--evict", action="store_true", help="Remove active copies only after a verified archive has been written.")
    extract = sub.add_parser("extract")
    extract.add_argument("game")
    extract.add_argument("--snapshot")
    extract.add_argument("--asset", required=True)
    extract.add_argument("--type", choices=GRAPHIC_TYPES, required=True)
    extract.add_argument("--entity-id", default="")
    extract.add_argument("--object")
    batch = sub.add_parser("extract-batch")
    batch.add_argument("game")
    batch.add_argument("--snapshot")
    batch.add_argument("--type", choices=("creature-card", "gold-card", "item-icon", "map"), required=True)
    batch.add_argument("--limit", type=int, default=50)
    restore = sub.add_parser("restore")
    restore.add_argument("--archive", type=Path, required=True)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = make_parser().parse_args(argv)
    try:
        report = command(args)
        print(json.dumps(report, ensure_ascii=False, separators=(",", ":")))
        return 0
    except (OSError, ValueError, RuntimeError, sqlite3.Error, subprocess.SubprocessError, KeyError, json.JSONDecodeError, tarfile.TarError) as exc:
        print(json.dumps({"status": "error", "error": str(exc)}, ensure_ascii=False, separators=(",", ":")), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
