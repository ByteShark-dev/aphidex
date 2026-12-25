#!/usr/bin/env python3
"""Valida la correspondencia del catálogo editorial G2 con evidencia V2 privada."""

import argparse
import hashlib
import json
from collections import Counter
from pathlib import Path


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def validate(app_root, handoff_path):
    handoff = read_json(handoff_path)
    assert handoff["schema"] == "aphidex-extractor-v2-cutover-handoff-v1"
    artifacts = {entry["relative"]: entry for entry in handoff["artifacts"]}
    evidence_name = "g2-evidence-parity-gate.json"
    evidence_path = handoff_path.parent / evidence_name
    assert hashlib.sha256(evidence_path.read_bytes()).hexdigest() == artifacts[evidence_name]["sha256"]
    evidence = read_json(evidence_path)
    assert evidence["snapshot"]["id"] == handoff["sources"]["g2"]
    assert evidence["snapshot"]["game"] == "grounded2"
    app_items = read_json(app_root / "assets/data/g2/equipment.json")["items"]
    rows = {}
    for row in evidence["equipment"]:
        game, kind, native_id = row["id"].split(":", 2)
        assert game == "grounded2" and kind == "item"
        assert native_id not in rows
        rows[native_id] = row
    seen = set()
    categories = Counter()
    for item in app_items:
        native_id = item["technicalId"]
        assert item["id"] == native_id and native_id not in seen
        seen.add(native_id)
        assert native_id in rows, f"ID de equipo sin evidencia V2: {native_id}"
        row = rows[native_id]
        assert item.get("tier") == row["fields"].get("Tier"), native_id
        assert item.get("slot") == row["fields"].get("Slot"), native_id
        assert row["availability"]["status"] == "unknown", native_id
        categories[item["domain"]] += 1
    map_plan_name = "g2-current-map-migration-plan-v2.json"
    map_path = handoff_path.parent / map_plan_name
    assert hashlib.sha256(map_path.read_bytes()).hexdigest() == artifacts[map_plan_name]["sha256"]
    map_plan = read_json(map_path)
    assert map_plan["status"] == "candidate_only"
    app_creatures = read_json(app_root / "assets/data/g2/creatures.json")["creatures"]
    native_creatures = set(evidence["creatures"])
    matched_creatures = []
    unmatched_creatures = []
    without_native_id = []
    for creature in app_creatures:
        native_id = creature.get("technicalId")
        if not native_id:
            without_native_id.append(creature["publicId"])
        elif native_id in native_creatures:
            matched_creatures.append(creature["publicId"])
        else:
            unmatched_creatures.append(creature["publicId"])
    assert len(app_creatures) == 143
    assert len(matched_creatures) == 131
    assert len(unmatched_creatures) == 4
    assert len(without_native_id) == 8
    return {"matched_equipment_ids": len(seen), "source_equipment_rows": len(rows),
            "domains": dict(sorted(categories.items())), "map_updates_held": len(map_plan["updates"]),
            "map_splits_held": len(map_plan["candidateSplits"]),
            "historical_markers_held": len(map_plan["historicalNotLocated"]),
            "new_static_candidates_held": len(map_plan["newStaticCandidates"]),
            "matched_creatures": len(matched_creatures),
            "unmatched_creatures": sorted(unmatched_creatures),
            "creatures_without_native_id": sorted(without_native_id)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_root", type=Path)
    parser.add_argument("handoff", type=Path)
    args = parser.parse_args()
    print(json.dumps(validate(args.app_root, args.handoff), sort_keys=True))


if __name__ == "__main__":
    main()
