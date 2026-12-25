#!/usr/bin/env python3
"""Valida la correspondencia del catálogo editorial G2 con evidencia V2 privada."""

import argparse
import hashlib
import json
from collections import Counter
from pathlib import Path


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def validate(app_root, handoff_path, g1_glossary_path):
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
    app_map = read_json(app_root / "assets/data/g2/map.json")
    map_ids = {marker["id"] for marker in app_map["markers"]}
    assert len(app_map["markers"]) == len(map_ids) == map_plan["summary"]["appMarkers"]
    assert all(0 <= marker["u"] <= 1 and 0 <= marker["v"] <= 1
               for marker in app_map["markers"])
    for group in ("updates", "candidateSplits", "historicalNotLocated"):
        assert {entry["id"] for entry in map_plan[group]} <= map_ids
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
    missing_native = {entry["technicalId"] for entry in app_creatures
                      if entry["publicId"] in unmatched_creatures}
    assert missing_native == {"CrowDummy", "SnakeDummy", "TermiteQueen",
                              "PotatoBug_Buggy"}
    assert missing_native - {"PotatoBug_Buggy"} <= set(evidence["bestiaryIdentityGaps"])
    assert "PotatoBug_Buggy" in evidence["buggies"]
    g1_name = "g1-evidence-profile-bound.json"
    g1_path = handoff_path.parent / g1_name
    assert hashlib.sha256(g1_path.read_bytes()).hexdigest() == artifacts[g1_name]["sha256"]
    g1 = read_json(g1_path)
    assert g1["snapshot"]["id"] == handoff["sources"]["g1"]
    app_g1 = read_json(app_root / "assets/data/enemies_g1.json")
    assert len(app_g1) == 80 and len({entry["id"] for entry in app_g1}) == 80
    assert len(g1["creatures"]) == 69
    glossary = read_json(g1_glossary_path)
    assert glossary["summary"]["snapshot"] == handoff["sources"]["g1"]
    supported = [link for link in glossary["app_cross_snapshot_anchor_links"]
                 if link["status"] == "supported_anchor"]
    app_g1_ids = {entry["id"] for entry in app_g1}
    assert len(supported) == 64
    assert len({link["app_id"] for link in supported}) == len(supported)
    assert len({link["source_id"] for link in supported}) == len(supported)
    assert all(link["app_id"] in app_g1_ids and link["source_id"] in g1["creatures"]
               for link in supported)
    ladybird = next(link for link in glossary["app_cross_snapshot_anchor_links"]
                    if link["source_id"] == "LadybugUpperyard")
    assert ladybird["status"] == "requires_review"
    assert ladybird["source_en-US"] == "Ladybird"
    assert ladybird["app_id"] == "g1_ladybug"
    assert "g1_ladybird" in app_g1_ids
    public_links = read_json(app_root / "assets/data/g1_v2_identity_links.json")
    assert public_links["sourceSnapshot"] == handoff["sources"]["g1"]
    assert len(public_links["links"]) == 80
    assert {entry["appId"] for entry in public_links["links"]} == app_g1_ids
    expected = {link["app_id"]: link["source_id"] for link in supported}
    for entry in public_links["links"]:
        app_id = entry["appId"]
        assert entry["nativeId"] == expected.get(app_id)
        assert entry["status"] == ("verified_source_anchor" if app_id in expected
                                   else "review_required" if app_id in
                                   {link["app_id"] for link in glossary["app_cross_snapshot_anchor_links"]
                                    if link["status"] == "requires_review"}
                                   else "unlinked")
    return {"matched_equipment_ids": len(seen), "source_equipment_rows": len(rows),
            "domains": dict(sorted(categories.items())), "map_updates_held": len(map_plan["updates"]),
            "map_splits_held": len(map_plan["candidateSplits"]),
            "historical_markers_held": len(map_plan["historicalNotLocated"]),
            "new_static_candidates_held": len(map_plan["newStaticCandidates"]),
            "existing_map_markers_preserved": len(map_ids),
            "g1_editorial_entries_preserved": len(app_g1),
            "g1_native_profiles_available": len(g1["creatures"]),
            "g1_supported_cross_snapshot_anchors": len(supported),
            "g1_unlinked_editorial_ids": len(app_g1) - len(supported),
            "matched_creatures": len(matched_creatures),
            "unmatched_creatures": sorted(unmatched_creatures),
            "creatures_without_native_id": sorted(without_native_id)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_root", type=Path)
    parser.add_argument("handoff", type=Path)
    parser.add_argument("g1_glossary", type=Path)
    args = parser.parse_args()
    print(json.dumps(validate(args.app_root, args.handoff, args.g1_glossary), sort_keys=True))


if __name__ == "__main__":
    main()
