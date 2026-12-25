#!/usr/bin/env python3
"""Compone el catálogo navegable G1 desde fuentes estáticas verificadas."""

import argparse
import hashlib
import json
from pathlib import Path

MAP_SHA256 = "bc62f85a36e9e1a2eaab684f47b682dffeb5b31bb23c12f14c956fe943182785"
EVIDENCE_SHA256 = "3871e409097b77770642ee25ce6aa964c1aff6fd5aae162722aa8c1230aa3955"


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def build(app_root, image_path, evidence_path):
    assert hashlib.sha256(image_path.read_bytes()).hexdigest() == MAP_SHA256
    assert hashlib.sha256(evidence_path.read_bytes()).hexdigest() == EVIDENCE_SHA256
    evidence = read(evidence_path)
    sites = read(app_root / "assets/data/g1_unique_item_sources_v2.json")
    anchors = read(app_root / "assets/data/g1_map_reference_anchors.json")
    assert evidence["schema"] == "aphidex-g1-native-schematic-v1"
    assert evidence["snapshot"] == sites["sourceSnapshot"] == anchors["sourceSnapshot"]
    assert evidence["dimensions"] == [1024, 1024]
    assert evidence["pngSha256"] == MAP_SHA256
    assert evidence["maxErrorAt512"] < 5.12
    assert len(evidence["projectionControls"]) == len(anchors["anchors"]) == 5
    assert len(sites["sites"]) == 35
    markers = []
    for site in sites["sites"]:
        assert site["coordinateConfidence"] == "level_relative_approximate"
        assert site["runtimeAvailability"] == "unknown"
        markers.append({
            "id": site["id"], "targetType": "equipment",
            "targetId": site["baseItemId"], "technicalId": site["baseItemId"],
            "map": "surface", "u": site["u"], "v": site["v"],
            "type": "approximate_native_source", "conditional": False,
            "runtimeConfirmed": False, "environmentHazards": [],
        })
    for control in anchors["anchors"]:
        matching = next(row for row in evidence["projectionControls"]
                        if control["id"].endswith(":" + row["id"]))
        assert matching["errorPixels"] < 5.12
        marker_id = control["id"].rsplit(":", 1)[-1]
        markers.append({
            "id": marker_id, "targetType": "defense",
            "targetId": marker_id, "technicalId": marker_id,
            "map": "surface", "u": control["u"], "v": control["v"],
            "type": "static_visual_reference", "conditional": False,
            "runtimeConfirmed": False, "environmentHazards": [],
        })
    assert len({row["id"] for row in markers}) == len(markers) == 40
    assert all(0 <= row["u"] <= 1 and 0 <= row["v"] <= 1 for row in markers)
    return {
        "schema": "aphidex-g1-schematic-map-v1",
        "sourceSnapshot": evidence["snapshot"],
        "textureSha256": MAP_SHA256,
        "coordinateConfidence": "level_relative_approximate",
        "runtimeAvailability": "unknown",
        "maps": {
            "surface": {
                "id": "surface",
                "texture": "assets/g1/native_schematic_v2.png",
                "worldBounds": {
                    "minX": 0, "minY": 0, "maxX": 1024, "maxY": 1024},
                "sourceTextureSize": {"width": 1024, "height": 1024},
                "contentPixelBounds": {"x": 0, "y": 0,
                                       "width": 1024, "height": 1024},
                "textureSize": {"width": 1024, "height": 1024},
                "hazards": [],
            }
        },
        "markers": markers,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_root", type=Path)
    parser.add_argument("native_map_png", type=Path)
    parser.add_argument("private_evidence", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    result = build(args.app_root, args.native_map_png, args.private_evidence)
    args.output.write_text(
        json.dumps(result, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8")
    print(json.dumps({"markers": len(result["markers"]),
                      "equipment": 35, "visualControls": 5}))


if __name__ == "__main__":
    main()
