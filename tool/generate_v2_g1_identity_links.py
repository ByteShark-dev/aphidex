#!/usr/bin/env python3
"""Genera vínculos G1 verificados sin copiar textos ni recursos del juego."""

import argparse
import hashlib
import json
from pathlib import Path


EVIDENCE_SHA256 = "611aab94b654717694aaea48baa4f55e0de155fe979f8b62adb16c82981b4208"


def build(app_catalog, glossary, card_evidence):
    app = json.loads(app_catalog.read_text(encoding="utf-8"))
    source = json.loads(glossary.read_text(encoding="utf-8"))
    snapshot = source["summary"]["snapshot"]
    assert source["summary"]["game"] == "g1"
    supported = {}
    assert hashlib.sha256(card_evidence.read_bytes()).hexdigest() == EVIDENCE_SHA256
    cards = json.loads(card_evidence.read_text(encoding="utf-8"))
    assert cards["snapshot"] == snapshot
    records = {row["appId"]: row for row in cards["records"]}
    assert len(records) == 80
    for link in source["app_cross_snapshot_anchor_links"]:
        app_id = link["app_id"]
        if link["status"] == "supported_anchor":
            assert link["prior_crosswalk_status"] == "verified"
            assert app_id not in supported
            supported[app_id] = link["source_id"]
    assert len(app) == 80 and len(supported) == 64
    assert len({item["id"] for item in app}) == len(app)
    assert set(supported) <= {item["id"] for item in app}
    links = []
    for item in app:
        app_id = item["id"]
        card = records[app_id]
        native_id = card["nativeId"]
        if app_id in supported:
            assert native_id == supported[app_id]
            status = "verified_source_anchor"
        elif card["status"] == "editorial_mechanic_or_event_no_bestiary_card":
            assert native_id is None
            status = "editorial_no_native_card"
        else:
            assert card["status"] == "best_card_match_supported"
            status = ("verified_card_identity_no_combat_profile"
                      if card["nativeBestiaryKind"] == "gold_only_no_combat_profile_inferred"
                      else "verified_native_card")
        links.append({"appId": app_id, "nativeId": native_id, "status": status})
    assert len({row["nativeId"] for row in links if row["nativeId"]}) == 74
    return {"schema": "aphidex-g1-v2-identity-links-v1", "sourceSnapshot": snapshot,
            "links": links}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_catalog", type=Path)
    parser.add_argument("private_glossary", type=Path)
    parser.add_argument("private_card_evidence", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    result = build(args.app_catalog, args.private_glossary, args.private_card_evidence)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n",
                           encoding="utf-8")
    print({key: sum(row["status"] == key for row in result["links"])
           for key in ("verified_source_anchor", "verified_native_card",
                       "verified_card_identity_no_combat_profile",
                       "editorial_no_native_card")})


if __name__ == "__main__":
    main()
