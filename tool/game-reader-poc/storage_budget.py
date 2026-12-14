#!/usr/bin/env python3
"""Report the private SSD budget used by Aphidex Extractor v2."""
from __future__ import annotations

import argparse
import json
import os
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

DEFAULT_CONFIG = Path(__file__).resolve().parents[2] / "docs/extractor-v2/device.local.json"


def _measure(path: Path) -> tuple[int, int, int]:
    apparent = allocated = files = 0
    if path.is_symlink():
        return 0, 0, 0
    if path.is_file():
        stat = path.stat()
        return stat.st_size, getattr(stat, "st_blocks", 0) * 512, 1
    if not path.is_dir():
        return 0, 0, 0
    for root, dirs, names in os.walk(path, followlinks=False):
        base = Path(root)
        dirs[:] = [name for name in dirs if not (base / name).is_symlink()]
        for name in names:
            item = base / name
            try:
                if item.is_symlink() or not item.is_file():
                    continue
                stat = item.stat()
            except OSError:
                continue
            apparent += stat.st_size
            allocated += getattr(stat, "st_blocks", 0) * 512
            files += 1
    return apparent, allocated, files


def build_report(config_path: Path = DEFAULT_CONFIG) -> dict[str, Any]:
    config = json.loads(config_path.read_text(encoding="utf-8"))
    budget = config.get("storageBudget")
    if not isinstance(budget, dict):
        raise ValueError("private device config has no storageBudget section")
    root = Path(str(budget["rootPath"])).expanduser().resolve()
    if not root.is_dir():
        raise ValueError("configured private extractor storage root is unavailable")
    initial = int(budget.get("initialBudgetBytes", 5_000_000_000))
    warning = int(budget.get("warningAtBytes", 4_000_000_000))
    maximum = int(budget.get("maximumAuthorizedBytes", 10_000_000_000))
    if not (0 < warning <= initial <= maximum):
        raise ValueError("storage budget thresholds are inconsistent")

    components: dict[str, dict[str, int]] = {}
    for child in sorted(root.iterdir(), key=lambda p: p.name.casefold()):
        apparent, allocated, files = _measure(child)
        components[child.name] = {"apparent_bytes": apparent, "allocated_bytes": allocated, "files": files}
    allocated_total = sum(item["allocated_bytes"] for item in components.values())
    apparent_total = sum(item["apparent_bytes"] for item in components.values())
    if allocated_total >= maximum:
        status = "hard_limit_reached"
    elif allocated_total > initial:
        status = "authorized_expansion_warning"
    elif allocated_total >= warning:
        status = "approaching_initial_budget"
    else:
        status = "within_initial_budget"
    statv = os.statvfs(root)
    scratch = Path(str(config["readerProfiles"]["g2"]["scratchRoot"])).expanduser().resolve()
    scratch_details: dict[str, dict[str, int]] = {}
    if scratch.is_dir():
        for child in sorted(scratch.iterdir(), key=lambda p: p.name.casefold()):
            apparent, allocated, files = _measure(child)
            scratch_details[child.name] = {"apparent_bytes": apparent, "allocated_bytes": allocated, "files": files}
    return {
        "schema": "aphidex-extractor-storage-budget-v1",
        "measured_at_utc": datetime.now(timezone.utc).isoformat(),
        "storage_root": "XDG_DATA_HOME/aphidex/extractor-v2",
        "filesystem_available_bytes": statv.f_bavail * statv.f_frsize,
        "budget_bytes": {"initial": initial, "warning_at": warning, "maximum_authorized": maximum},
        "used_bytes": {"allocated": allocated_total, "apparent": apparent_total},
        "remaining_to_maximum_bytes": max(0, maximum - allocated_total),
        "status": status,
        "components": components,
        "scratch_top_level_components": scratch_details,
        "automatic_deletion": False,
        "baselines_are_never_pruned": True,
    }


def write_report(report: dict[str, Any], root: Path) -> Path:
    target_dir = root / "budget"
    target_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(target_dir, 0o700)
    target = target_dir / "latest.json"
    fd, temporary = tempfile.mkstemp(prefix=".budget-", suffix=".tmp", dir=target_dir)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(report, stream, ensure_ascii=False, separators=(",", ":"))
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.chmod(temporary, 0o600)
        os.replace(temporary, target)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)
    return target


def enforce_write_budget(config_path: Path = DEFAULT_CONFIG) -> dict[str, Any]:
    report = build_report(config_path)
    used = int(report["used_bytes"]["allocated"])
    limits = report["budget_bytes"]
    config = json.loads(config_path.read_text(encoding="utf-8"))
    reserve = int(config["storageBudget"].get("operationReserveBytes", 1_000_000_000))
    if report["status"] in {"approaching_initial_budget", "authorized_expansion_warning"}:
        print(f"WARNING: extractor SSD use is {used} bytes; status={report['status']}", file=sys.stderr)
    if used >= int(limits["maximum_authorized"]) or used + reserve > int(limits["maximum_authorized"]):
        raise ValueError("extractor write blocked: hard SSD budget or operation reserve would be exceeded")
    return report


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    parser.add_argument("--no-record", action="store_true", help="Report without updating the private latest report.")
    args = parser.parse_args(argv)
    try:
        report = build_report(args.config)
        root = Path(json.loads(args.config.read_text(encoding="utf-8"))["storageBudget"]["rootPath"]).expanduser()
        if not args.no_record:
            report["report_file"] = str(write_report(report, root).relative_to(root))
        print(json.dumps(report, ensure_ascii=False, separators=(",", ":")))
        return 2 if report["status"] == "hard_limit_reached" else 0
    except (OSError, ValueError, KeyError, json.JSONDecodeError) as exc:
        print(json.dumps({"status": "blocked", "reason": str(exc)}, separators=(",", ":")), file=sys.stderr)
        return 3


if __name__ == "__main__":
    raise SystemExit(main())
