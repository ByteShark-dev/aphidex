#!/usr/bin/env python3
"""Integra fuentes fijas V2 y conserva incertidumbre espacial y de runtime."""

import argparse
import hashlib
import json
from pathlib import Path

EVIDENCE_SHA256 = "0ed7b659f79ab22e9dec3b6eba96042e20c9d0a9a5a662fc1ffc70889d7cb8c2"


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write(path, value, newline="\n"):
    rendered = (json.dumps(value, ensure_ascii=False, indent=2) + "\n")
    path.write_bytes(rendered.replace("\n", newline).encode("utf-8"))


def build(app_root, evidence_path):
    assert hashlib.sha256(evidence_path.read_bytes()).hexdigest() == EVIDENCE_SHA256
    evidence = read(evidence_path)
    assert evidence["g1"]["summary"]["points"] == 47
    assert evidence["g2"]["summary"]["statuses"]["native_static_fixed_source"] == 22
    app_map = read(app_root / "assets/data/g2/map.json")
    equipment = read(app_root / "assets/data/g2/equipment.json")
    markers = {row["id"]: row for row in app_map["markers"]}
    items = {row["id"]: row for row in equipment["items"]}
    assert len(markers) in (4556, 4565) and len(items) == 220
    new_count = 0
    for source in evidence["g2"]["records"]:
        if source["status"] != "native_static_fixed_source":
            continue
        item_id = source["itemId"].split(":")[-1]
        assert item_id in items and source["poolAlternatives"] == 1
        assert source["runtimeConfirmed"] is False
        guid = source["locationGuid"]
        if source["existingMarkerId"]:
            assert source["existingMarkerId"] == guid and guid in markers
        coords = source["coordinates"]
        assert coords["map"] in app_map["maps"]
        assert 0 <= coords["u"] <= 1 and 0 <= coords["v"] <= 1
        source_type = ("native_static_pickup" if source["method"] == "direct_class"
                       else "native_static_loot_source")
        marker = markers.get(guid)
        if marker is None:
            marker = {
                "id": guid, "targetType": "equipment", "targetId": item_id,
                "technicalId": item_id, "map": coords["map"],
                "u": coords["u"], "v": coords["v"],
                "world": source["nativeXY"], "type": source_type,
                "conditional": bool(source["evidence"].get("conditional", False)),
                "environmentHazards": [], "runtimeConfirmed": False,
                "sourceMethod": source["method"],
            }
            app_map["markers"].append(marker)
            markers[guid] = marker
            new_count += 1
        else:
            assert marker["targetType"] == "equipment"
            assert marker["targetId"] == item_id
            assert marker["map"] == coords["map"]
            assert abs(marker["u"] - coords["u"]) < 1e-9
            assert abs(marker["v"] - coords["v"]) < 1e-9
            marker["type"] = source_type
            marker["runtimeConfirmed"] = False
            marker["sourceMethod"] = source["method"]
        locations = items[item_id]["locations"]
        existing = next((row for row in locations if row["id"] == guid), None)
        if existing is None:
            locations.append(dict(marker))
        else:
            existing.update(marker)
    assert new_count in (0, 9) and len(app_map["markers"]) == 4565
    assert sum(len(row["locations"]) for row in equipment["items"]) == 22

    # Agrupar variantes base/NG+ del mismo sitio, sin perder sus IDs nativos.
    sites = []
    for source in evidence["g1"]["records"]:
        assert source["coordinateFrame"] == "level_relative_approximate"
        assert source["runtimeConfirmed"] is False
        coords = source["coordinates"]
        assert coords["map"] == "backyard"
        assert 0 <= coords["u"] <= 1 and 0 <= coords["v"] <= 1
        item_id = source["itemId"].split(":")[-1]
        base_id = item_id.removesuffix("NG+")
        site = next((site for site in sites
                     if site["baseItemId"] == base_id
                     and abs(site["u"] - coords["u"]) < .001
                     and abs(site["v"] - coords["v"]) < .001), None)
        if site is None:
            site = {
                "id": hashlib.sha256(source["locationId"].encode()).hexdigest()[:16],
                "baseItemId": base_id, "map": "backyard",
                "u": coords["u"], "v": coords["v"],
                "coordinateConfidence": "level_relative_approximate",
                "runtimeAvailability": "unknown", "sources": [],
            }
            sites.append(site)
        site["sources"].append({
            "itemId": item_id, "method": source["method"],
            "ngPlusOnly": item_id.endswith("NG+"),
            "locationEvidenceId": hashlib.sha256(
                source["locationId"].encode()).hexdigest()[:16],
        })
    assert len(sites) == 35
    g1_asset = {
        "schema": "aphidex-g1-unique-item-source-references-v1",
        "sourceSnapshot": evidence["g1"]["snapshot"]["id"],
        "coordinateConfidence": "level_relative_approximate",
        "runtimeAvailability": "unknown",
        "notice": "Approximate native source positions; level transforms and runtime activation are unverified.",
        "sites": sites,
    }
    fixed_g2_by_item = {}
    conditional_g2_by_item = {}
    for source in evidence["g2"]["records"]:
        item_id = source["itemId"].split(":")[-1]
        target = (fixed_g2_by_item if source["status"] == "native_static_fixed_source"
                  else conditional_g2_by_item)
        target[item_id] = target.get(item_id, 0) + 1
    coverage = {}
    for game in ("g1", "g2"):
        entries = []
        for row in evidence[game]["coverage"]:
            item_id = row["itemId"].split(":")[-1]
            entry = {
                "itemId": item_id,
                "status": row["status"],
                "nativeAcquisitionMethods": row["nativeAcquisitionMethods"],
                "runtimeAvailability": "unknown",
            }
            if game == "g1":
                entry["approximateSiteIds"] = [
                    site["id"] for site in sites
                    if any(source["itemId"] == item_id for source in site["sources"])
                ]
            else:
                entry["fixedSourceCount"] = fixed_g2_by_item.get(item_id, 0)
                entry["resourceOrConditionalSourceCount"] = (
                    conditional_g2_by_item.get(item_id, 0))
            entries.append(entry)
        coverage[game] = entries
    assert len(coverage["g1"]) == 81 and len(coverage["g2"]) == 68
    coverage_asset = {
        "schema": "aphidex-v2-unique-item-source-coverage-v1",
        "runtimeAvailability": "unknown",
        "notice": "A source is not a guaranteed item drop or proof of runtime presence.",
        "g1": coverage["g1"], "g2": coverage["g2"],
        "exceptions": [{"itemId": row["itemId"].split(":")[-1],
                        "status": row["status"]}
                       for row in evidence["exceptions"]],
    }
    return app_map, equipment, g1_asset, coverage_asset


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_root", type=Path)
    parser.add_argument("private_evidence", type=Path)
    parser.add_argument("output_root", type=Path)
    args = parser.parse_args()
    app_map, equipment, g1_asset, coverage_asset = build(
        args.app_root, args.private_evidence)
    write(args.output_root / "map.json", app_map)
    write(args.output_root / "equipment.json", equipment, newline="\r\n")
    write(args.output_root / "g1_unique_item_sources_v2.json", g1_asset)
    write(args.output_root / "unique_item_source_coverage_v2.json", coverage_asset)
    print(json.dumps({"g2_markers": len(app_map["markers"]),
                      "g2_item_locations": 22, "g1_sites": len(g1_asset["sites"]),
                      "g1_coverage": len(coverage_asset["g1"]),
                      "g2_coverage": len(coverage_asset["g2"])}))


if __name__ == "__main__":
    main()
