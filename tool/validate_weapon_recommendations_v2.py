#!/usr/bin/env python3
"""Validate the bundled, derived recommendation samples and selector contracts."""
import collections
import json
import math
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1] / "assets/data/recommendations_v2"

for game, expected in (("g1", 74), ("g2", 58)):
    folder = ROOT / game
    options = json.loads((folder / "options.json").read_text())
    weapons = options["weapons"]
    assert len(weapons) == expected
    assert len({w["id"] for w in weapons}) == expected
    assert options["engine"] == ("V0.5.1" if game == "g1" else "V10.4")
    totals = collections.Counter()
    for path in folder.glob("*.json"):
        if path.name == "options.json":
            continue
        encounter = json.loads(path.read_text())
        medium = encounter["medium"]
        assert medium in ("surface", "underwater"), path.name
        for key, rows in encounter.items():
            if key == "medium":
                continue
            if key == "contextRequired":
                assert isinstance(rows, bool)
                continue
            ng, mode = key.split(":")
            assert mode in ("base", "maximum", "owned"), (path.name, key)
            assert game == "g1" or ng == "0", (path.name, key)
            for row in rows:
                assert len(row) in (10, 11), (path.name, key)
                index, level, tier, flavor, route, group, cases, wins, lo, hi = row[:10]
                weapon = weapons[index]
                paths = weapon["level_paths_by_ng"].get(str(min(int(ng), 4)), {})
                assert flavor in paths.get(str(level), []), (path.name, key, weapon["id"], level, flavor)
                assert tier in weapon["valid_tiers"], (path.name, weapon["id"])
                assert 0 <= route < len(weapon["routes_by_medium"].get(medium, []))
                assert group in (0, 1) and 0 <= wins <= cases and cases > 0
                if wins:
                    assert all(isinstance(v, (int, float)) and math.isfinite(v) and v >= 0 for v in (lo, hi))
                    assert lo <= hi
                else:
                    assert lo is None and hi is None
                if len(row) == 11 and row[10]:
                    rolls = row[10]
                    assert game == "g1" and int(ng) >= 4 and weapon["infused"]
                    assert len(rolls) == len(set(rolls)) == 2
                    assert all(r in options["roll_pool"] for r in rolls)
                totals["rows"] += 1
            if rows:
                totals[key] += 1
        totals["encounters"] += 1
    print(game, dict(sorted(totals.items())))
