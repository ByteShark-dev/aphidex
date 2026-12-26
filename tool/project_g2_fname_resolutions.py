"""Genera el suplemento normalizado desde dos evidencias privadas verificadas.

Uso: python3 tool/project_g2_fname_resolutions.py BASE RESOLUCIONES [--check]
"""
import argparse
import hashlib
import json
from pathlib import Path

from g2_fname_resolution import RESOLUTIONS
from project_g2_variant_profiles import BUILD, SHA, SNAPSHOT, ability_summary

EVIDENCE_SHA = "09be346b51343582c3231ab58c25e5aeac6c5d3ac8d4e3141c95cb9aad8ef850"
TABLE = "/Game/Blueprints/Attacks/AllAttacks"


def read_verified(path, expected):
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != expected:
        raise ValueError("SHA256 de evidencia incorrecto")
    return json.loads(raw)


def build(base, evidence):
    if (evidence["build"], evidence["snapshot"], evidence["baselineEvidenceSha256"]) != (BUILD, SNAPSHOT, SHA):
        raise ValueError("Evidencia de otro build o snapshot")
    records = []
    seen = set()
    for r in evidence["records"]:
        original, canonical, ability = r["originalRowName"], r["canonicalRowName"], r["ability"]
        if (not original.isascii() or original.casefold() != canonical.casefold()
            or original == canonical or original in seen or ability["attackId"] != original
            or r["referenceTable"] != TABLE or ability["attackTable"] != TABLE
            or ability["attackHash"] != evidence["source"]["allAttacksSha256"]):
            raise ValueError("Referencia FName no corroborada: " + original)
        seen.add(original)
        targets = []
        for group in ("encounters", "infusions"):
            for entry in base[group]:
                p = entry["profile"]
                for a in p["abilities"]:
                    if a.get("attack") is not None or a.get("attackId") != original:
                        continue
                    if (a["attackTable"] != TABLE or a["attackHash"] != ability["attackHash"]
                        or a["sourceHash"] != ability["sourceHash"]
                        or a["ability"] != ability["ability"]
                        or [TABLE, original] not in p["unresolvedReferences"]):
                        raise ValueError("Procedencia incompatible: " + original)
                    ids = [entry["variantId"]] if group == "encounters" else entry["verifiedCandidates"]
                    targets.extend([group, entry["appId"] + ":" + variant] for variant in ids)
        if not targets:
            raise ValueError("Referencia sin destino: " + original)
        attack = ability_summary({**ability, "attack": r["values"]})["attack"]
        records.append({"original": original, "canonical": canonical,
                        "rowSha256": r["rowSha256"], "attack": attack, "targets": targets})
    if len(records) != 4 or evidence["resolutionCount"] != 4:
        raise ValueError("Se esperaban cuatro referencias")
    return {"build": BUILD, "snapshot": SNAPSHOT, "baselineSha256": SHA,
            "evidenceSha256": EVIDENCE_SHA, "table": TABLE, "records": records}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("base", type=Path)
    parser.add_argument("evidence", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    data = build(read_verified(args.base, SHA), read_verified(args.evidence, EVIDENCE_SHA))
    result = json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    if args.check:
        if RESOLUTIONS.read_text() != result:
            raise SystemExit("Suplemento desactualizado")
    else:
        RESOLUTIONS.write_text(result)


if __name__ == "__main__":
    main()
