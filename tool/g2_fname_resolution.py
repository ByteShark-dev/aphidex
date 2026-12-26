"""Aplica resoluciones FName verificadas a la proyección, sin datos crudos."""
import json
from pathlib import Path

RESOLUTIONS = Path(__file__).with_name("g2_fname_resolutions_v1.json")


def apply_resolutions(projection):
    data = json.loads(RESOLUTIONS.read_text())
    if (projection["build"], projection["snapshot"], projection["sourceSha256"]) != (
        data["build"], data["snapshot"], data["baselineSha256"]
    ):
        raise ValueError("La resolución FName no corresponde a la proyección")
    for record in data["records"]:
        for group, key in record["targets"]:
            profile = projection[group][key]
            matches = [a for a in profile["abilities"] if a["id"] == record["original"]]
            if len(matches) != 1 or matches[0]["attack"] is not None:
                raise ValueError("Referencia FName inesperada: " + key)
            matches[0]["attack"] = record["attack"]
            matches[0]["attackSource"] = {
                "original": record["original"], "canonical": record["canonical"],
                "table": data["table"], "rowSha256": record["rowSha256"],
                "evidenceSha256": data["evidenceSha256"], "match": "fname_exact",
            }
            profile["unresolvedAbilities"] -= 1
            if profile["unresolvedAbilities"] < 0:
                raise ValueError("Conteo de referencias negativo: " + key)
    return projection
