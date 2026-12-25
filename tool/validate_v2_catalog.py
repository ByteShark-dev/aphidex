#!/usr/bin/env python3
"""Valida la correspondencia del catálogo editorial G2 con evidencia V2 privada."""

import argparse
import hashlib
import json
from collections import Counter
from pathlib import Path

from generate_v2_g2_recipe_candidates import build as build_g2_recipe_candidates
from integrate_unique_item_sources import build as build_unique_item_sources
from build_g1_schematic_map import build as build_g1_schematic_map


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def validate_corroboration(path, handoff, g1, g2, app_items, source_only_recipes,
                           app_root):
    assert hashlib.sha256(path.read_bytes()).hexdigest() == (
        "ed99d745265519bcc73ff66f8a667b65042aee2ddb2342e2f67f8cdfb5b3155a")
    document = read_json(path)
    result = {}
    app_ids = {item["id"] for item in app_items}
    for game, native in (("g1", g1), ("g2", g2)):
        section = document["games"][game]
        assert section["snapshot"]["id"] == handoff["sources"][game]
        expected_hash = ("a21fdb41df09d2e4f2e12cd4295cc56b1dfbb0c7570f7bbf5cf475e7ebeb54e6"
                         if game == "g1" else
                         "c055e9897698176bac41a452503dc774b9ec194bb28caea365e46da1f71386c1")
        assert section["nativeHandoffSha256"] == expected_hash
        native_items = {row["id"]: row for row in native["equipment"]}
        native_recipes = {row["id"] for row in native["recipes"]}
        records = section["records"]
        ids = {row["nativeId"] for row in records}
        assert len(ids) == len(records) == (227 if game == "g1" else 236)
        assert len(section["review"]) == (24 if game == "g1" else 1)
        for row in records:
            assert row["nativeId"] in native_items
            assert row["status"] == "community_corroborated_native_identity"
            assert row["runtimeConfirmed"] is False and row["hasNativeIcon"] is True
            assert native_items[row["nativeId"]]["graphics"].get("Icon")
            assert set(row["recipeExactCorroboratedIds"]) <= set(row["nativeRecipeIds"])
            assert set(row["recipeExactCorroboratedIds"]) <= native_recipes
        assert sum(bool(row["recipeExactCorroboratedIds"]) for row in records) == (
            178 if game == "g1" else 200)
        result[f"{game}_corroborated_ids"] = len(records)
        if game == "g2":
            new_ids = {row["nativeId"].split(":")[-1] for row in records} - app_ids
            assert len(new_ids) == 36
            new_ammo = {item_id for item_id in new_ids if
                        "ammo_reference_candidate" in
                        native_items[f"grounded2:item:{item_id}"]["categories"]}
            assert len(new_ammo) == 35
            verified_icons = {item_id for item_id in new_ammo if
                              (app_root / "assets/g2/equipment/icons_v2" /
                               f"{item_id}.png").is_file()}
            assert len(verified_icons) == 35
            result["g2_new_ammo_with_verified_icon"] = len(verified_icons)
            recipe_ids = {row["nativeId"].split(":")[-1] for row in records
                          if row["recipeExactCorroboratedIds"]}
            assert len(source_only_recipes & recipe_ids) == 9
            result["g2_source_only_recipes_corroborated"] = 9
    return result


def validate(app_root, handoff_path, g1_glossary_path, g1_card_evidence_path,
             map_evidence_path, corroboration_path):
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
        assert (app_root / item["icon"]).is_file(), native_id
        categories[item["domain"]] += 1
    recipe_outputs = {record["record"].get("outputItemId", "").split(":")[-1]
                      for record in evidence["recipes"]
                      if record["record"].get("outputItemId")}
    app_recipe_items = {item["id"] for item in app_items
                        if item.get("acquisition", {}).get("recipes")}
    assert len(app_recipe_items) == 168
    assert app_recipe_items <= recipe_outputs
    source_only_recipe_items = sorted(recipe_outputs & seen - app_recipe_items)
    assert len(source_only_recipe_items) == 10
    assert all(record["record"]["availability"] == "unknown"
               for record in evidence["recipes"]
               if (record["record"].get("outputItemId") or "").split(":")[-1]
               in source_only_recipe_items)
    assert len(evidence["creatureLoot"]) == 152
    map_plan_name = "g2-current-map-migration-plan-v2.json"
    map_path = handoff_path.parent / map_plan_name
    assert hashlib.sha256(map_path.read_bytes()).hexdigest() == artifacts[map_plan_name]["sha256"]
    map_plan = read_json(map_path)
    assert map_plan["status"] == "candidate_only"
    assert hashlib.sha256(map_evidence_path.read_bytes()).hexdigest() == (
        "b7062e8437abea3c70320ab9715fc048c5cf003e91665f66c39987b010696bde")
    projection = read_json(map_evidence_path)
    assert projection["g1"]["snapshot"] == handoff["sources"]["g1"]
    assert projection["g2"]["snapshot"] == handoff["sources"]["g2"]
    g1_controls = projection["g1"]["independentVisualControls"]
    assert g1_controls["status"] == "static_orientation_supported"
    assert len(g1_controls["training"]) == 3 and len(g1_controls["holdout"]) == 2
    assert g1_controls["holdoutRmsePixels"] < 2
    assert g1_controls["maxErrorPixels"] < 5.12
    assert len(projection["g1"]["records"]) == 652
    assert Counter(record["status"] for record in projection["g1"]["records"]) == {
        "independent_historical_visual_control_supported": 5,
        "level_relative_static_candidate": 647}
    assert all(0 <= record["u"] <= 1 and 0 <= record["v"] <= 1
               for record in projection["g1"]["records"])
    anchor_asset = read_json(app_root / "assets/data/g1_map_reference_anchors.json")
    assert anchor_asset["sourceSnapshot"] == handoff["sources"]["g1"]
    assert anchor_asset["status"] == "static_visual_reference_only"
    assert anchor_asset["runtimeAvailability"] == "unknown"
    expected_anchors = {record["id"]: record for record in projection["g1"]["records"]
                        if record["status"] == "independent_historical_visual_control_supported"}
    assert len(anchor_asset["anchors"]) == len(expected_anchors) == 5
    for anchor in anchor_asset["anchors"]:
        source = expected_anchors[anchor["id"]]
        assert anchor["u"] == source["u"] and anchor["v"] == source["v"]
        assert anchor["status"] == source["status"]
    assert projection["g2"]["appMarkersValidated"] == 4556
    assert projection["g2"]["maxExistingNormalizedError"] == 0
    assert len(projection["g2"]["updateAndSplitProjections"]) == 62
    assert len(projection["g2"]["newCandidateProjections"]) == 198
    assert all(entry["status"] == "projection_consistent_static_candidate_not_runtime_verified"
               for group in ("updateAndSplitProjections", "newCandidateProjections")
               for entry in projection["g2"][group])
    app_map = read_json(app_root / "assets/data/g2/map.json")
    map_ids = {marker["id"] for marker in app_map["markers"]}
    assert len(app_map["markers"]) == len(map_ids) == map_plan["summary"]["appMarkers"] + 9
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
    assert len(g1["recipes"]) == 803 and len(g1["creatureLoot"]) == 69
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
    assert hashlib.sha256(g1_card_evidence_path.read_bytes()).hexdigest() == (
        "611aab94b654717694aaea48baa4f55e0de155fe979f8b62adb16c82981b4208")
    card_evidence = read_json(g1_card_evidence_path)
    assert card_evidence["snapshot"] == handoff["sources"]["g1"]
    card_records = {entry["appId"]: entry for entry in card_evidence["records"]}
    assert len(card_records) == 80
    public_links = read_json(app_root / "assets/data/g1_v2_identity_links.json")
    assert public_links["sourceSnapshot"] == handoff["sources"]["g1"]
    assert len(public_links["links"]) == 80
    assert {entry["appId"] for entry in public_links["links"]} == app_g1_ids
    expected = {link["app_id"]: link["source_id"] for link in supported}
    counts = Counter()
    for entry in public_links["links"]:
        app_id = entry["appId"]
        source = card_records[app_id]
        assert entry["nativeId"] == source["nativeId"]
        if app_id in expected:
            assert entry["nativeId"] == expected[app_id]
            assert entry["status"] == "verified_source_anchor"
        elif source["nativeId"] is None:
            assert entry["status"] == "editorial_no_native_card"
        elif source["nativeBestiaryKind"] == "gold_only_no_combat_profile_inferred":
            assert entry["status"] == "verified_card_identity_no_combat_profile"
            assert entry["nativeId"] in g1["bestiaryIdentityGaps"]
        else:
            assert entry["status"] == "verified_native_card"
            assert entry["nativeId"] in g1["creatures"]
        counts[entry["status"]] += 1
    assert counts == {"verified_source_anchor": 64, "verified_native_card": 5,
                      "verified_card_identity_no_combat_profile": 5,
                      "editorial_no_native_card": 6}
    corroborated = validate_corroboration(corroboration_path, handoff, g1,
                                           evidence, app_items,
                                           set(source_only_recipe_items), app_root)
    unique_path = handoff_path.parent / "onix-unique-item-map-evidence-20261225.json"
    icon_path = handoff_path.parent / "onix-catalog-icon-evidence-v2-20261225.json"
    assert hashlib.sha256(unique_path.read_bytes()).hexdigest() == (
        "0ed7b659f79ab22e9dec3b6eba96042e20c9d0a9a5a662fc1ffc70889d7cb8c2")
    assert hashlib.sha256(icon_path.read_bytes()).hexdigest() == (
        "98eb7a5b5addddf5b0bee5e9c635fcb00e9de0cf0e3d50dbd3ae61daee3fbd0b")
    unique = read_json(unique_path)
    assert unique["g1"]["snapshot"]["id"] == handoff["sources"]["g1"]
    assert unique["g2"]["snapshot"]["id"] == handoff["sources"]["g2"]
    expected_map, expected_equipment, expected_g1_sites, expected_coverage = build_unique_item_sources(
        app_root, unique_path)
    assert app_map == expected_map
    assert read_json(app_root / "assets/data/g2/equipment.json") == expected_equipment
    assert read_json(app_root / "assets/data/g1_unique_item_sources_v2.json") == expected_g1_sites
    assert read_json(app_root / "assets/data/unique_item_source_coverage_v2.json") == expected_coverage
    fixed_g2 = [row for row in unique["g2"]["records"]
                if row["status"] == "native_static_fixed_source"]
    assert len(fixed_g2) == 22
    assert len([row for row in fixed_g2 if row["existingMarkerId"] is None]) == 9
    assert len([row for row in unique["g2"]["records"]
                if row["status"] == "resource_or_conditional_source"]) == 494
    g1_catalog = read_json(app_root / "assets/data/g1_catalog_candidates_v2.json")
    assert g1_catalog["sourceSnapshot"] == handoff["sources"]["g1"]
    assert g1_catalog["runtimeAvailability"] == "unknown"
    catalog_items = g1_catalog["items"]
    assert len(catalog_items) == len({row["nativeId"] for row in catalog_items}) == 260
    native_g1_ids = {row["id"] for row in g1["equipment"]}
    icon_evidence = read_json(icon_path)["games"]
    g1_icons = {row["itemId"]: row for row in icon_evidence["g1"]["records"]}
    g2_icons = {row["itemId"]: row for row in icon_evidence["g2"]["records"]}
    assert len(g1_icons) == 257
    plus_path = handoff_path.parent / "onix-g1-plus-icon-base-evidence-20261225.json"
    assert hashlib.sha256(plus_path.read_bytes()).hexdigest() == (
        "a02949dcccaa1c5967d87f7b4b08a1c9b52925866dee6f218738b93b10e86cf6")
    plus = read_json(plus_path)
    assert plus["snapshot"]["id"] == handoff["sources"]["g1"]
    plus_icons = {row["itemId"]: row for row in plus["records"]}
    assert len(plus_icons) == 3
    for item in catalog_items:
        assert item["runtimeAvailability"] == "unknown"
        assert item["nativeId"] in native_g1_ids
        icon = g1_icons.get(item["nativeId"])
        if item["nativeId"] in plus_icons:
            base = plus_icons[item["nativeId"]]
            assert item["iconBadge"] == "+"
            assert item["iconStatus"] == "native_material_icon_base_verified_not_render"
            assert item["iconSha256"] == base["baseTextureSha256"]
            assert hashlib.sha256((app_root / item["icon"]).read_bytes()).hexdigest() == base["baseTextureSha256"]
            continue
        if icon is None:
            raise AssertionError(item["id"])
        assert item["iconStatus"] == icon["status"]
        assert item["iconSha256"] == icon["sha256"]
        assert hashlib.sha256((app_root / item["icon"]).read_bytes()).hexdigest() == icon["sha256"]
    assert all(row["icon"] is not None for row in catalog_items)
    schematic_evidence = handoff_path.parent / "onix-g1-native-schematic-map-evidence-20261225.json"
    schematic = build_g1_schematic_map(
        app_root, app_root / "assets/g1/native_schematic_v2.png", schematic_evidence)
    assert read_json(app_root / "assets/data/g1_map_v2.json") == schematic
    assert sum(len(row["recipeCandidates"]) for row in catalog_items) == 179
    app_g2_ids = {row["id"] for row in app_items}
    new_g2_ids = {row["nativeId"] for row in read_json(corroboration_path)["games"]["g2"]["records"]
                  if row["nativeId"].split(":")[-1] not in app_g2_ids}
    assert len(new_g2_ids) == 36
    g2_candidates = read_json(app_root / "assets/data/g2/catalog_candidates_v2.json")
    assert g2_candidates["sourceSnapshot"] == handoff["sources"]["g2"]
    assert g2_candidates["runtimeAvailability"] == "unknown"
    assert {row["nativeId"] for row in g2_candidates["items"]} == new_g2_ids
    for item_id in new_g2_ids:
        icon = g2_icons[item_id]
        file = app_root / "assets/g2/equipment/icons_v2" / (item_id.split(":")[-1] + ".png")
        assert hashlib.sha256(file.read_bytes()).hexdigest() == icon["sha256"]
        candidate = next(row for row in g2_candidates["items"] if row["nativeId"] == item_id)
        assert candidate["iconSha256"] == icon["sha256"]
        assert candidate["iconStatus"] == icon["status"]
        assert candidate["runtimeAvailability"] == "unknown"
    recipe_candidates = read_json(app_root / "assets/data/g2/recipe_candidates_v2.json")
    assert recipe_candidates == build_g2_recipe_candidates(
        app_root, evidence_path, corroboration_path)
    return {"matched_equipment_ids": len(seen), "source_equipment_rows": len(rows),
            **corroborated,
            "g2_corroborated_recipe_candidates": len(recipe_candidates["recipes"]),
            "g1_catalog_candidates": len(catalog_items),
            "g1_verified_icons": len(g1_icons),
            "g2_new_verified_icons": len(new_g2_ids),
            "g1_approximate_unique_item_sites": len(expected_g1_sites["sites"]),
            "g2_native_fixed_item_sources": len(fixed_g2),
            "g1_unique_item_coverage": len(expected_coverage["g1"]),
            "g2_unique_item_coverage": len(expected_coverage["g2"]),
            "g2_existing_recipes_with_v2_output": len(app_recipe_items),
            "g2_source_only_recipe_candidates_held": source_only_recipe_items,
            "g2_existing_icons_present": len(app_items),
            "g1_source_recipes_held": len(g1["recipes"]),
            "g1_source_loot_profiles_held": len(g1["creatureLoot"]),
            "g2_source_loot_profiles_held": len(evidence["creatureLoot"]),
            "domains": dict(sorted(categories.items())), "map_updates_held": len(map_plan["updates"]),
            "map_splits_held": len(map_plan["candidateSplits"]),
            "historical_markers_held": len(map_plan["historicalNotLocated"]),
            "new_static_candidates_held": len(map_plan["newStaticCandidates"]),
            "existing_map_markers_preserved": map_plan["summary"]["appMarkers"],
            "map_markers_total": len(map_ids),
            "g1_editorial_entries_preserved": len(app_g1),
            "g1_native_profiles_available": len(g1["creatures"]),
            "g1_supported_cross_snapshot_anchors": len(supported),
            "g1_card_identity_links": 74,
            "g1_editorial_without_native_card": 6,
            "g1_map_visual_controls": 5,
            "g1_map_level_relative_candidates_held": 647,
            "g2_static_map_candidates_held": 260,
            "matched_creatures": len(matched_creatures),
            "unmatched_creatures": sorted(unmatched_creatures),
            "creatures_without_native_id": sorted(without_native_id)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_root", type=Path)
    parser.add_argument("handoff", type=Path)
    parser.add_argument("g1_glossary", type=Path)
    parser.add_argument("g1_card_evidence", type=Path)
    parser.add_argument("map_evidence", type=Path)
    parser.add_argument("corroboration", type=Path)
    args = parser.parse_args()
    print(json.dumps(validate(args.app_root, args.handoff, args.g1_glossary,
                              args.g1_card_evidence, args.map_evidence,
                              args.corroboration), sort_keys=True))


if __name__ == "__main__":
    main()
