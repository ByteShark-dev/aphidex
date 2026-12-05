#!/usr/bin/env python3
"""Branch-aware Grounded 2 detection and content-addressed snapshot index."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import uuid
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable


APP_ID_GROUNDED_2 = "2661300"
ARCHIVE_EXTENSIONS = {".pak", ".utoc", ".ucas"}
GRAPH_SCHEMA = "aphidex-graph-4"


def _canonical_graph_package(path: str) -> str:
    normalized = path.replace("\\", "/")
    if "/Content/" in normalized:
        normalized = normalized.split("/Content/", 1)[1]
    elif normalized.startswith("Content/"):
        normalized = normalized[len("Content/"):]
    if normalized.casefold().endswith((".uasset", ".umap")):
        normalized = normalized.rsplit(".", 1)[0]
    return normalized if normalized.startswith("/Game/") else "/Game/" + normalized.lstrip("/")


def _canonical_query_root(path: str) -> str:
    normalized = path.replace("\\", "/").rstrip("/")
    if not normalized.casefold().startswith("/game/"):
        normalized = "/Game/" + normalized.lstrip("/")
    if normalized.casefold().endswith((".uasset", ".umap")):
        normalized = normalized.rsplit(".", 1)[0]
    return normalized
KNOWN_STEAM_ROOTS = (
    Path.home() / ".local/share/Steam",
    Path.home() / ".steam/steam",
    Path.home() / ".steam/root",
)


class Phase2Error(RuntimeError):
    pass


def parse_vdf(source: str) -> dict[str, Any]:
    """Parse the nested quoted-key/value subset used by Steam KeyValues files."""
    token_pattern = re.compile(r'"((?:\\.|[^"\\])*)"|([{}])|//[^\r\n]*')
    tokens: list[str] = []
    for match in token_pattern.finditer(source):
        if match.group(1) is not None:
            value = re.sub(r'\\(["\\])', r'\1', match.group(1))
            tokens.append(value)
        elif match.group(2):
            tokens.append(match.group(2))

    def parse_object(position: int, nested: bool) -> tuple[dict[str, Any], int]:
        result: dict[str, Any] = {}
        while position < len(tokens):
            if tokens[position] == "}":
                if not nested:
                    raise Phase2Error("Unexpected closing brace in Steam metadata.")
                return result, position + 1
            key = tokens[position]
            if key == "{" or position + 1 >= len(tokens):
                raise Phase2Error("Malformed Steam KeyValues metadata.")
            value = tokens[position + 1]
            if value == "{":
                child, position = parse_object(position + 2, True)
                result[key] = child
            elif value == "}":
                raise Phase2Error("Missing value in Steam KeyValues metadata.")
            else:
                result[key] = value
                position += 2
        if nested:
            raise Phase2Error("Unclosed Steam KeyValues section.")
        return result, position

    parsed, end = parse_object(0, False)
    if end != len(tokens):
        raise Phase2Error("Trailing Steam KeyValues data.")
    return parsed


def _casefold_get(values: dict[str, Any], name: str, default: Any = None) -> Any:
    for key, value in values.items():
        if key.casefold() == name.casefold():
            return value
    return default


def branch_for_manifest(manifest: dict[str, Any]) -> str:
    user_config = _casefold_get(manifest, "UserConfig", {})
    beta_key = _casefold_get(user_config, "BetaKey", "") if isinstance(user_config, dict) else ""
    if beta_key in (None, "", "public"):
        return "stable"
    if str(beta_key).casefold() == "public_test_build":
        return "public_test_build"
    raise Phase2Error("Grounded 2 is on an unsupported Steam beta branch; no snapshot was created.")


def _read_vdf(path: Path) -> dict[str, Any]:
    try:
        return parse_vdf(path.read_text(encoding="utf-8", errors="replace"))
    except OSError as exc:
        raise Phase2Error("Could not read Steam installation metadata.") from exc


def _steam_roots(config: dict[str, Any]) -> list[Path]:
    configured = config.get("steamLibraryRoots", [])
    roots: list[Path] = []
    for raw in [*KNOWN_STEAM_ROOTS, *(configured if isinstance(configured, list) else [])]:
        if not raw:
            continue
        path = Path(str(raw)).expanduser()
        if path.exists():
            roots.append(path.resolve())
    libraries: set[Path] = set()
    for root in roots:
        if (root / "steamapps" / f"appmanifest_{APP_ID_GROUNDED_2}.acf").is_file():
            libraries.add(root)
        library_file = root / "steamapps" / "libraryfolders.vdf"
        if not library_file.is_file():
            continue
        data = _read_vdf(library_file)
        section = _casefold_get(data, "libraryfolders", {})
        if not isinstance(section, dict):
            continue
        libraries.add(root)
        for value in section.values():
            if isinstance(value, dict):
                raw_path = _casefold_get(value, "path")
                if raw_path:
                    libraries.add(Path(str(raw_path)).expanduser())
            elif isinstance(value, str) and Path(value).is_absolute():
                libraries.add(Path(value).expanduser())
    return sorted((p.resolve() for p in libraries if p.exists()), key=lambda p: str(p).casefold())


def _archive_relative(install: Path) -> str:
    candidates = ("Augusta/Content/Paks", "Content/Augusta/Content/Paks")
    for relative in candidates:
        folder = install / relative
        if folder.is_dir() and any(p.suffix.casefold() in ARCHIVE_EXTENSIONS for p in folder.iterdir() if p.is_file()):
            return relative
    raise Phase2Error("Steam manifest points to a folder without Grounded 2 package containers.")


@dataclass(frozen=True)
class SteamInstall:
    library: Path
    install: Path
    archive_relative: str
    branch: str
    build_id: str
    last_updated: str
    manifest_hash: str


def discover_steam_install(config: dict[str, Any]) -> SteamInstall:
    matches: dict[Path, SteamInstall] = {}
    for library in _steam_roots(config):
        manifest_path = library / "steamapps" / f"appmanifest_{APP_ID_GROUNDED_2}.acf"
        if not manifest_path.is_file():
            continue
        raw = manifest_path.read_bytes()
        manifest = parse_vdf(raw.decode("utf-8", errors="replace"))
        app_state = _casefold_get(manifest, "AppState", manifest)
        if not isinstance(app_state, dict) or str(_casefold_get(app_state, "appid", "")) != APP_ID_GROUNDED_2:
            continue
        install_dir = _casefold_get(app_state, "installdir")
        build_id = _casefold_get(app_state, "buildid")
        if not install_dir or not build_id:
            continue
        install = (library / "steamapps" / "common" / str(install_dir)).resolve()
        if not install.is_dir():
            continue
        try:
            archive_relative = _archive_relative(install)
            branch = branch_for_manifest(app_state)
        except Phase2Error:
            raise
        matches[install] = SteamInstall(
            library=library,
            install=install,
            archive_relative=archive_relative,
            branch=branch,
            build_id=str(build_id),
            last_updated=str(_casefold_get(app_state, "LastUpdated", "")),
            manifest_hash=hashlib.sha256(raw).hexdigest(),
        )
    if not matches:
        raise Phase2Error("No installed Grounded 2 Steam manifest with readable game containers was found.")
    if len(matches) > 1:
        preferred = config.get("activeSteamInstall")
        if preferred:
            preferred_path = Path(str(preferred)).expanduser().resolve()
            if preferred_path in matches:
                return matches[preferred_path]
        raise Phase2Error("Multiple Grounded 2 Steam installations are present; configure the active one locally.")
    return next(iter(matches.values()))


def _repo_root() -> Path:
    for path in Path(__file__).resolve().parents:
        if (path / "docs/extractor-v2/README.md").is_file():
            return path
    raise Phase2Error("Aphidex repository root could not be located.")


def load_local_config(path: Path | None = None) -> tuple[dict[str, Any], Path]:
    config_path = path or (_repo_root() / "docs/extractor-v2/device.local.json")
    try:
        config = json.loads(config_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise Phase2Error("The ignored local device configuration is missing or invalid.") from exc
    return config, config_path


def _mapping_candidates(config: dict[str, Any], install: Path) -> list[Path]:
    candidates: set[Path] = set()
    binaries = install / "Augusta" / "Binaries"
    if binaries.is_dir():
        candidates.update(p.resolve() for p in binaries.rglob("*.usmap") if p.is_file())
    audit = config.get("readerMappingsAudit", {})
    if isinstance(audit, dict):
        candidates.update(Path(str(p)).expanduser().resolve() for p in audit.values() if p and Path(str(p)).is_file())
    result = []
    for path in candidates:
        try:
            with path.open("rb") as stream:
                header = stream.read(4)
            if len(header) >= 2 and int.from_bytes(header[:2], "little") == 0x30C4:
                result.append(path)
        except OSError:
            continue
    return sorted(result, key=lambda p: (0 if install in p.parents else 1, p.name.casefold()))


def mapping_metadata(path: Path) -> dict[str, str | None]:
    name = path.name
    engine_match = re.search(r"(?<!\d)([45])\.(\d+)(?:\.\d+)?-\d+", name)
    release_match = re.search(r"release-([\d.]+)", name, re.IGNORECASE)
    build_match = re.search(r"\d+(?:\.\d+){2,3}-(\d+)\+{3}", name, re.IGNORECASE)
    engine = None
    if engine_match:
        major, minor = engine_match.group(1), engine_match.group(2)
        engine = f"GAME_UE{major}_{minor}"
    return {
        "file_name": name,
        "engine": engine,
        "game_release": release_match.group(1).rstrip(".") if release_match else None,
        "unreal_changelist": build_match.group(1) if build_match else None,
        "sha256": _sha256_file(path),
    }


def _container_files(install: Path, relative: str) -> list[Path]:
    root = install / relative
    return sorted((p for p in root.iterdir() if p.is_file() and p.suffix.casefold() in ARCHIVE_EXTENSIONS), key=lambda p: p.name.casefold())


def _sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb", buffering=1024 * 1024) as stream:
        for chunk in iter(lambda: stream.read(8 * 1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _release_markers(asset_paths: Iterable[str]) -> list[str]:
    found: set[str] = set()
    for asset in asset_paths:
        for match in re.finditer(r"Release_(\d+_\d+(?:_\d+)?)", asset, re.IGNORECASE):
            found.add(match.group(1).replace("_", "."))
    return sorted(found)


def _normal_release(value: str | None) -> str | None:
    if not value:
        return None
    components = value.strip(".").split(".")
    normalized = [str(int(part)) for part in components if part != ""]
    while len(normalized) > 3 and normalized[-1] == "0":
        normalized.pop()
    return ".".join(normalized)


def _release_matches(mapping_release: str | None, content_release: str | None) -> bool:
    mapping = _normal_release(mapping_release)
    content = _normal_release(content_release)
    return bool(mapping and content and (mapping == content or mapping.startswith(content + ".") or content.startswith(mapping + ".")))


def _choose_mapping(candidates: list[Path], install: Path, releases: list[str]) -> tuple[Path, dict[str, Any]]:
    if not candidates:
        raise Phase2Error("No parseable USMAP candidate is available for the active Steam build.")
    release_set = {_normal_release(value) for value in releases}
    direct = [p for p in candidates if install in p.parents]
    matching = [p for p in candidates if any(_release_matches(mapping_metadata(p)["game_release"], release) for release in release_set)]
    eligible = matching or direct or candidates
    # Prefer a uniquely build-matched mapping. Otherwise require a single mapping bundled
    # with this active installation; never pick an arbitrary external mapping by filename.
    if matching:
        direct_matching = [p for p in matching if install in p.parents]
        if direct_matching:
            eligible = direct_matching
        else:
            eligible = matching
    elif direct:
        eligible = direct
    if len(eligible) != 1:
        raise Phase2Error("Mapping selection is ambiguous for the active content release; no snapshot was created.")
    path = eligible[0]
    metadata = mapping_metadata(path)
    if metadata["game_release"] and release_set and not any(_release_matches(metadata["game_release"], release) for release in release_set):
        raise Phase2Error("The only mapping candidate does not match the installed content release.")
    if metadata["engine"] is None:
        raise Phase2Error("The selected mapping has no explicit Unreal engine version; provide a local mapping profile.")
    return path, metadata


def _reader_profile(config: dict[str, Any], install: Path, archive_relative: str, mapping: Path, engine: str, profile_name: str = "g2") -> dict[str, Any]:
    profile = json.loads(json.dumps(config))
    reader = profile["readerProfiles"][profile_name]
    install_key = str(reader.get("installationPathKey") or f"{profile_name}Install")
    profile.setdefault("paths", {})[install_key] = str(install)
    reader["installationPathKey"] = install_key
    reader["archiveRelativePath"] = archive_relative
    reader["mappingPath"] = str(mapping)
    reader["engine"] = engine
    return profile


def _run_reader(config: dict[str, Any], command: list[str], inventory_file: Path | None = None) -> subprocess.CompletedProcess[str]:
    sdk = Path(str(config.get("paths", {}).get("dotnetSdk", "")))
    dotnet = sdk / "dotnet"
    if not dotnet.is_file():
        raise Phase2Error("The configured isolated .NET SDK is not available.")
    project = _repo_root() / "tool/game-reader-poc/GameReaderPoc.csproj"
    env = os.environ.copy()
    env["DOTNET_NOLOGO"] = "1"
    env["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1"
    with tempfile.NamedTemporaryFile(prefix="aphidex-phase2-", suffix=".json", delete=False) as stream:
        config_path = Path(stream.name)
        stream.write(json.dumps(config).encode("utf-8"))
    config_path.chmod(0o600)
    try:
        args = [str(dotnet), "run", "--no-build", "--project", str(project), "--", *command, "--config", str(config_path)]
        if inventory_file is None:
            return subprocess.run(args, text=True, capture_output=True, env=env, check=False)
        with inventory_file.open("w", encoding="utf-8", newline="\n") as output:
            return subprocess.run(args, text=True, stdout=output, stderr=subprocess.PIPE, env=env, check=False)
    finally:
        config_path.unlink(missing_ok=True)


def _make_profile_config(config: dict[str, Any], install: Path, archive_relative: str, mapping: Path, engine: str, profile_name: str = "g2") -> dict[str, Any]:
    return _reader_profile(config, install, archive_relative, mapping, engine, profile_name)


def _extract_package_path(asset_path: str, archive_relative: str) -> str:
    normalized = asset_path.replace("\\", "/")
    marker = "/Content/"
    if marker in normalized:
        return normalized.split(marker, 1)[1]
    prefix = archive_relative.rsplit("/Paks", 1)[0].rstrip("/") + "/"
    return normalized[len(prefix):] if normalized.startswith(prefix) else normalized


def _probe_assets(asset_paths: list[str], releases: list[str], mapping_release: str | None) -> list[str]:
    # Three representative package classes are required before calling a mapping compatible.
    package_paths = [p for p in asset_paths if p.casefold().endswith((".uasset", ".umap"))]
    preferred_release = next((release for release in releases if _release_matches(mapping_release, release)), None)
    release_tokens = ["release_" + preferred_release.replace(".", "_")] if preferred_release else []
    scoped = [p for p in package_paths if not release_tokens or any(t.casefold() in p.casefold() for t in release_tokens)]
    if not scoped:
        scoped = package_paths
    creature = next((p for p in scoped if "bp_termite_king_bestiary" in p.casefold()), None)
    if creature is None:
        creature = next((p for p in scoped if "bestiar" in p.casefold() and "creatur" in p.casefold() and "bp_" in p.casefold()), None)
    if creature is None:
        creature = next((p for p in scoped if "creatur" in p.casefold() and "bp_" in p.casefold()), None)
    table = next((p for p in scoped if "dt_statuseffects" in p.casefold() and p.casefold().endswith(".uasset")), None)
    if table is None:
        table = next((p for p in scoped if re.search(r"/DT_[^/]+\.uasset$", p, re.IGNORECASE)), None)
    if table is None:
        table = next((p for p in package_paths if "dt_statuseffects" in p.casefold() and p.casefold().endswith(".uasset")), None)
    if table is None:
        table = next((p for p in package_paths if re.search(r"/DT_[^/]+\.uasset$", p, re.IGNORECASE)), None)
    equipment = next((p for p in scoped if "acorn_armor" in p.casefold() and "bp_" in p.casefold()), None)
    if equipment is None:
        equipment = next((p for p in scoped if any(word in p.casefold() for word in ("armor", "armour", "amulet", "trinket", "weapon")) and "bp_" in p.casefold() and p != creature), None)
    if equipment is None:
        equipment = next((p for p in package_paths if "acorn_armor" in p.casefold() and "bp_" in p.casefold()), None)
    if equipment is None:
        equipment = next((p for p in package_paths if any(word in p.casefold() for word in ("armor", "armour", "amulet", "trinket", "weapon")) and "bp_" in p.casefold() and p != creature), None)
    selected = [p for p in (creature, table, equipment) if p]
    if len(selected) < 3:
        # Do not silently certify based on a single package. Fallback by distinct package
        # name families from this build, while preserving a three-sample minimum.
        for path in scoped:
            if path not in selected and len(selected) < 3:
                selected.append(path)
    if len(selected) != 3:
        raise Phase2Error("The active branch does not expose three probe packages; mapping compatibility remains unverified.")
    if releases:
        latest = max(releases, key=lambda value: tuple(int(part) for part in value.split(".")))
        if not _release_matches(mapping_release, latest):
            latest_token = "release_" + latest.replace(".", "_")
            latest_asset = next((p for p in package_paths if latest_token.casefold() in p.casefold()), None)
            if latest_asset and latest_asset not in selected:
                selected.append(latest_asset)
    return selected


def _run_mapping_probes(config: dict[str, Any], install: Path, archive_relative: str, mapping: Path, engine: str, asset_paths: list[str]) -> dict[str, Any]:
    profile = _make_profile_config(config, install, archive_relative, mapping, engine)
    doctor = _run_reader(profile, ["doctor", "--profile", "g2"])
    if doctor.returncode != 0:
        raise Phase2Error("CUE4Parse could not initialize with the selected mapping.")
    try:
        doctor_result = json.loads(doctor.stdout)
    except json.JSONDecodeError as exc:
        raise Phase2Error("CUE4Parse doctor returned invalid output.") from exc
    if doctor_result.get("status") != "ready" or not doctor_result.get("mappingParsed"):
        raise Phase2Error("CUE4Parse did not report a ready provider and parsed mapping.")
    releases = _release_markers(asset_paths)
    probes = _probe_assets(asset_paths, releases, mapping_metadata(mapping)["game_release"])
    scratch_root = Path(str(profile["readerProfiles"]["g2"]["scratchRoot"]))
    scratch_root.mkdir(parents=True, exist_ok=True)
    evidence: list[dict[str, Any]] = []
    for package in probes:
        relative_package = _extract_package_path(package, archive_relative)
        asset_name = relative_package.rsplit(".", 1)[0]
        output_name = f"phase2-probe-{uuid.uuid4().hex}.json"
        result = _run_reader(profile, ["export", "--profile", "g2", "--asset", asset_name, "--out", output_name])
        output_path = scratch_root / output_name
        try:
            if result.returncode != 0 or not output_path.is_file():
                raise Phase2Error("A representative package failed to load with the selected mapping.")
            exports = json.loads(output_path.read_text(encoding="utf-8"))
            if not isinstance(exports, list) or len(exports) == 0:
                raise Phase2Error("A representative package produced no exports.")
            category = _probe_category(package)
            if releases:
                latest = max(releases, key=lambda value: tuple(int(part) for part in value.split(".")))
                if not _release_matches(mapping_metadata(mapping)["game_release"], latest) and f"release_{latest.replace('.', '_')}".casefold() in package.casefold():
                    category = "newer_content_release"
            evidence.append({"category": category, "exports": len(exports)})
        finally:
            output_path.unlink(missing_ok=True)
    return {"status": "verified", "probes": evidence, "provider_files": doctor_result.get("indexedPackages")}


def _probe_category(path: str) -> str:
    lower = path.casefold()
    if "dt_" in lower:
        return "data_table"
    if "creatur" in lower or "bestiar" in lower:
        return "creature_blueprint"
    if any(word in lower for word in ("armor", "armour", "amulet", "trinket", "weapon")):
        return "equipment_blueprint"
    return "package_fallback"


def _inventory(config: dict[str, Any], install: Path, archive_relative: str, provisional_mapping: Path, profile_name: str = "g2", engine: str | None = None) -> list[str]:
    profile = _make_profile_config(config, install, archive_relative, provisional_mapping, engine or mapping_metadata(provisional_mapping)["engine"] or "GAME_UE5_6", profile_name)
    scratch_root = Path(str(profile["readerProfiles"][profile_name]["scratchRoot"]))
    scratch_root.mkdir(parents=True, exist_ok=True)
    output_name = f"phase2-inventory-{uuid.uuid4().hex}.txt"
    output_path = scratch_root / output_name
    result = _run_reader(profile, ["inventory", "--profile", profile_name, "--out", output_name])
    try:
        if result.returncode != 0:
            raise Phase2Error("CUE4Parse failed to inventory the active installation.")
        return [line.strip() for line in output_path.read_text(encoding="utf-8").splitlines() if line.strip()]
    finally:
        output_path.unlink(missing_ok=True)


def detect_active(config: dict[str, Any], cached_assets: list[str] | None = None) -> dict[str, Any]:
    steam = discover_steam_install(config)
    candidates = _mapping_candidates(config, steam.install)
    if not candidates:
        raise Phase2Error("No readable USMAP candidate was found for the active Steam installation.")
    releases = _release_markers(cached_assets or [])
    if not releases:
        provisional = candidates[0]
        assets = _inventory(config, steam.install, steam.archive_relative, provisional)
        releases = _release_markers(assets)
    else:
        assets = cached_assets or []
    mapping, metadata = _choose_mapping(candidates, steam.install, releases)
    engine = str(metadata["engine"])
    validation = _run_mapping_probes(config, steam.install, steam.archive_relative, mapping, engine, assets)
    return {
        "game": "grounded2",
        "platform": "steam",
        "branch": steam.branch,
        "build_id": steam.build_id,
        "install_state": "installed",
        "archive_layout": steam.archive_relative,
        "content_releases": releases,
        "mapping": {k: v for k, v in metadata.items() if k != "sha256"} | {"mapping_sha256": metadata["sha256"]},
        "mapping_compatibility": validation,
        "manifest_sha256": steam.manifest_hash,
        "last_updated": steam.last_updated,
        "asset_count": len(assets),
        "_install": steam.install,
        "_archive_root": steam.install / steam.archive_relative,
        "_mapping_path": mapping,
        "_asset_paths": assets,
        "_steam": steam,
    }


def init_db(db_path: Path) -> sqlite3.Connection:
    db_path.parent.mkdir(parents=True, exist_ok=True)
    os.chmod(db_path.parent, 0o700)
    connection = sqlite3.connect(db_path)
    os.chmod(db_path, 0o600)
    connection.row_factory = sqlite3.Row
    connection.execute("PRAGMA foreign_keys=ON")
    connection.execute("PRAGMA busy_timeout=5000")
    connection.execute("PRAGMA journal_mode=WAL")
    connection.executescript(
        """
        CREATE TABLE IF NOT EXISTS file_hash_cache (
            path TEXT NOT NULL,
            size INTEGER NOT NULL,
            mtime_ns INTEGER NOT NULL,
            ctime_ns INTEGER NOT NULL,
            inode INTEGER NOT NULL,
            suffix TEXT NOT NULL,
            sha256 TEXT NOT NULL,
            PRIMARY KEY(path, size, mtime_ns, ctime_ns, inode)
        );
        CREATE INDEX IF NOT EXISTS file_hash_by_sha ON file_hash_cache(sha256);
        CREATE TABLE IF NOT EXISTS package_index_cache (
            source_fingerprint TEXT NOT NULL,
            package_path TEXT NOT NULL,
            PRIMARY KEY(source_fingerprint, package_path)
        );
        CREATE TABLE IF NOT EXISTS snapshots (
            snapshot_id TEXT PRIMARY KEY,
            game TEXT NOT NULL,
            branch TEXT NOT NULL,
            build_id TEXT NOT NULL,
            content_releases TEXT NOT NULL,
            engine TEXT NOT NULL,
            mapping_sha256 TEXT NOT NULL,
            manifest_sha256 TEXT NOT NULL,
            source_fingerprint TEXT NOT NULL,
            mapping_validation TEXT NOT NULL DEFAULT '{}',
            created_at TEXT NOT NULL,
            last_seen TEXT NOT NULL,
            reused_hashes INTEGER NOT NULL DEFAULT 0,
            reused_index INTEGER NOT NULL DEFAULT 0,
            UNIQUE(game, branch, build_id, source_fingerprint, mapping_sha256)
        );
        CREATE TABLE IF NOT EXISTS snapshot_files (
            snapshot_id TEXT NOT NULL REFERENCES snapshots(snapshot_id) ON DELETE CASCADE,
            relative_path TEXT NOT NULL,
            suffix TEXT NOT NULL,
            size INTEGER NOT NULL,
            sha256 TEXT NOT NULL,
            PRIMARY KEY(snapshot_id, relative_path)
        );
        CREATE TABLE IF NOT EXISTS snapshot_assets (
            snapshot_id TEXT NOT NULL REFERENCES snapshots(snapshot_id) ON DELETE CASCADE,
            asset_path TEXT NOT NULL,
            PRIMARY KEY(snapshot_id, asset_path)
        );
        CREATE INDEX IF NOT EXISTS snapshots_by_branch ON snapshots(game, branch, created_at);
        CREATE TABLE IF NOT EXISTS graph_scan_state (
            snapshot_id TEXT NOT NULL, package_path TEXT NOT NULL,
            status TEXT NOT NULL, semantic_sha256 TEXT, reader_schema TEXT NOT NULL,
            scanned_at TEXT NOT NULL, error_type TEXT,
            PRIMARY KEY(snapshot_id, package_path, reader_schema)
        );
        CREATE TABLE IF NOT EXISTS graph_nodes (
            snapshot_id TEXT NOT NULL, node_id TEXT NOT NULL, package_path TEXT NOT NULL,
            object_name TEXT NOT NULL, kind TEXT NOT NULL, class_name TEXT,
            class_path TEXT, super_path TEXT, semantic_sha256 TEXT,
            PRIMARY KEY(snapshot_id, node_id)
        );
        CREATE INDEX IF NOT EXISTS graph_nodes_by_package ON graph_nodes(snapshot_id, package_path);
        CREATE TABLE IF NOT EXISTS graph_properties (
            snapshot_id TEXT NOT NULL, node_id TEXT NOT NULL, property_name TEXT NOT NULL,
            json_type TEXT NOT NULL, semantic_sha256 TEXT NOT NULL,
            PRIMARY KEY(snapshot_id, node_id, property_name)
        );
        CREATE TABLE IF NOT EXISTS graph_rows (
            snapshot_id TEXT NOT NULL, node_id TEXT NOT NULL, row_name TEXT NOT NULL,
            value_type TEXT NOT NULL, semantic_sha256 TEXT NOT NULL,
            PRIMARY KEY(snapshot_id, node_id, row_name)
        );
        CREATE TABLE IF NOT EXISTS graph_edges (
            snapshot_id TEXT NOT NULL, edge_id TEXT NOT NULL, source_node TEXT NOT NULL,
            source_package TEXT NOT NULL, target_path TEXT, target_object TEXT,
            field_path TEXT, relation TEXT NOT NULL, resolution TEXT NOT NULL,
            PRIMARY KEY(snapshot_id, edge_id)
        );
        CREATE INDEX IF NOT EXISTS graph_edges_target ON graph_edges(snapshot_id, target_path);
        CREATE TABLE IF NOT EXISTS graph_query_cache (
            snapshot_id TEXT NOT NULL, root TEXT NOT NULL, depth INTEGER NOT NULL,
            node_limit INTEGER NOT NULL, reader_schema TEXT NOT NULL, result_json TEXT NOT NULL,
            PRIMARY KEY(snapshot_id, root, depth, node_limit, reader_schema)
        );
        CREATE TABLE IF NOT EXISTS graph_schema_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
        """
    )
    snapshot_columns = {row["name"] for row in connection.execute("PRAGMA table_info(snapshots)")}
    if "mapping_validation" not in snapshot_columns:
        connection.execute("ALTER TABLE snapshots ADD COLUMN mapping_validation TEXT NOT NULL DEFAULT '{}'")
    previous_graph_schema = connection.execute("SELECT value FROM graph_schema_meta WHERE key='schema' ").fetchone()
    if previous_graph_schema is None or previous_graph_schema["value"] != GRAPH_SCHEMA:
        for table in ("graph_scan_state", "graph_nodes", "graph_properties", "graph_rows", "graph_edges", "graph_query_cache"):
            connection.execute(f"DELETE FROM {table}")
        connection.execute("INSERT OR REPLACE INTO graph_schema_meta(key,value) VALUES('schema',?)", (GRAPH_SCHEMA,))
        connection.commit()
    # Older builds stored full graph payloads in this memo table, duplicating
    # graph_nodes/properties/edges. Keep only a compact successful-scan summary.
    for row in connection.execute("SELECT snapshot_id,root,depth,node_limit,reader_schema,result_json FROM graph_query_cache").fetchall():
        try:
            cached = json.loads(row["result_json"])
            if "nodes" in cached or "edges" in cached:
                summary = {"root": cached.get("root", row["root"]), "node_count": len(cached.get("nodes", [])), "edge_count": len(cached.get("edges", [])), "package_count": len({node.get("package") for node in cached.get("nodes", []) if node.get("kind") == "package"}), "truncated": cached.get("truncated", False), "unresolved_count": cached.get("unresolvedCount", 0)}
                connection.execute("UPDATE graph_query_cache SET result_json=? WHERE snapshot_id=? AND root=? AND depth=? AND node_limit=? AND reader_schema=?", (json.dumps(summary, separators=(",", ":")), row["snapshot_id"], row["root"], row["depth"], row["node_limit"], row["reader_schema"]))
        except (TypeError, json.JSONDecodeError):
            connection.execute("DELETE FROM graph_query_cache WHERE snapshot_id=? AND root=? AND depth=? AND node_limit=? AND reader_schema=?", (row["snapshot_id"], row["root"], row["depth"], row["node_limit"], row["reader_schema"]))
    connection.commit()
    for suffix in ("-wal", "-shm"):
        sidecar = Path(str(db_path) + suffix)
        if sidecar.exists():
            os.chmod(sidecar, 0o600)
    return connection


def _hash_containers(db: sqlite3.Connection, archive_root: Path) -> tuple[list[dict[str, Any]], str, int]:
    files = sorted(
        (p for p in archive_root.iterdir() if p.is_file() and p.suffix.casefold() in ARCHIVE_EXTENSIONS),
        key=lambda p: p.name.casefold(),
    )
    entries: list[dict[str, Any]] = []
    reused = 0
    for path in files:
        stat = path.stat()
        rel_path = path.name
        cached = db.execute(
            "SELECT sha256 FROM file_hash_cache WHERE path=? AND size=? AND mtime_ns=? AND ctime_ns=? AND inode=?",
            (str(path.resolve()), stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns, getattr(stat, "st_ino", 0)),
        ).fetchone()
        if cached:
            digest = cached["sha256"]
            reused += 1
        else:
            before = (stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns, getattr(stat, "st_ino", 0))
            digest = _sha256_file(path)
            after_stat = path.stat()
            after = (after_stat.st_size, after_stat.st_mtime_ns, after_stat.st_ctime_ns, getattr(after_stat, "st_ino", 0))
            if before != after:
                raise Phase2Error("A package container changed while it was being hashed; snapshot was not saved.")
            db.execute(
                "INSERT OR REPLACE INTO file_hash_cache(path,size,mtime_ns,ctime_ns,inode,suffix,sha256) VALUES(?,?,?,?,?,?,?)",
                (str(path.resolve()), stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns, getattr(stat, "st_ino", 0), path.suffix.casefold(), digest),
            )
        entries.append({
            "relative_path": rel_path,
            "suffix": path.suffix.casefold(),
            "size": stat.st_size,
            "sha256": digest,
            "_stat_identity": (stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns, getattr(stat, "st_ino", 0)),
        })
    fingerprint_input = "\n".join(sorted(f"{row['relative_path'].casefold()}:{row['suffix']}:{row['sha256']}" for row in entries)).encode()
    fingerprint = hashlib.sha256(fingerprint_input).hexdigest()
    return entries, fingerprint, reused


def create_snapshot(config: dict[str, Any], db_path: Path, game: str = "grounded2") -> dict[str, Any]:
    db = init_db(db_path)
    try:
        if game == "grounded1":
            profile, snapshot = _active_reader_profile(config, db, "grounded1")
            asset_count = db.execute("SELECT COUNT(*) FROM snapshot_assets WHERE snapshot_id=?", (snapshot["snapshot_id"],)).fetchone()[0]
            return {"game": "grounded1", "snapshot_id": snapshot["snapshot_id"], "build_id": snapshot["build_id"], "engine": snapshot["engine"], "assets_indexed": asset_count, "source_fingerprint": snapshot["source_fingerprint"], "reused_hashes": snapshot["reused_hashes"], "reused_index": bool(snapshot["reused_index"])}
        if game != "grounded2":
            raise Phase2Error("game must be grounded1 or grounded2")
        db.execute("BEGIN IMMEDIATE")
        # Discover the installation first, then reuse cached inventory if the exact
        # multiset of archive contents has already been indexed on either branch.
        steam = discover_steam_install(config)
        archive_root = steam.install / steam.archive_relative
        files, source_fingerprint, reused_hashes = _hash_containers(db, archive_root)
        # Preserve verified content hashes even if later mapping validation fails.
        db.commit()
        db.execute("BEGIN IMMEDIATE")
        cached_rows = db.execute(
            "SELECT package_path FROM package_index_cache WHERE source_fingerprint=? ORDER BY package_path",
            (source_fingerprint,),
        ).fetchall()
        assets = [row["package_path"] for row in cached_rows] if cached_rows else None
        detection = detect_active(config, cached_assets=assets)
        if detection["_steam"].install != steam.install or detection["manifest_sha256"] != steam.manifest_hash:
            raise Phase2Error("Steam branch/build changed while snapshotting; snapshot was not saved.")
        # A cache hit is only valid if its recorded package list has passed the
        # current mapping's representative load probes, which detect, not just mount.
        index_reused = assets is not None
        if assets is None:
            assets = detection["_asset_paths"]
            db.executemany(
                "INSERT OR IGNORE INTO package_index_cache(source_fingerprint,package_path) VALUES(?,?)",
                ((source_fingerprint, path) for path in assets),
            )
        now = datetime.now(timezone.utc).isoformat(timespec="seconds")
        snapshot_identity = "\0".join(("grounded2", detection["branch"], detection["build_id"], source_fingerprint, detection["mapping"]["mapping_sha256"]))
        snapshot_id = hashlib.sha256(snapshot_identity.encode()).hexdigest()[:24]
        db.execute(
            """INSERT INTO snapshots(snapshot_id,game,branch,build_id,content_releases,engine,mapping_sha256,manifest_sha256,source_fingerprint,mapping_validation,created_at,last_seen,reused_hashes,reused_index)
               VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)
               ON CONFLICT(game,branch,build_id,source_fingerprint,mapping_sha256)
               DO UPDATE SET last_seen=excluded.last_seen,manifest_sha256=excluded.manifest_sha256,mapping_validation=excluded.mapping_validation,reused_hashes=excluded.reused_hashes,reused_index=excluded.reused_index""",
            (snapshot_id, "grounded2", detection["branch"], detection["build_id"], json.dumps(detection["content_releases"]), detection["mapping"]["engine"], detection["mapping"]["mapping_sha256"], detection["manifest_sha256"], source_fingerprint, json.dumps(detection["mapping_compatibility"], separators=(",", ":")), now, now, reused_hashes, int(index_reused)),
        )
        db.execute("DELETE FROM snapshot_files WHERE snapshot_id=?", (snapshot_id,))
        db.execute("DELETE FROM snapshot_assets WHERE snapshot_id=?", (snapshot_id,))
        db.executemany(
            "INSERT INTO snapshot_files(snapshot_id,relative_path,suffix,size,sha256) VALUES(?,?,?,?,?)",
            ((snapshot_id, row["relative_path"], row["suffix"], row["size"], row["sha256"]) for row in files),
        )
        db.executemany("INSERT INTO snapshot_assets(snapshot_id,asset_path) VALUES(?,?)", ((snapshot_id, p) for p in assets))
        _assert_snapshot_source_unchanged(detection, files)
        db.commit()
        return {
            **{k: v for k, v in detection.items() if not k.startswith("_")},
            "snapshot_id": snapshot_id,
            "source_fingerprint": source_fingerprint,
            "containers": len(files),
            "container_bytes": sum(row["size"] for row in files),
            "package_assets": len(assets),
            "reused_file_hashes": reused_hashes,
            "reused_package_index": index_reused,
            "snapshot_database": "local-device-configured",
        }
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()


def _assert_snapshot_source_unchanged(detection: dict[str, Any], files: list[dict[str, Any]]) -> None:
    steam: SteamInstall = detection["_steam"]
    manifest_path = steam.library / "steamapps" / f"appmanifest_{APP_ID_GROUNDED_2}.acf"
    try:
        manifest_hash = hashlib.sha256(manifest_path.read_bytes()).hexdigest()
    except OSError as exc:
        raise Phase2Error("Steam manifest disappeared while snapshotting; snapshot was not saved.") from exc
    if manifest_hash != steam.manifest_hash:
        raise Phase2Error("Steam branch/build changed while snapshotting; snapshot was not saved.")
    archive_root: Path = detection["_archive_root"]
    for entry in files:
        path = archive_root / entry["relative_path"]
        try:
            stat = path.stat()
        except OSError as exc:
            raise Phase2Error("A package container disappeared while snapshotting; snapshot was not saved.") from exc
        current = (stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns, getattr(stat, "st_ino", 0))
        if current != entry["_stat_identity"]:
            raise Phase2Error("A package container changed while snapshotting; snapshot was not saved.")


def _latest_snapshot(db: sqlite3.Connection, branch: str) -> sqlite3.Row | None:
    return db.execute("SELECT * FROM snapshots WHERE game='grounded2' AND branch=? ORDER BY created_at DESC LIMIT 1", (branch,)).fetchone()


def compare_snapshots(db_path: Path, left: str, right: str) -> dict[str, Any]:
    db = init_db(db_path)
    try:
        left_row = _latest_snapshot(db, left) if left in ("stable", "public_test_build") else db.execute("SELECT * FROM snapshots WHERE snapshot_id=?", (left,)).fetchone()
        right_row = _latest_snapshot(db, right) if right in ("stable", "public_test_build") else db.execute("SELECT * FROM snapshots WHERE snapshot_id=?", (right,)).fetchone()
        if left_row is None or right_row is None:
            missing = [name for name, row in ((left, left_row), (right, right_row)) if row is None]
            raise Phase2Error("No saved snapshot exists for: " + ", ".join(missing))
        left_assets = {r["asset_path"] for r in db.execute("SELECT asset_path FROM snapshot_assets WHERE snapshot_id=?", (left_row["snapshot_id"],))}
        right_assets = {r["asset_path"] for r in db.execute("SELECT asset_path FROM snapshot_assets WHERE snapshot_id=?", (right_row["snapshot_id"],))}
        left_files = {r["relative_path"]: r["sha256"] for r in db.execute("SELECT relative_path,sha256 FROM snapshot_files WHERE snapshot_id=?", (left_row["snapshot_id"],))}
        right_files = {r["relative_path"]: r["sha256"] for r in db.execute("SELECT relative_path,sha256 FROM snapshot_files WHERE snapshot_id=?", (right_row["snapshot_id"],))}
        left_hashes = set(left_files.values())
        right_hashes = set(right_files.values())
        return {
            "left": {"branch": left_row["branch"], "build_id": left_row["build_id"], "snapshot_id": left_row["snapshot_id"]},
            "right": {"branch": right_row["branch"], "build_id": right_row["build_id"], "snapshot_id": right_row["snapshot_id"]},
            "assets": {"left_only": len(left_assets - right_assets), "right_only": len(right_assets - left_assets), "common_paths": len(left_assets & right_assets)},
            "containers": {
                "left_only_paths": len(set(left_files) - set(right_files)),
                "right_only_paths": len(set(right_files) - set(left_files)),
                "changed_same_path": sum(1 for path in set(left_files) & set(right_files) if left_files[path] != right_files[path]),
                "identical_content_hashes_reusable": len(left_hashes & right_hashes),
                "unique_hashes_left": len(left_hashes),
                "unique_hashes_right": len(right_hashes),
            },
            "comparison_level": "package path membership and container SHA-256; semantic object changes are available for graph-scanned packages",
        }
    finally:
        db.close()


def reuse_graph_cache(db: sqlite3.Connection, source_snapshot: str, target_snapshot: str) -> None:
    source = db.execute("SELECT game,engine,source_fingerprint,mapping_sha256 FROM snapshots WHERE snapshot_id=?", (source_snapshot,)).fetchone()
    target = db.execute("SELECT game,engine,source_fingerprint,mapping_sha256 FROM snapshots WHERE snapshot_id=?", (target_snapshot,)).fetchone()
    if source is None or target is None or tuple(source) != tuple(target):
        return
    tables = (
        ("graph_scan_state", "package_path,status,semantic_sha256,reader_schema,scanned_at,error_type"),
        ("graph_nodes", "node_id,package_path,object_name,kind,class_name,class_path,super_path,semantic_sha256"),
        ("graph_properties", "node_id,property_name,json_type,semantic_sha256"),
        ("graph_rows", "node_id,row_name,value_type,semantic_sha256"),
        ("graph_edges", "edge_id,source_node,source_package,target_path,target_object,field_path,relation,resolution"),
        ("graph_query_cache", "root,depth,node_limit,reader_schema,result_json"),
    )
    for table, columns in tables:
        db.execute(f"INSERT OR IGNORE INTO {table}(snapshot_id,{columns}) SELECT ?,{columns} FROM {table} WHERE snapshot_id=?", (target_snapshot, source_snapshot))


def _active_reader_profile(config: dict[str, Any], db: sqlite3.Connection, game: str = "grounded2") -> tuple[dict[str, Any], sqlite3.Row]:
    if game == "grounded1":
        definition = config.get("readerProfiles", {}).get("g1")
        if not isinstance(definition, dict): raise Phase2Error("The configured Maine reader profile is unavailable.")
        paths = config.get("paths", {})
        install = Path(str(paths.get(definition.get("installationPathKey", ""), ""))).expanduser()
        archive_relative = str(definition.get("archiveRelativePath", ""))
        mapping = Path(str(definition.get("mappingPath", ""))).expanduser()
        engine = str(definition.get("engine", ""))
        archive = install / archive_relative
        if not install.is_dir() or not archive.is_dir() or not mapping.is_file() or not engine:
            raise Phase2Error("The configured Maine install, package directory, mapping, or engine is unavailable.")
        entries, source_hash, reused_hashes = _hash_containers(db, archive)
        db.commit()
        mapping_hash = _sha256_file(mapping)
        profile_digest = hashlib.sha256(json.dumps(definition, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
        build = str(definition.get("buildId", "configured"))
        identity = "\0".join(("grounded1", build, engine, source_hash, mapping_hash, profile_digest, GRAPH_SCHEMA))
        snapshot_id = hashlib.sha256(identity.encode()).hexdigest()[:24]
        # Snapshot identity is constrained by content/build/mapping, while the
        # graph schema is versioned separately. Reuse the existing source row
        # when only GRAPH_SCHEMA changed instead of colliding with the unique key.
        existing = db.execute(
            "SELECT snapshot_id FROM snapshots WHERE game=? AND branch=? AND build_id=? AND source_fingerprint=? AND mapping_sha256=?",
            ("grounded1", "local", build, source_hash, mapping_hash),
        ).fetchone()
        if existing is not None:
            snapshot_id = str(existing["snapshot_id"])
        cached_assets = db.execute("SELECT package_path FROM package_index_cache WHERE source_fingerprint=? ORDER BY package_path", (source_hash,)).fetchall()
        reused_index = bool(cached_assets)
        assets = [str(row[0]) for row in cached_assets]
        if not assets:
            assets = _inventory(config, install, archive_relative, mapping, "g1", engine)
            if not assets:
                raise Phase2Error("Maine package inventory returned no assets; snapshot was not indexed.")
            db.executemany("INSERT OR IGNORE INTO package_index_cache(source_fingerprint,package_path) VALUES(?,?)", ((source_hash, path) for path in assets))
        now = datetime.now(timezone.utc).isoformat(timespec="seconds")
        db.execute("INSERT INTO snapshots(snapshot_id,game,branch,build_id,content_releases,engine,mapping_sha256,manifest_sha256,source_fingerprint,created_at,last_seen,reused_hashes,reused_index) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(snapshot_id) DO UPDATE SET last_seen=excluded.last_seen,reused_hashes=excluded.reused_hashes,reused_index=excluded.reused_index", (snapshot_id, "grounded1", "local", build, "[]", engine, mapping_hash, profile_digest, source_hash, now, now, reused_hashes, int(reused_index)))
        db.executemany("INSERT OR REPLACE INTO snapshot_files(snapshot_id,relative_path,suffix,size,sha256) VALUES(?,?,?,?,?)", ((snapshot_id, row["relative_path"], row["suffix"], row["size"], row["sha256"]) for row in entries))
        db.execute("DELETE FROM snapshot_assets WHERE snapshot_id=?", (snapshot_id,))
        db.executemany("INSERT INTO snapshot_assets(snapshot_id,asset_path) VALUES(?,?)", ((snapshot_id, path) for path in assets))
        db.commit()
        return config, db.execute("SELECT * FROM snapshots WHERE snapshot_id=?", (snapshot_id,)).fetchone()
    snapshot = db.execute("SELECT * FROM snapshots WHERE game='grounded2' ORDER BY last_seen DESC LIMIT 1").fetchone()
    if snapshot is None:
        raise Phase2Error("Create a Grounded 2 snapshot before graph queries.")
    steam = discover_steam_install(config)
    if steam.manifest_hash != snapshot["manifest_sha256"] or steam.build_id != snapshot["build_id"] or steam.branch != snapshot["branch"]:
        raise Phase2Error("The active Steam build differs from the selected snapshot; snapshot it before graph queries.")
    candidates = _mapping_candidates(config, steam.install)
    mapping, metadata = _choose_mapping(candidates, steam.install, json.loads(snapshot["content_releases"]))
    if metadata["sha256"] != snapshot["mapping_sha256"]:
        raise Phase2Error("The active mapping differs from the selected snapshot; rebuild its snapshot before graph queries.")
    return _make_profile_config(config, steam.install, steam.archive_relative, mapping, snapshot["engine"]), snapshot


def _store_graph_result(db: sqlite3.Connection, snapshot_id: str, result: dict[str, Any]) -> dict[str, int]:
    counts = {"nodes": 0, "properties": 0, "rows": 0, "edges": 0, "packages": 0}
    now = datetime.now(timezone.utc).isoformat(timespec="seconds")
    # Replace only packages included in this bounded graph scan.
    package_paths = {node["package"] for node in result.get("nodes", []) if node.get("package")}
    failed_packages = {node["package"] for node in result.get("nodes", []) if node.get("kind") == "package" and node.get("error")}
    for package in package_paths:
        db.execute("DELETE FROM graph_nodes WHERE snapshot_id=? AND package_path=?", (snapshot_id, package))
        db.execute("DELETE FROM graph_edges WHERE snapshot_id=? AND source_package=?", (snapshot_id, package))
        db.execute("DELETE FROM graph_scan_state WHERE snapshot_id=? AND package_path=? AND reader_schema=?", (snapshot_id, package, GRAPH_SCHEMA))
    for node in result.get("nodes", []):
        if node["package"] in failed_packages and node.get("kind") != "package": continue
        node_id = str(node.get("path") or (node["package"] + "." + node.get("name", "")))
        db.execute("INSERT OR REPLACE INTO graph_nodes VALUES(?,?,?,?,?,?,?,?,?)", (
            snapshot_id, node_id, node["package"], node.get("name", ""), node.get("kind", "object"),
            node.get("className"), str(node.get("classPath") or ""), str(node.get("superPath") or ""), node.get("semanticSha256"),
        ))
        counts["nodes"] += 1
        for prop in node.get("properties", []):
            db.execute("INSERT OR REPLACE INTO graph_properties VALUES(?,?,?,?,?)", (snapshot_id, node_id, prop["name"], prop.get("jsonType", "unknown"), prop["semanticSha256"]))
            counts["properties"] += 1
        for row in node.get("rows", []):
            db.execute("INSERT OR REPLACE INTO graph_rows VALUES(?,?,?,?,?)", (snapshot_id, node_id, row["name"], row.get("valueType", "unknown"), row["semanticSha256"]))
            counts["rows"] += 1
    for edge in result.get("edges", []):
        source = str(edge.get("source") or result["root"])
        if str(source).split(".", 1)[0] in failed_packages: continue
        edge_id = hashlib.sha256("\0".join((source, str(edge.get("field") or ""), str(edge.get("target") or ""), str(edge.get("targetObject") or ""), edge.get("relation", "unknown"))).encode()).hexdigest()
        db.execute("INSERT OR REPLACE INTO graph_edges VALUES(?,?,?,?,?,?,?,?,?)", (
            snapshot_id, edge_id, source, str(source).split(".", 1)[0], edge.get("target"), edge.get("targetObject"),
            edge.get("field"), edge.get("relation", "unknown"), edge.get("resolution", "unresolved"),
        ))
        counts["edges"] += 1
    for package in package_paths:
        node = next((x for x in result["nodes"] if x.get("package") == package and x.get("kind") == "package"), None)
        state = "failed" if node and node.get("error") else "scanned"
        db.execute("INSERT OR REPLACE INTO graph_scan_state VALUES(?,?,?,?,?,?,?)", (snapshot_id, package, state, None if node is None else node.get("semanticSha256"), GRAPH_SCHEMA, now, None if node is None else node.get("error")))
        counts["packages"] += 1
    return counts


def scan_graph(config: dict[str, Any], db_path: Path, asset: str, depth: int, limit: int, game: str = "grounded2") -> dict[str, Any]:
    db = init_db(db_path)
    try:
        profile, snapshot = _active_reader_profile(config, db, game)
        # Carry parsed graph slices across branch/build snapshots only when the
        # complete package source fingerprint and mapping digest are identical.
        prior = db.execute("SELECT snapshot_id FROM snapshots WHERE game=? AND engine=? AND source_fingerprint=? AND mapping_sha256=? AND snapshot_id<>? ORDER BY last_seen DESC LIMIT 1", (snapshot["game"], snapshot["engine"], snapshot["source_fingerprint"], snapshot["mapping_sha256"], snapshot["snapshot_id"])).fetchone()
        if prior:
            reuse_graph_cache(db, prior["snapshot_id"], snapshot["snapshot_id"])
            db.commit()
        normalized_root = _canonical_query_root(asset)
        cached_query = db.execute("SELECT result_json FROM graph_query_cache WHERE snapshot_id=? AND root=? AND depth=? AND node_limit=? AND reader_schema=?", (snapshot["snapshot_id"], normalized_root, depth, limit, GRAPH_SCHEMA)).fetchone()
        if cached_query:
            cached = json.loads(cached_query["result_json"])
            return {"snapshot_id": snapshot["snapshot_id"], "branch": snapshot["branch"], "build_id": snapshot["build_id"], "root": cached.get("root"), "scan": {"cache_hit": True, "nodes": cached.get("node_count", 0), "edges": cached.get("edge_count", 0), "packages": cached.get("package_count", 0)}, "truncated": cached.get("truncated", False), "graph_schema": GRAPH_SCHEMA}
        before = db.execute("SELECT COUNT(*) FROM graph_scan_state WHERE snapshot_id=? AND reader_schema=?", (snapshot["snapshot_id"], GRAPH_SCHEMA)).fetchone()[0]
        profile_name = "g1" if game == "grounded1" else "g2"
        checkpoint_key = hashlib.sha256("\0".join((normalized_root, str(depth), str(limit), GRAPH_SCHEMA)).encode()).hexdigest()
        scratch_root = Path(str(profile["readerProfiles"][profile_name]["scratchRoot"])).expanduser()
        checkpoint_root = scratch_root / "graph-resume"
        checkpoint_snapshot_dir = checkpoint_root / snapshot["snapshot_id"]
        checkpoint_dir = checkpoint_snapshot_dir / checkpoint_key
        for private_dir in (checkpoint_root, checkpoint_snapshot_dir, checkpoint_dir):
            private_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
            os.chmod(private_dir, 0o700)
        output = _run_reader(profile, ["graph-scan", "--profile", profile_name, "--asset", asset, "--depth", str(depth), "--limit", str(limit), "--checkpoint-dir", str(checkpoint_dir)])
        if output.returncode != 0:
            raise Phase2Error("CUE4Parse graph scan failed; no graph rows were committed.")
        try:
            value = json.loads(output.stdout)
        except json.JSONDecodeError as exc:
            raise Phase2Error("CUE4Parse graph scan returned invalid JSON.") from exc
        db.execute("BEGIN IMMEDIATE")
        counts = _store_graph_result(db, snapshot["snapshot_id"], value)
        summary = {"root": value["root"], "node_count": counts["nodes"], "edge_count": counts["edges"], "package_count": counts["packages"], "truncated": value.get("truncated", False), "unresolved_count": value.get("unresolvedCount", 0)}
        db.execute("INSERT OR REPLACE INTO graph_query_cache VALUES(?,?,?,?,?,?)", (snapshot["snapshot_id"], value["root"], depth, limit, GRAPH_SCHEMA, json.dumps(summary, separators=(",", ":"))))
        db.commit()
        shutil.rmtree(checkpoint_dir, ignore_errors=True)
        after = db.execute("SELECT COUNT(*) FROM graph_scan_state WHERE snapshot_id=? AND reader_schema=?", (snapshot["snapshot_id"], GRAPH_SCHEMA)).fetchone()[0]
        return {"snapshot_id": snapshot["snapshot_id"], "branch": snapshot["branch"], "build_id": snapshot["build_id"], "root": value.get("root"), "scan": counts, "checkpoint_files_found": value.get("checkpointFilesFound", 0), "resumed_packages": value.get("resumedPackages", 0), "scanned_packages_total": after, "cached_package_count_before": before, "truncated": value.get("truncated", False), "unresolved_count": value.get("unresolvedCount", 0), "graph_schema": GRAPH_SCHEMA}
    finally:
        db.close()


def inspect_live(config: dict[str, Any], db_path: Path, object_path: str, fields: str, game: str) -> Any:
    normalized = object_path.replace("\\", "/").strip()
    if not normalized.startswith("/Game/") or "." not in normalized:
        raise Phase2Error("inspect requires a full object path like /Game/Package.ExportName.")
    package, object_name = normalized.rsplit(".", 1)
    selected_fields = [value.strip() for value in fields.split(",") if value.strip()]
    if len(selected_fields) > 20: raise Phase2Error("inspect accepts at most 20 selected fields.")
    db = init_db(db_path)
    try:
        profile, snapshot = _active_reader_profile(config, db, game)
        profile_name = "g1" if game == "grounded1" else "g2"
        command = ["inspect", "--profile", profile_name, "--asset", package, "--object", object_name]
        if selected_fields: command.extend(("--fields", ",".join(selected_fields)))
        result = _run_reader(profile, command)
        if result.returncode != 0: raise Phase2Error("CUE4Parse could not inspect the selected object or field.")
        return {"snapshot_id": snapshot["snapshot_id"], "branch": snapshot["branch"], "build_id": snapshot["build_id"], "object": json.loads(result.stdout), "field_limit": 20, "per_field_json_limit_bytes": 65536}
    finally:
        db.close()


def graph_query(db_path: Path, command: str, query: str = "", limit: int = 50, depth: int = 2, reverse: bool = False, output_format: str = "json", game: str = "grounded2") -> dict[str, Any] | str:
    db = init_db(db_path)
    try:
        snapshot = db.execute("SELECT * FROM snapshots WHERE game=? ORDER BY last_seen DESC LIMIT 1", (game,)).fetchone()
        if snapshot is None: raise Phase2Error("No Grounded 2 snapshot is available.")
        sid = snapshot["snapshot_id"]
        if command == "status":
            return {"snapshot": {"id": sid, "branch": snapshot["branch"], "build_id": snapshot["build_id"]}, "assets_indexed": db.execute("SELECT COUNT(*) FROM snapshot_assets WHERE snapshot_id=?", (sid,)).fetchone()[0], "packages_scanned": db.execute("SELECT COUNT(*) FROM graph_scan_state WHERE snapshot_id=? AND reader_schema=? AND status='scanned'", (sid, GRAPH_SCHEMA)).fetchone()[0], "packages_failed": db.execute("SELECT COUNT(*) FROM graph_scan_state WHERE snapshot_id=? AND reader_schema=? AND status='failed'", (sid, GRAPH_SCHEMA)).fetchone()[0], "nodes": db.execute("SELECT COUNT(*) FROM graph_nodes WHERE snapshot_id=?", (sid,)).fetchone()[0], "edges": db.execute("SELECT COUNT(*) FROM graph_edges WHERE snapshot_id=?", (sid,)).fetchone()[0], "unresolved": db.execute("SELECT COUNT(*) FROM graph_edges WHERE snapshot_id=? AND resolution='unresolved'", (sid,)).fetchone()[0], "candidate_or_unverified_references": db.execute("SELECT COUNT(*) FROM graph_edges WHERE snapshot_id=? AND resolution IN ('package_path_candidate','package_loaded_object_unverified')", (sid,)).fetchone()[0], "graph_schema": GRAPH_SCHEMA}
        if command == "search":
            term = f"%{query.casefold()}%"
            rows = db.execute("SELECT DISTINCT kind,node_id AS path,package_path AS package,class_name FROM graph_nodes WHERE snapshot_id=? AND (lower(node_id) LIKE ? OR lower(class_name) LIKE ?) ORDER BY node_id LIMIT ?", (sid, term, term, limit)).fetchall()
            if len(rows) < limit:
                remain = limit - len(rows)
                rows += db.execute("SELECT 'package' AS kind, asset_path AS path, asset_path AS package, NULL AS class_name FROM snapshot_assets WHERE snapshot_id=? AND lower(asset_path) LIKE ? AND asset_path NOT IN (SELECT package_path FROM graph_scan_state WHERE snapshot_id=?) ORDER BY asset_path LIMIT ?", (sid, term, sid, remain)).fetchall()
            return {"results": [dict(row) for row in rows[:limit]], "limit": limit, "truncated": len(rows) >= limit}
        if command == "unresolved":
            rows = db.execute("SELECT source_node,source_package,target_path,target_object,field_path,relation,resolution FROM graph_edges WHERE snapshot_id=? AND resolution IN ('unresolved','package_path_candidate','package_loaded_object_unverified') ORDER BY source_package,source_node LIMIT ?", (sid, limit)).fetchall()
            return {"items": [dict(r) for r in rows], "pending_or_unresolved": db.execute("SELECT COUNT(*) FROM graph_edges WHERE snapshot_id=? AND resolution IN ('unresolved','package_path_candidate','package_loaded_object_unverified')", (sid,)).fetchone()[0], "limit": limit, "truncated": len(rows) == limit}
        if command == "inspect":
            query, _, requested_fields = query.partition(":")
            rows = db.execute("SELECT * FROM graph_nodes WHERE snapshot_id=? AND (node_id=? OR node_id LIKE ?) LIMIT 1", (sid, query, query + ".%")).fetchone()
            if rows is None: raise Phase2Error("Object not found in the scanned graph; scan its package first.")
            node = dict(rows)
            node["properties"] = [dict(r) for r in db.execute("SELECT property_name,json_type,semantic_sha256 FROM graph_properties WHERE snapshot_id=? AND node_id=? ORDER BY property_name", (sid, node["node_id"]))]
            node["rows"] = [dict(r) for r in db.execute("SELECT row_name,value_type,semantic_sha256 FROM graph_rows WHERE snapshot_id=? AND node_id=? ORDER BY row_name", (sid, node["node_id"]))]
            if requested_fields:
                fields = set(requested_fields.split(",")); node["properties"] = [p for p in node["properties"] if p["property_name"] in fields]
            return node
        if command in ("graph", "impact"):
            target = query
            edges = db.execute("SELECT * FROM graph_edges WHERE snapshot_id=?", (sid,)).fetchall()
            adjacency: dict[str, set[str]] = {}
            reverse_map: dict[str, set[str]] = {}
            for e in edges:
                source, package = e["source_node"], e["source_package"]
                dest_object, dest_package = e["target_object"] or "", e["target_path"] or ""
                dest = dest_object or dest_package
                adjacency.setdefault(source, set()).add(dest)
                adjacency.setdefault(package, set()).add(dest)
                reverse_map.setdefault(dest, set()).add(source)
                if dest_package: reverse_map.setdefault(dest_package, set()).add(source)
            relation = reverse_map if reverse or command == "impact" else adjacency
            matching_nodes = {r["node_id"] for r in db.execute("SELECT node_id FROM graph_nodes WHERE snapshot_id=? AND package_path=?", (sid, target))} if target.startswith("/Game/") and "." not in target.rsplit("/",1)[-1] else set()
            seeds = {target, *matching_nodes}
            seen, frontier = set(seeds), set(seeds)
            for _ in range(min(depth, 5)):
                next_frontier = set()
                for item in frontier:
                    next_frontier.update(relation.get(item, set()) - seen)
                if len(seen) + len(next_frontier) > limit:
                    next_frontier = set(sorted(next_frontier)[:max(0, limit - len(seen))])
                seen.update(next_frontier); frontier = next_frontier
                if not frontier: break
            result_paths = sorted(seen - seeds)[:limit]
            selected = {target, *seeds, *result_paths}
            selected_edges = [dict(e) for e in edges if (e["target_path"] or e["target_object"] or "") in selected or e["source_node"] in selected]
            selected_nodes = [dict(r) for r in db.execute("SELECT * FROM graph_nodes WHERE snapshot_id=? ORDER BY node_id LIMIT ?", (sid, limit)).fetchall() if r["node_id"] in selected or r["package_path"] in selected]
            payload = {"root": target, "direction": "reverse" if reverse or command == "impact" else "forward", "depth": depth, "results": result_paths, "nodes": selected_nodes, "edges": selected_edges[:limit], "truncated": bool(frontier) and len(seen) >= limit, "coverage": "only scanned package relationships; unresolved targets remain explicit"}
            if output_format == "graphml":
                from xml.sax.saxutils import escape
                selected_edges = selected_edges[:limit]
                paths = sorted({n["node_id"] for n in selected_nodes} | {e["source_node"] for e in selected_edges} | {e["target_path"] or e["target_object"] or "" for e in selected_edges if e["target_path"] or e["target_object"]})
                ids = {path: f"n{i}" for i, path in enumerate(paths)}
                body = "".join(f'<node id="{ids[path]}"><data key="path">{escape(path)}</data></node>' for path in paths)
                body += "".join('<edge id="e{}" source="{}" target="{}"><data key="relation">{}</data><data key="field">{}</data></edge>'.format(i, ids[e["source_node"]], ids[e["target_path"] or e["target_object"]], escape(e["relation"]), escape(e["field_path"] or "")) for i, e in enumerate(selected_edges) if e["source_node"] in ids and (e["target_path"] or e["target_object"]) in ids)
                return f'<?xml version="1.0" encoding="UTF-8"?><graphml xmlns="http://graphml.graphdrawing.org/xmlns"><key id="path" for="node" attr.name="path" attr.type="string"/><key id="relation" for="edge" attr.name="relation" attr.type="string"/><key id="field" for="edge" attr.name="field" attr.type="string"/><graph id="aphidex" edgedefault="directed">{body}</graph></graphml>'
            return payload
        raise Phase2Error("Unsupported graph query.")
    finally:
        db.close()


def semantic_diff(db_path: Path, left: str, right: str, limit: int = 100) -> dict[str, Any]:
    db = init_db(db_path)
    try:
        snapshots = []
        for value in (left, right):
            row = _latest_snapshot(db, value) if value in ("stable", "public_test_build") else db.execute("SELECT * FROM snapshots WHERE snapshot_id=?", (value,)).fetchone()
            if row is None: raise Phase2Error("No saved snapshot exists for: " + value)
            snapshots.append(row)
        a, b = snapshots
        left_packages = {r["package_path"] for r in db.execute("SELECT package_path FROM graph_scan_state WHERE snapshot_id=? AND reader_schema=? AND status='scanned'", (a["snapshot_id"], GRAPH_SCHEMA))}
        right_packages = {r["package_path"] for r in db.execute("SELECT package_path FROM graph_scan_state WHERE snapshot_id=? AND reader_schema=? AND status='scanned'", (b["snapshot_id"], GRAPH_SCHEMA))}
        compared_packages = left_packages & right_packages
        left_nodes = {r["node_id"]: r for r in db.execute("SELECT * FROM graph_nodes WHERE snapshot_id=? AND kind='object'", (a["snapshot_id"],)) if r["package_path"] in compared_packages}
        right_nodes = {r["node_id"]: r for r in db.execute("SELECT * FROM graph_nodes WHERE snapshot_id=? AND kind='object'", (b["snapshot_id"],)) if r["package_path"] in compared_packages}
        common = set(left_nodes) & set(right_nodes)
        modified = sorted(path for path in common if left_nodes[path]["semantic_sha256"] != right_nodes[path]["semantic_sha256"])
        added, removed = sorted(set(right_nodes) - set(left_nodes)), sorted(set(left_nodes) - set(right_nodes))
        common_packages = {_canonical_graph_package(r["asset_path"]) for r in db.execute("SELECT asset_path FROM snapshot_assets WHERE snapshot_id=?", (a["snapshot_id"],))} & {_canonical_graph_package(r["asset_path"]) for r in db.execute("SELECT asset_path FROM snapshot_assets WHERE snapshot_id=?", (b["snapshot_id"],))}
        unverified = common_packages - compared_packages
        row_nodes = _nodes_with_rows(db, a["snapshot_id"], b["snapshot_id"], compared_packages)
        return {"left": {"id": a["snapshot_id"], "branch": a["branch"], "build_id": a["build_id"]}, "right": {"id": b["snapshot_id"], "branch": b["branch"], "build_id": b["build_id"]}, "objects": {"added": added[:limit], "removed": removed[:limit], "modified": modified[:limit], "counts": {"added": len(added), "removed": len(removed), "modified": len(modified)}}, "properties": _diff_property_rows(db, a["snapshot_id"], b["snapshot_id"], modified, limit), "data_table_rows": _diff_data_rows(db, a["snapshot_id"], b["snapshot_id"], row_nodes, limit), "references": _diff_edge_rows(db, a["snapshot_id"], b["snapshot_id"], limit, compared_packages), "packages": {"common_unscanned_or_uncompared": len(unverified), "compared_packages": len(compared_packages)}, "binary_container_changes": {"changed_same_path": compare_snapshots(db_path, a["snapshot_id"], b["snapshot_id"])["containers"]["changed_same_path"]}, "truncated_limit": limit, "note": "Object/property deltas are semantic JSON hashes only for packages scanned on both sides; DataTable RowMap is compared independently. Package binary hashes are not independently available from CUE4Parse IoStore. Unscanned paths are unknown, not unchanged."}
    finally:
        db.close()


def _diff_property_rows(db: sqlite3.Connection, left: str, right: str, nodes: list[str], limit: int) -> dict[str, Any]:
    added, removed, modified = [], [], []
    for node in nodes[:limit]:
        before = {r["property_name"]: r["semantic_sha256"] for r in db.execute("SELECT property_name,semantic_sha256 FROM graph_properties WHERE snapshot_id=? AND node_id=?", (left, node))}
        after = {r["property_name"]: r["semantic_sha256"] for r in db.execute("SELECT property_name,semantic_sha256 FROM graph_properties WHERE snapshot_id=? AND node_id=?", (right, node))}
        added.extend((node, k) for k in after.keys() - before.keys()); removed.extend((node, k) for k in before.keys() - after.keys()); modified.extend((node, k) for k in before.keys() & after.keys() if before[k] != after[k])
    return {"added": added[:limit], "removed": removed[:limit], "modified": modified[:limit], "counts": {"added": len(added), "removed": len(removed), "modified": len(modified)}}


def _nodes_with_rows(db: sqlite3.Connection, left: str, right: str, packages: set[str]) -> list[str]:
    result: set[str] = set()
    for snapshot_id in (left, right):
        for package in packages:
            result.update(row["node_id"] for row in db.execute("SELECT DISTINCT r.node_id FROM graph_rows r JOIN graph_nodes n ON n.snapshot_id=r.snapshot_id AND n.node_id=r.node_id WHERE r.snapshot_id=? AND n.package_path=?", (snapshot_id, package)))
    return sorted(result)


def _diff_data_rows(db: sqlite3.Connection, left: str, right: str, nodes: list[str], limit: int) -> dict[str, Any]:
    added, removed, modified = [], [], []
    for node in nodes[:limit]:
        before = {r["row_name"]: r["semantic_sha256"] for r in db.execute("SELECT row_name,semantic_sha256 FROM graph_rows WHERE snapshot_id=? AND node_id=?", (left, node))}
        after = {r["row_name"]: r["semantic_sha256"] for r in db.execute("SELECT row_name,semantic_sha256 FROM graph_rows WHERE snapshot_id=? AND node_id=?", (right, node))}
        added.extend((node, k) for k in after.keys() - before.keys()); removed.extend((node, k) for k in before.keys() - after.keys()); modified.extend((node, k) for k in before.keys() & after.keys() if before[k] != after[k])
    return {"added": added[:limit], "removed": removed[:limit], "modified": modified[:limit], "counts": {"added": len(added), "removed": len(removed), "modified": len(modified)}}


def _diff_edge_rows(db: sqlite3.Connection, left: str, right: str, limit: int, packages: set[str]) -> dict[str, Any]:
    if not packages: return {"added": [], "removed": [], "counts": {"added": 0, "removed": 0}}
    columns = "source_node,target_path,target_object,field_path,relation,resolution"
    marks = ",".join("?" for _ in packages)
    before = {tuple(row) for row in db.execute(f"SELECT {columns} FROM graph_edges WHERE snapshot_id=? AND source_package IN ({marks})", (left, *packages))}
    after = {tuple(row) for row in db.execute(f"SELECT {columns} FROM graph_edges WHERE snapshot_id=? AND source_package IN ({marks})", (right, *packages))}
    added, removed = sorted(after - before), sorted(before - after)
    return {"added": added[:limit], "removed": removed[:limit], "counts": {"added": len(added), "removed": len(removed)}}


def public_result(value: Any) -> Any:
    if isinstance(value, Path):
        return str(value)
    if isinstance(value, dict):
        return {key: public_result(item) for key, item in value.items() if not key.startswith("_")}
    if isinstance(value, list):
        return [public_result(item) for item in value]
    return value


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, help="Ignored, device-local config. Defaults to docs/extractor-v2/device.local.json.")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("detect", help="Detect Steam branch/build and verify its mapping with representative packages.")
    snapshot_parser = sub.add_parser("snapshot", help="Index the active game installation into the local content-addressed SQLite store.")
    snapshot_parser.add_argument("--game", choices=("grounded1", "grounded2"), default="grounded2")
    compare = sub.add_parser("compare", help="Compare latest branch snapshots or two snapshot IDs.")
    compare.add_argument("left", help="stable, public_test_build, or snapshot ID")
    compare.add_argument("right", help="stable, public_test_build, or snapshot ID")
    graph = sub.add_parser("graph", help="Scan a bounded object dependency neighborhood into SQLite.")
    graph.add_argument("asset")
    graph.add_argument("--game", choices=("grounded1", "grounded2"), default="grounded2")
    graph.add_argument("--depth", type=int, default=1)
    graph.add_argument("--limit", type=int, default=50)
    graph.add_argument("--reverse", action="store_true", help="Also include cached dependents.")
    graph.add_argument("--format", choices=("json", "graphml"), default="json")
    query = sub.add_parser("search", help="Search indexed packages and graph objects.")
    query.add_argument("term")
    query.add_argument("--game", choices=("grounded1", "grounded2"), default="grounded2")
    query.add_argument("--limit", type=int, default=50)
    inspect = sub.add_parser("inspect", help="Inspect a graph-scanned object and selected properties.")
    inspect.add_argument("object")
    inspect.add_argument("--game", choices=("grounded1", "grounded2"), default="grounded2")
    inspect.add_argument("--limit", type=int, default=50)
    inspect.add_argument("--fields", default="")
    inspect.add_argument("--cached", action="store_true", help="Read hashes and properties from the persisted graph instead of opening the source package.")
    graph_query_parser = sub.add_parser("walk", help="Walk the cached graph; use --reverse for dependents.")
    graph_query_parser.add_argument("object")
    graph_query_parser.add_argument("--game", choices=("grounded1", "grounded2"), default="grounded2")
    graph_query_parser.add_argument("--reverse", action="store_true")
    graph_query_parser.add_argument("--depth", type=int, default=2)
    graph_query_parser.add_argument("--limit", type=int, default=50)
    graph_query_parser.add_argument("--format", choices=("json", "graphml"), default="json")
    impact = sub.add_parser("impact", help="Find cached dependents of a changed object/package.")
    impact.add_argument("object")
    impact.add_argument("--game", choices=("grounded1", "grounded2"), default="grounded2")
    impact.add_argument("--depth", type=int, default=2)
    impact.add_argument("--limit", type=int, default=50)
    unresolved = sub.add_parser("unresolved", help="List unresolved references from scanned packages.")
    unresolved.add_argument("--game", choices=("grounded1", "grounded2"), default="grounded2")
    unresolved.add_argument("--limit", type=int, default=50)
    status = sub.add_parser("status", help="Show snapshot and graph coverage.")
    status.add_argument("--game", choices=("grounded1", "grounded2"), default="grounded2")
    status.add_argument("--limit", type=int, default=50)
    diff = sub.add_parser("diff", help="Compare snapshots and known semantic deltas.")
    diff.add_argument("left")
    diff.add_argument("right")
    diff.add_argument("--limit", type=int, default=100)
    args = parser.parse_args(argv)
    try:
        config, _ = load_local_config(args.config)
        phase2 = config.get("phase2", {})
        raw_db_path = phase2.get("databasePath")
        db_path = Path(str(raw_db_path)).expanduser() if raw_db_path else None
        if args.command == "detect":
            result = detect_active(config)
        elif args.command == "snapshot":
            if db_path is None:
                raise Phase2Error("Set phase2.databasePath in the ignored local device configuration.")
            result = create_snapshot(config, db_path, args.game)
        elif args.command == "compare":
            if db_path is None or not db_path.is_file():
                raise Phase2Error("No local snapshot database exists yet.")
            result = compare_snapshots(db_path, args.left, args.right)
        elif args.command == "graph":
            if db_path is None or not 0 <= args.depth <= 5 or not 1 <= args.limit <= 250: raise Phase2Error("Graph depth must be 0..5 and limit 1..250; configure phase2.databasePath.")
            result = scan_graph(config, db_path, args.asset, args.depth, args.limit, args.game)
            if args.reverse:
                dependents = graph_query(db_path, "graph", result.get("root", args.asset), args.limit, args.depth, True, "json", args.game)
                result["cached_dependents"] = {"count": len(dependents.get("results", [])), "items": dependents.get("results", [])[:args.limit]}
        elif args.command == "diff":
            if db_path is None or not 1 <= args.limit <= 1000: raise Phase2Error("Diff limit must be 1..1000 and phase2.databasePath must be configured.")
            result = semantic_diff(db_path, args.left, args.right, args.limit)
        else:
            if db_path is None or not db_path.is_file(): raise Phase2Error("No local snapshot database exists yet.")
            query = getattr(args, "term", getattr(args, "object", ""))
            limit = getattr(args, "limit", 50)
            if not 1 <= limit <= 250: raise Phase2Error("Query limit must be 1..250.")
            if args.command == "inspect" and not args.cached:
                result = inspect_live(config, db_path, args.object, args.fields, args.game)
            else:
                if args.command == "inspect" and getattr(args, "fields", ""):
                    query = query + ":" + args.fields
                result = graph_query(db_path, args.command if args.command in ("search", "inspect", "unresolved", "status", "impact") else "graph", query, limit, getattr(args, "depth", 2), getattr(args, "reverse", False), getattr(args, "format", "json"), getattr(args, "game", "grounded2"))
        print(json.dumps(public_result(result), ensure_ascii=False, separators=(",", ":")))
        return 0
    except Phase2Error as exc:
        print(json.dumps({"status": "blocked", "reason": str(exc)}, ensure_ascii=False), file=sys.stderr)
        return 3
    except Exception as exc:  # Keep diagnostic detail local; avoid serializing device paths.
        print(json.dumps({"status": "error", "type": type(exc).__name__}, ensure_ascii=False), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
