#!/usr/bin/env python3
"""Incorpora bases verificadas de iconos G1 con distintivo de variante."""
import argparse
import hashlib
import json
import tarfile
from pathlib import Path

EVIDENCE_SHA = "a02949dcccaa1c5967d87f7b4b08a1c9b52925866dee6f218738b93b10e86cf6"


def apply(catalog_path, evidence_path, archive_root, output_root):
    assert hashlib.sha256(evidence_path.read_bytes()).hexdigest() == EVIDENCE_SHA
    evidence = json.loads(evidence_path.read_text())
    catalog = json.loads(catalog_path.read_text())
    assert catalog["sourceSnapshot"] == evidence["snapshot"]["id"]
    assert {r["itemId"].split(":")[-1] for r in evidence["records"]} == {
        "DivingLantern+", "Flippers+", "Torch+"}
    for row in evidence["records"]:
        archive = archive_root / row["archive"]
        if not archive.exists():
            archive = evidence_path.parent / row["archive"]
        with tarfile.open(archive, "r:gz") as source:
            data = source.extractfile(row["member"]).read()
        assert hashlib.sha256(data).hexdigest() == row["baseTextureSha256"]
        assert data[:8] == b"\x89PNG\r\n\x1a\n"
        assert int.from_bytes(data[16:20], "big") == int.from_bytes(data[20:24], "big") == 128
        item = next(item for item in catalog["items"] if item["nativeId"] == row["itemId"])
        item["icon"] = "assets/g1/equipment/icons_v2/" + item["id"] + ".png"
        item["iconStatus"] = row["status"]
        item["iconSha256"] = row["baseTextureSha256"]
        item["iconBadge"] = "+"
        destination = output_root / item["icon"]
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(data)
    destination = output_root / "assets/data/g1_catalog_candidates_v2.json"
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("catalog", "evidence", "archive_root", "output_root"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    apply(args.catalog, args.evidence, args.archive_root, args.output_root)
