#!/usr/bin/env python3
"""Genera vínculos G1 verificados sin copiar textos ni recursos del juego."""

import argparse
import json
from pathlib import Path


def build(app_catalog, glossary):
    app = json.loads(app_catalog.read_text(encoding="utf-8"))
    source = json.loads(glossary.read_text(encoding="utf-8"))
    snapshot = source["summary"]["snapshot"]
    assert source["summary"]["game"] == "g1"
    supported = {}
    review = set()
    for link in source["app_cross_snapshot_anchor_links"]:
        app_id = link["app_id"]
        if link["status"] == "supported_anchor":
            assert link["prior_crosswalk_status"] == "verified"
            assert app_id not in supported
            supported[app_id] = link["source_id"]
        elif link["status"] == "requires_review":
            review.add(app_id)
    assert len(app) == 80 and len(supported) == 64
    assert len({item["id"] for item in app}) == len(app)
    assert set(supported) <= {item["id"] for item in app}
    links = []
    for item in app:
        app_id = item["id"]
        native_id = supported.get(app_id)
        status = ("verified_source_anchor" if native_id else
                  "review_required" if app_id in review else "unlinked")
        links.append({"appId": app_id, "nativeId": native_id, "status": status})
    assert len({row["nativeId"] for row in links if row["nativeId"]}) == 64
    return {"schema": "aphidex-g1-v2-identity-links-v1", "sourceSnapshot": snapshot,
            "links": links}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_catalog", type=Path)
    parser.add_argument("private_glossary", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    result = build(args.app_catalog, args.private_glossary)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n",
                           encoding="utf-8")
    print({key: sum(row["status"] == key for row in result["links"])
           for key in ("verified_source_anchor", "review_required", "unlinked")})


if __name__ == "__main__":
    main()
