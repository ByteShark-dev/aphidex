#!/usr/bin/env python3
"""Prepara recetas G2 corroboradas sin afirmar desbloqueo o disponibilidad."""

import argparse
import hashlib
import json
from pathlib import Path

CORROBORATION_SHA256 = "ed99d745265519bcc73ff66f8a667b65042aee2ddb2342e2f67f8cdfb5b3155a"


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def build(app_root, evidence_path, corroboration_path):
    assert hashlib.sha256(corroboration_path.read_bytes()).hexdigest() == CORROBORATION_SHA256
    source = read(evidence_path)
    corroborated = read(corroboration_path)["games"]["g2"]
    assert source["snapshot"]["id"] == corroborated["snapshot"]["id"]
    recipes = {row["id"]: row["record"] for row in source["recipes"]}
    app_items = {row["id"]: row for row in
                 read(app_root / "assets/data/g2/equipment.json")["items"]}
    candidates = []
    for row in corroborated["records"]:
        item_id = row["nativeId"].split(":")[-1]
        app_item = app_items.get(item_id)
        if not app_item or app_item["acquisition"].get("recipes"):
            continue
        for recipe_id in row["recipeExactCorroboratedIds"]:
            recipe = recipes[recipe_id]
            assert recipe["outputItemId"] == row["nativeId"]
            assert recipe["availability"] == "unknown"
            assert (app_root / app_item["icon"]).is_file()
            ingredients = []
            for ingredient in recipe["ingredients"]:
                assert ingredient["requirementType"] == "ERequirementType::Item"
                assert ingredient["itemId"] and ingredient["count"] > 0
                ingredients.append({"itemId": ingredient["itemId"],
                                    "count": ingredient["count"]})
            candidates.append({"itemId": item_id, "recipeId": recipe_id,
                               "outputCount": recipe["outputCount"],
                               "ingredients": ingredients,
                               "status": "static_recipe_corroborated_unlock_unknown"})
    assert len(candidates) == 9
    assert "SwordToenailUnique" not in {row["itemId"] for row in candidates}
    return {"schema": "aphidex-g2-v2-recipe-candidates-v1",
            "sourceSnapshot": source["snapshot"]["id"],
            "runtimeAvailability": "unknown", "recipes": candidates}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_root", type=Path)
    parser.add_argument("private_v2_evidence", type=Path)
    parser.add_argument("private_corroboration", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    result = build(args.app_root, args.private_v2_evidence, args.private_corroboration)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n",
                           encoding="utf-8")
    print(json.dumps({"candidate_recipes": len(result["recipes"])}))


if __name__ == "__main__":
    main()
