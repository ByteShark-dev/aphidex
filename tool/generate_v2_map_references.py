#!/usr/bin/env python3
"""Publica solo anclas G1 con control visual estático independiente."""

import argparse
import hashlib
import json
from pathlib import Path

EVIDENCE_SHA256 = "b7062e8437abea3c70320ab9715fc048c5cf003e91665f66c39987b010696bde"


def build(evidence_path):
    assert hashlib.sha256(evidence_path.read_bytes()).hexdigest() == EVIDENCE_SHA256
    evidence = json.loads(evidence_path.read_text(encoding="utf-8"))
    g1 = evidence["g1"]
    controls = g1["independentVisualControls"]
    assert controls["status"] == "static_orientation_supported"
    assert controls["maxErrorPixels"] < 5.12
    anchors = [record for record in g1["records"]
               if record["status"] == "independent_historical_visual_control_supported"]
    assert len(anchors) == 5
    assert all(0 <= row["u"] <= 1 and 0 <= row["v"] <= 1 for row in anchors)
    return {
        "schema": "aphidex-g1-map-reference-anchors-v1",
        "sourceSnapshot": g1["snapshot"],
        "status": "static_visual_reference_only",
        "maxErrorPixelsOn512Texture": round(controls["maxErrorPixels"], 3),
        "runtimeAvailability": "unknown",
        "anchors": [{"id": row["id"], "u": row["u"], "v": row["v"],
                     "status": "independent_historical_visual_control_supported"}
                    for row in anchors],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("private_map_evidence", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    result = build(args.private_map_evidence)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n",
                           encoding="utf-8")
    print(json.dumps({"static_reference_anchors": len(result["anchors"])}))


if __name__ == "__main__":
    main()
