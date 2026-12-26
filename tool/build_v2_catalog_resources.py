#!/usr/bin/env python3
"""Prepara recursos G1/G2 comprobados y catálogo G1 candidato por ID nativo."""

import argparse
import hashlib
import json
import struct
import tarfile
from pathlib import Path

ICON_EVIDENCE_SHA = "98eb7a5b5addddf5b0bee5e9c635fcb00e9de0cf0e3d50dbd3ae61daee3fbd0b"
CATALOG_EVIDENCE_SHA = "ed99d745265519bcc73ff66f8a667b65042aee2ddb2342e2f67f8cdfb5b3155a"
MAP_EVIDENCE_SHA = "0ed7b659f79ab22e9dec3b6eba96042e20c9d0a9a5a662fc1ffc70889d7cb8c2"


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def require_sha(path, expected):
    assert hashlib.sha256(path.read_bytes()).hexdigest() == expected, path


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n",
                    encoding="utf-8")


def icon_bytes(archive_root, record, handles):
    archive_path = archive_root / record["archive"]
    assert archive_path.is_file()
    if archive_path not in handles:
        handles[archive_path] = tarfile.open(archive_path, "r:gz")
    member = handles[archive_path].getmember(record["member"])
    assert member.isfile()
    stream = handles[archive_path].extractfile(member)
    assert stream is not None
    data = stream.read()
    assert hashlib.sha256(data).hexdigest() == record["sha256"]
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    width, height = struct.unpack(">II", data[16:24])
    assert [width, height] == record["dimensions"]
    return data


def native_names(glossary, selected_ids):
    names = {}
    for term in glossary["source_terms"]:
        if not term["field_path"].endswith(".LocalizedDisplayName"):
            continue
        row_id = term["source_row"]
        if row_id not in selected_ids:
            continue
        value = {"en": term["en-US"], "es": term["es-MX"], "pt-BR": term["pt-BR"]}
        if row_id in names:
            assert names[row_id] == value, row_id
        else:
            names[row_id] = value
    assert selected_ids <= names.keys()
    return names


def build(archive_root, handoff_root, glossary_path, g2_glossary_path,
          output_root, app_root):
    icon_path = handoff_root / "onix-catalog-icon-evidence-v2-20261225.json"
    catalog_path = handoff_root / "onix-catalog-corroboration-20261225.json"
    map_path = handoff_root / "onix-unique-item-map-evidence-20261225.json"
    require_sha(icon_path, ICON_EVIDENCE_SHA)
    require_sha(catalog_path, CATALOG_EVIDENCE_SHA)
    require_sha(map_path, MAP_EVIDENCE_SHA)
    icons = read(icon_path)["games"]
    corroboration = read(catalog_path)["games"]
    map_evidence = read(map_path)
    glossary = read(glossary_path)
    g2_glossary = read(g2_glossary_path)
    app_g2_ids = {row["id"] for row in read(app_root / "assets/data/g2/equipment.json")["items"]}
    g1_ids = {row["nativeId"] for row in corroboration["g1"]["records"]}
    g1_ids |= {row["itemId"] for row in map_evidence["g1"]["records"]}
    assert len(g1_ids) == 260
    g2_new_ids = {row["nativeId"] for row in corroboration["g2"]["records"]
                  if row["nativeId"].split(":")[-1] not in app_g2_ids}
    assert len(g2_new_ids) == 36
    icon_by_game = {}
    handles = {}
    for game, selected in (("g1", g1_ids), ("g2", g2_new_ids)):
        records = {row["itemId"]: row for row in icons[game]["records"]}
        missing = {row["itemId"] for row in icons[game]["missing"]}
        assert selected == (selected & records.keys()) | (selected & missing)
        assert not (selected & records.keys() & missing)
        icon_by_game[game] = {}
        for item_id in sorted(selected & records.keys()):
            record = records[item_id]
            data = icon_bytes(archive_root, record, handles)
            short_id = item_id.split(":")[-1]
            relative = f"assets/{game}/equipment/icons_v2/{short_id}.png"
            destination = output_root / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(data)
            icon_by_game[game][item_id] = {
                "path": relative, "sha256": record["sha256"],
                "status": record["status"],
                "dimensions": record["dimensions"],
            }
    for handle in handles.values():
        handle.close()
    assert len(icon_by_game["g1"]) == 257
    assert len(icon_by_game["g2"]) == 36

    selected_short_ids = {item_id.split(":")[-1] for item_id in g1_ids}
    names = native_names(glossary, selected_short_ids)

    g1_native = read(handoff_root / "g1-evidence-profile-bound.json")
    native_items = {row["id"]: row for row in g1_native["equipment"]}
    native_recipes = {row["id"]: row["record"] for row in g1_native["recipes"]}
    corroborated = {row["nativeId"]: row for row in corroboration["g1"]["records"]}
    corroborated_recipe_ids = {
        recipe_id for row in corroborated.values()
        for recipe_id in row["recipeExactCorroboratedIds"]}
    ingredient_short_ids = {
        ingredient["itemId"].split(":")[-1]
        for recipe_id in corroborated_recipe_ids
        for ingredient in native_recipes[recipe_id]["ingredients"]}
    ingredient_names = native_names(glossary, ingredient_short_ids)
    map_sites = read(app_root / "assets/data/g1_unique_item_sources_v2.json")["sites"]
    site_index = {}
    for site in map_sites:
        for source in site["sources"]:
            site_index.setdefault(source["itemId"], []).append(site["id"])
    catalog = []
    for item_id in sorted(g1_ids):
        native = native_items[item_id]
        short_id = item_id.split(":")[-1]
        assert short_id in names
        evidence = corroborated.get(item_id)
        icon = icon_by_game["g1"].get(item_id)
        recipes = []
        for recipe_id in evidence["recipeExactCorroboratedIds"] if evidence else []:
            recipe = native_recipes[recipe_id]
            assert recipe["outputItemId"] == item_id
            assert recipe["availability"] == "unknown"
            assert all(ing["itemId"] and ing["count"] > 0
                       for ing in recipe["ingredients"])
            recipes.append({
                "id": recipe_id, "outputCount": recipe["outputCount"],
                "ingredients": [{"itemId": ing["itemId"],
                                 "name": ingredient_names[ing["itemId"].split(":")[-1]],
                                 "count": ing["count"]}
                                for ing in recipe["ingredients"]],
                "unlockStatus": "unknown",
            })
        catalog.append({
            "id": short_id, "nativeId": item_id,
            "name": names[short_id], "nameStatus": "native_localization",
            "category": evidence["category"] if evidence else "map_source_candidate",
            "nativeCategories": native["categories"],
            "tier": native["fields"].get("Tier"),
            "slot": native["fields"].get("Slot"),
            "icon": icon["path"] if icon else None,
            "iconStatus": icon["status"] if icon else "unresolved_or_material_not_rendered",
            "iconSha256": icon["sha256"] if icon else None,
            "identityStatus": ("community_corroborated_native_identity" if evidence
                               else "native_map_source_identity"),
            "runtimeAvailability": "unknown",
            "recipeCandidates": recipes,
            "mapSiteIds": site_index.get(short_id, []),
        })
    assert len(catalog) == 260
    asset = {
        "schema": "aphidex-g1-v2-catalog-candidates-v1",
        "sourceSnapshot": g1_native["snapshot"]["id"],
        "runtimeAvailability": "unknown",
        "notice": "Native IDs and localized names; icon bases and static sources retain their stated limits.",
        "items": catalog,
    }
    write_json(output_root / "assets/data/g1_catalog_candidates_v2.json", asset)
    g2_native = read(handoff_root / "g2-evidence-parity-gate.json")
    g2_items = {row["id"]: row for row in g2_native["equipment"]}
    g2_recipes = {row["id"]: row["record"] for row in g2_native["recipes"]}
    g2_corrob = {row["nativeId"]: row for row in corroboration["g2"]["records"]}
    g2_names = native_names(g2_glossary, {item_id.split(":")[-1]
                                         for item_id in g2_new_ids})
    g2_candidates = []
    for item_id in sorted(g2_new_ids):
        short_id = item_id.split(":")[-1]
        native = g2_items[item_id]
        evidence = g2_corrob[item_id]
        icon = icon_by_game["g2"][item_id]
        recipes = []
        for recipe_id in evidence["recipeExactCorroboratedIds"]:
            recipe = g2_recipes[recipe_id]
            assert recipe["outputItemId"] == item_id
            assert recipe["availability"] == "unknown"
            assert all(ing["itemId"] and ing["count"] > 0
                       for ing in recipe["ingredients"])
            recipes.append({
                "id": recipe_id, "outputCount": recipe["outputCount"],
                "ingredients": [{"itemId": ing["itemId"], "count": ing["count"]}
                                for ing in recipe["ingredients"]],
                "unlockStatus": "unknown",
            })
        g2_candidates.append({
            "id": short_id, "nativeId": item_id,
            "name": g2_names[short_id], "nameStatus": "native_localization",
            "category": evidence["category"],
            "nativeCategories": native["categories"],
            "icon": icon["path"], "iconStatus": icon["status"],
            "iconSha256": icon["sha256"],
            "identityStatus": "community_corroborated_native_identity",
            "runtimeAvailability": "unknown",
            "recipeCandidates": recipes,
        })
    assert len(g2_candidates) == 36
    write_json(output_root / "assets/data/g2/catalog_candidates_v2.json", {
        "schema": "aphidex-g2-v2-catalog-candidates-v1",
        "sourceSnapshot": g2_native["snapshot"]["id"],
        "runtimeAvailability": "unknown",
        "notice": "Native IDs and localized names; ammo and item usage remain unverified.",
        "items": g2_candidates,
    })
    summary = {
        "g1_items": len(catalog),
        "g1_icons": len(icon_by_game["g1"]),
        "g1_unresolved_icons": [row["id"] for row in catalog if row["icon"] is None],
        "g1_recipes": sum(len(row["recipeCandidates"]) for row in catalog),
        "g2_new_icons": len(icon_by_game["g2"]),
        "g2_candidate_items": len(g2_candidates),
    }
    print(json.dumps(summary, sort_keys=True))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive_root", type=Path)
    parser.add_argument("handoff_root", type=Path)
    parser.add_argument("glossary", type=Path)
    parser.add_argument("g2_glossary", type=Path)
    parser.add_argument("output_root", type=Path)
    parser.add_argument("app_root", type=Path)
    args = parser.parse_args()
    build(args.archive_root, args.handoff_root, args.glossary, args.g2_glossary,
          args.output_root, args.app_root)


if __name__ == "__main__":
    main()
