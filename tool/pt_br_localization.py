#!/usr/bin/env python3
"""Prepara y valida pt-BR sin habilitar el idioma ni modificar los datos de ejecución."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import sys
import unicodedata

import l10n_incremental as l10n

ROOT = l10n.ROOT
MEMORY = ROOT / "tool/l10n/pt_br_editorial.json"
NATIVE = ROOT / "tool/l10n/pt_br_native.json"
HANDOFF_HASHES = {
    "g1_glossary_ptbr.json": "f55ebe103c3b7a1cab3201bfd37c620e1b31145744a1f72572fdd8d81cdd23a6",
    "g2_glossary_ptbr.json": "c7046c0d1da52d531b1df0cccafd9d4637ec10fcbe1872149f947d3348a6830f",
    "g1_ptbr_candidate.json": "9a6f209a3de63cc8a2b351233b0318e43840e6f3965250140e3fdc4776bbd0d7",
    "g2_ptbr_candidate.json": "c3aaea8591c51053b08f5e806b8266962da3997e5a8732a41ca4c9d9f36a2c7a",
}
SNAPSHOTS = {"g1": "d913de0a5dd25e17b6a66605", "g2": "4ebd58b853427e6a11db6077"}
V2_SNAPSHOTS = {"g1": "d913de0a5dd25e17b6a66605", "g2": "193ce52578e722d175075c5b"}
BUILDS = {"g1": "18247588", "g2": "26399478"}
INLINE = {
    "recommendation": ["lib/widgets/weapon_recommendations_section_v2.dart",
                       "lib/widgets/combat_recommendations_section.dart"],
    "equipment": ["lib/data/equipment_presentation.dart", "lib/screens/equipment_library_screen.dart"],
    "map": ["lib/screens/map_screen.dart", "lib/screens/g1_equipment_map_screen.dart"],
}
LITERAL = r"'(?:\\.|[^'\\\n])*'"
TRIPLE = re.compile(r"_t\(\s*(?:language\s*,\s*)?(" + LITERAL + r")\s*,\s*(" +
                    LITERAL + r")\s*,\s*(" + LITERAL + r")\s*,?\s*\)")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def dump(path, data):
    Path(path).write_text(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
                          encoding="utf-8")


def recipe_references():
    """Resuelve nombres de ingredientes solo por ID, conservando referencias sin nombre."""
    names, references = {}, {}
    def reference(game, identity, recipe, path):
        references.setdefault((game, identity), set()).add((recipe, path))

    for game, path in (("g1", "assets/data/g1_catalog_candidates_v2.json"),
                       ("g2", "assets/data/g2/catalog_candidates_v2.json")):
        catalog = read(ROOT / path)["items"]
        for item in catalog:
            names[(game, item["id"])] = (item["name"], path, item["nativeId"])
        for item in catalog:
            for recipe in item.get("recipeCandidates", []):
                for part in recipe.get("ingredients", []):
                    raw = part["itemId"]
                    prefix = "grounded" + game[-1] + ":item:"
                    if not raw.startswith(prefix):
                        raise ValueError(f"ID de ingrediente de otro juego: {raw}")
                    identity = raw[len(prefix):]
                    reference(game, identity, recipe["id"], path)
                    if part.get("name"):
                        candidate = (part["name"], path, raw)
                        old = names.setdefault((game, identity), candidate)
                        if old[0] != candidate[0]:
                            raise ValueError(f"Nombre de ingrediente contradictorio: {raw}")
    path = "assets/data/g2/equipment.json"
    for item in read(ROOT / path)["items"]:
        for recipe in item.get("acquisition", {}).get("recipes", []):
            for part in recipe.get("requirements", []):
                reference("g2", part["itemId"], recipe["id"], path)
    for recipe in read(ROOT / "assets/data/g2/recipe_candidates_v2.json")["recipes"]:
        for part in recipe.get("ingredients", []):
            raw = part["itemId"]
            prefix = "grounded2:item:"
            if not raw.startswith(prefix):
                raise ValueError(f"ID de ingrediente de otro juego: {raw}")
            reference("g2", raw[len(prefix):], recipe["recipeId"],
                      "assets/data/g2/recipe_candidates_v2.json")
    return names, references


def manifest():
    entries = l10n.source_manifest()["entries"]

    def add(key, source, context, path):
        row = {"source": source, "source_sha256": l10n.sha(source), "context": context, "path": path}
        if key in entries and entries[key] != row:
            raise ValueError(f"Colisión de contexto: {key}")
        entries[key] = row

    for area, paths in INLINE.items():
        for path in paths:
            text = (ROOT / path).read_text(encoding="utf-8")
            for match in TRIPLE.finditer(text):
                source = l10n._decode_dart(match[1][1:-1])
                # Las cadenas con interpolación Dart conservan sus variables.
                key = f"inline:{area}/{path}/{l10n.sha(source)[:20]}"
                add(key, source, f"{area} / {path} / {l10n.sha(source)[:20]}", path)

    for game, path in (("g1", "assets/data/g1_catalog_candidates_v2.json"),
                       ("g2", "assets/data/g2/catalog_candidates_v2.json")):
        for item in read(ROOT / path)["items"]:
            add(f"item:{game}/{item['id']}/name", item["name"]["en"],
                f"Equipment / {game} / {item['id']} / name", path)
    names, references = recipe_references()
    for (game, identity), recipes in sorted(references.items()):
        if (game, identity) in names:
            label, path, _ = names[(game, identity)]
            add(f"recipe_item:{game}/{identity}/name", label["en"],
                f"Recipe ingredient / {game} / {identity} / name", path)

    # Las recetas referencian IDs de objetos; no se traducen IDs ni cantidades.
    # Los nombres visibles se resuelven mediante item:<game>/<id>/name.
    effect_paths = ["lib/data/effect_catalog.dart", "lib/data/generated_equipment_effect_catalog.dart"]
    localized = re.compile(r"(name|description):\s*LocalizedText\((.*?)\)", re.S)
    en = re.compile(r"\ben:\s*(" + LITERAL + r")")
    for path in effect_paths:
        text = (ROOT / path).read_text(encoding="utf-8")
        for block in re.split(r"EffectCatalogEntry\(", text)[1:]:
            identity = re.search(r"\bid:\s*(" + LITERAL + r")", block)
            if not identity:
                continue
            effect_id = l10n._decode_dart(identity[1][1:-1])
            for field in localized.finditer(block):
                value = en.search(field[2])
                if value:
                    source = l10n._decode_dart(value[1][1:-1])
                    add(f"effect:{effect_id}/{field[1]}", source,
                        f"Effect / {effect_id} / {field[1]}", path)
    return {"schema": 1, "entries": entries}


def project_native(directory, current):
    """Proyecta solo nombres con ID corroborado. Nunca copia descripciones o dumps."""
    files = {}
    for name, expected in HANDOFF_HASHES.items():
        path = Path(directory) / name
        if digest(path.read_bytes()) != expected:
            raise ValueError(f"El hash del handoff cambió: {name}")
        files[name] = read(path)
    gloss = {g: files[f"{g}_glossary_ptbr.json"] for g in SNAPSHOTS}
    for game, snapshot in SNAPSHOTS.items():
        candidate = files[f"{game}_ptbr_candidate.json"]
        if (gloss[game]["summary"]["snapshot"] != snapshot
                or gloss[game]["summary"]["build"] != BUILDS[game]):
            raise ValueError(f"Snapshot inesperado: {game}")
        if (candidate["summary"]["snapshot"] != snapshot
                or candidate["summary"]["build"] != BUILDS[game]):
            raise ValueError(f"Candidato de otro snapshot: {game}")
        bundles = {r["sha256"] for r in candidate["summary"]["bundles"]["ptbr"]}
        if any(r["resource_sha256"] not in bundles for r in gloss[game]["source_terms"]):
            raise ValueError(f"Recurso fuera de los hashes pt-BR verificados: {game}")
    links = read(ROOT / "assets/data/g1_v2_identity_links.json")
    if links["sourceSnapshot"] != SNAPSHOTS["g1"]:
        raise ValueError("El cruce G1 no corresponde al snapshot")
    g2_path = ROOT / "assets/data/g2/creatures.json"
    g2 = {r["publicId"]: r["technicalId"] for r in read(g2_path)["creatures"]}
    records = {}
    review = []

    def add(key, game, native_id, label, row, status):
        source = current["entries"].get(key)
        if not source or not label or not label.get("pt-BR") or label.get("format_review_required"):
            review.append({"key": key, "nativeId": native_id, "reason": "missing_or_format_review"})
            return
        # Una identidad puede tener un nombre editorial diferente del nombre nativo.
        if source["source"].casefold() != label["en-US"].casefold():
            review.append({"key": key, "nativeId": native_id, "reason": "editorial_name_differs"})
            return
        records[key] = {
            "source_sha256": source["source_sha256"], "context": source["context"],
            "translation": label["pt-BR"], "origin": "native_label", "status": "draft",
            "native_ref": {"game": game, "snapshot": SNAPSHOTS[game], "nativeId": native_id,
                           "row": row, "table": label["table_key"], "stringId": label["string_id"],
                           "resourceSha256": label["resource_sha256"], "identityStatus": status},
        }

    for link in links["links"]:
        identity, native = link["appId"], link.get("nativeId")
        key = f"creature:{identity}/name"
        if link["status"] not in {"verified_source_anchor", "verified_native_card",
                                  "verified_card_identity_no_combat_profile"} or not native:
            review.append({"key": key, "nativeId": native, "reason": "editorial_no_native_id"})
            continue
        row = gloss["g1"]["creature_names_by_technical_id"].get(native)
        if not row:
            review.append({"key": key, "nativeId": native, "reason": "native_name_absent"})
            continue
        add(key, "g1", native, row["LocalizedDisplayName"], row["source_item_row"], link["status"])

    for link in gloss["g2"]["app_native_id_links"]:
        identity, native = link["app_id"], link["source_id"]
        key = f"creature:{identity}/name"
        row = gloss["g2"]["creature_names_by_technical_id"].get(native)
        if g2.get(identity) != native or not link["exact_en_control"] or not row:
            review.append({"key": key, "nativeId": native, "reason": "identity_not_corroborated"})
            continue
        add(key, "g2", native, row["LocalizedDisplayName"], row["source_item_row"], "v2_technical_id")

    # Los candidatos V2 ya contienen nombres oficiales por ID de objeto.
    # Se conserva la condición de candidato y no se infieren recetas ni disponibilidad.
    for game, path in (("g1", "assets/data/g1_catalog_candidates_v2.json"),
                       ("g2", "assets/data/g2/catalog_candidates_v2.json")):
        catalog = read(ROOT / path)
        if catalog["sourceSnapshot"] != V2_SNAPSHOTS[game]:
            raise ValueError(f"Snapshot de catálogo inesperado: {game}")
        for item in catalog["items"]:
            key = f"item:{game}/{item['id']}/name"
            source = current["entries"][key]
            value = item["name"].get("pt-BR")
            if item.get("nameStatus") != "native_localization" or not value:
                review.append({"key": key, "nativeId": item["nativeId"], "reason": "native_name_absent"})
                continue
            records[key] = {
                "source_sha256": source["source_sha256"], "context": source["context"],
                "translation": value, "origin": "native_label", "status": "draft",
                "native_ref": {"game": game, "snapshot": SNAPSHOTS[game],
                               "nativeId": item["nativeId"], "identityStatus": item["identityStatus"],
                               "catalog": path},
            }
    # El catálogo de equipo anterior conserva los mismos IDs técnicos en algunas
    # entradas. Solo se reutiliza la etiqueta si también coincide el nombre fuente.
    for key, source in current["entries"].items():
        match = re.fullmatch(r"g2:equipment/items/(?:@id=)?([A-Za-z0-9_]+)/name", key)
        if not match:
            continue
        item_key = f"item:g2/{match[1]}/name"
        candidate = records.get(item_key)
        if candidate and current["entries"][item_key]["source"] == source["source"]:
            records[key] = {**candidate, "source_sha256": source["source_sha256"],
                            "context": source["context"]}
    names, references = recipe_references()
    for game, identity in references:
        if (game, identity) not in names:
            continue
        label, path, native_id = names[(game, identity)]
        key = f"recipe_item:{game}/{identity}/name"
        source = current["entries"][key]
        if label.get("pt-BR"):
            records[key] = {
                "source_sha256": source["source_sha256"], "context": source["context"],
                "translation": label["pt-BR"], "origin": "native_label", "status": "draft",
                "native_ref": {"game": game, "snapshot": V2_SNAPSHOTS[game],
                               "nativeId": native_id, "catalog": path,
                               "identityStatus": "v2_recipe_item_id"},
            }
    # Los alias técnicos existentes enlazan efectos generados con filas nativas.
    # Un efecto compartido solo recibe etiqueta nativa si ambos juegos coinciden.
    aliases_text = (ROOT / "lib/data/generated_equipment_effect_catalog.dart").read_text()
    alias_block = aliases_text.split("const extractorTechnicalEffectIdAliases", 1)[1].split("};", 1)[0]
    aliases = dict(re.findall(r"'([A-Za-z0-9_]+)'\s*:\s*'([a-z0-9_]+)'", alias_block))
    candidates = {}
    for game in ("g1", "g2"):
        for term in gloss[game]["source_terms"]:
            if (term["table_key"] != "game/statuseffects"
                    or not term["field_path"].endswith(".DisplayName")
                    or term.get("format_review_required")):
                continue
            effect = aliases.get(term["source_row"])
            key = f"effect:{effect}/name"
            if not effect or key not in current["entries"]:
                continue
            if current["entries"][key]["source"].casefold() != term["en-US"].casefold():
                continue
            candidates.setdefault(key, {}).setdefault(game, {})[
                (term["pt-BR"], term["source_row"], term["string_id"])] = term
    for key, games in candidates.items():
        if set(games) != {"g1", "g2"} or any(len(rows) != 1 for rows in games.values()):
            continue
        terms = [next(iter(games[game].values())) for game in ("g1", "g2")]
        if terms[0]["pt-BR"] != terms[1]["pt-BR"]:
            continue
        source = current["entries"][key]
        records[key] = {
            "source_sha256": source["source_sha256"], "context": source["context"],
            "translation": terms[0]["pt-BR"], "origin": "native_label", "status": "draft",
            "native_ref": {"identityStatus": "technical_alias_both_games",
                           "sources": [{"game": game, "snapshot": SNAPSHOTS[game],
                                        "row": term["source_row"], "table": term["table_key"],
                                        "stringId": term["string_id"],
                                        "resourceSha256": term["resource_sha256"]}
                                       for game, term in zip(("g1", "g2"), terms)]},
        }
    return {"schema": 1, "locale": "pt-BR", "handoffSha256": HANDOFF_HASHES,
            "builds": BUILDS, "v2Snapshots": V2_SNAPSHOTS,
            "entries": records, "review": review}


def combined(current):
    editorial, native = read(MEMORY), read(NATIVE)
    if editorial["entries"].keys() & native["entries"].keys():
        raise ValueError("Una clave aparece en las dos memorias")
    return {"schema": 1, "locale": "pt-BR",
            "entries": {**editorial["entries"], **native["entries"]}}


def pt_br_integer_plural(count):
    """Categorías cardinales de pt-BR para contadores enteros de la app."""
    if type(count) is not int:
        raise ValueError("El contador debe ser entero")
    count = abs(count)
    if count in (0, 1):
        return "one"
    return "many" if count % 1_000_000 == 0 else "other"


def validate_texts(current, memory):
    for key, row in memory["entries"].items():
        if key not in current["entries"] or row.get("status") == "pending":
            continue
        source = current["entries"][key]["source"]
        texts = [row.get("translation", "")]
        forms = row.get("pluralForms")
        if forms is not None:
            if not {"one", "other"} <= forms.keys() or forms.keys() - {"one", "many", "other"}:
                raise ValueError(f"{key}: formas plurales de pt-BR inválidas")
            texts.extend(forms.values())
        for text in texts:
            if (not isinstance(text, str) or not text.strip() or "\ufffd" in text
                    or unicodedata.normalize("NFC", text) != text
                    or any(ord(c) < 32 and c not in "\n\t" for c in text)):
                raise ValueError(f"{key}: Unicode inválido")
            if l10n.message_signature(source) != l10n.message_signature(text):
                raise ValueError(f"{key}: firma de mensaje distinta")
            tags = lambda value: sorted(re.findall(r"</?[^<>]+>", value))
            if tags(source) != tags(text):
                raise ValueError(f"{key}: etiquetas distintas")


def validate_native_sources(memory):
    """Detecta cambios en los nombres V2 aunque el texto inglés no cambie."""
    links = read(ROOT / "assets/data/g1_v2_identity_links.json")
    if links["sourceSnapshot"] != V2_SNAPSHOTS["g1"]:
        raise ValueError("Snapshot de identidad G1 cambiado")
    g1 = {r["appId"]: r["nativeId"] for r in links["links"]}
    g2 = {r["publicId"]: r["technicalId"] for r in
          read(ROOT / "assets/data/g2/creatures.json")["creatures"]}
    catalogs = {}
    for game, path in (("g1", "assets/data/g1_catalog_candidates_v2.json"),
                       ("g2", "assets/data/g2/catalog_candidates_v2.json")):
        catalog = read(ROOT / path)
        if catalog["sourceSnapshot"] != V2_SNAPSHOTS[game]:
            raise ValueError(f"Snapshot de catálogo cambiado: {game}")
        catalogs[game] = {r["nativeId"]: r["name"].get("pt-BR") for r in catalog["items"]}
    ingredients, _ = recipe_references()
    aliases_text = (ROOT / "lib/data/generated_equipment_effect_catalog.dart").read_text()
    aliases = dict(re.findall(r"'([A-Za-z0-9_]+)'\s*:\s*'([a-z0-9_]+)'",
                              aliases_text.split("const extractorTechnicalEffectIdAliases", 1)[1].split("};", 1)[0]))
    for key, row in memory["entries"].items():
        ref = row.get("native_ref", {})
        if row.get("origin") != "native_label":
            continue
        if key.startswith("creature:"):
            identity = key.split(":", 1)[1].split("/", 1)[0]
            if (g1 if ref["game"] == "g1" else g2).get(identity) != ref["nativeId"]:
                raise ValueError(f"Identidad nativa cambiada: {key}")
        elif key.startswith("item:"):
            if catalogs[ref["game"]].get(ref["nativeId"]) != row["translation"]:
                raise ValueError(f"Etiqueta de objeto cambiada: {key}")
        elif key.startswith("recipe_item:"):
            game, identity = key.split(":", 1)[1].split("/")[:2]
            current = ingredients.get((game, identity))
            if not current or current[0].get("pt-BR") != row["translation"]:
                raise ValueError(f"Etiqueta de ingrediente cambiada: {key}")
        elif key.startswith("effect:"):
            identity = key.split(":", 1)[1].split("/", 1)[0]
            if any(aliases.get(source["row"]) != identity for source in ref["sources"]):
                raise ValueError(f"Alias de efecto cambiado: {key}")
        elif key.startswith("g2:"):
            if catalogs[ref["game"]].get(ref["nativeId"]) != row["translation"]:
                raise ValueError(f"Etiqueta de equipo cambiada: {key}")


def pending(current, memory):
    validate_texts(current, memory)
    validate_native_sources(memory)
    report = l10n.validate_memory(current, memory)
    if report["errors"]:
        raise ValueError("\n".join(report["errors"]))
    native_review = {r["key"]: r["reason"] for r in read(NATIVE)["review"]}
    for key in report["review_queue"]:
        source = current["entries"].get(key)
        if source:
            row = memory["entries"].get(key, {})
            state = row.get("status", "missing")
            if row and (row.get("source_sha256"), row.get("context")) != (
                    source["source_sha256"], source["context"]):
                state = "stale"
            row = {"key": key, "path": source["path"], "context": source["context"],
                   "source_sha256": source["source_sha256"],
                   "state": state, "origin": row.get("origin", "editorial")}
            if key in native_review:
                row["native_review"] = native_review[key]
            yield row
    names, references = recipe_references()
    for (game, identity), recipes in sorted(references.items()):
        if (game, identity) not in names:
            for recipe, path in sorted(recipes):
                yield {"key": f"recipe:{game}/{recipe}/ingredients/{identity}/name",
                       "path": path,
                       "context": f"Recipe ingredient / {game} / {identity} / name",
                       "source_sha256": None, "state": "missing_item_label",
                       "origin": "native_reference"}


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    modes = cli.add_subparsers(dest="mode", required=True)
    native = modes.add_parser("project-native")
    native.add_argument("--handoff", required=True, type=Path)
    native.add_argument("--output", required=True, type=Path)
    inventory = modes.add_parser("inventory")
    inventory.add_argument("--output", type=Path)
    modes.add_parser("validate")
    modes.add_parser("gate")
    args = cli.parse_args()
    current = manifest()
    if args.mode == "project-native":
        dump(args.output, project_native(args.handoff, current))
        return
    memory = combined(current)
    rows = list(pending(current, memory))
    if args.mode == "inventory" and args.output:
        with args.output.open("w", encoding="utf-8") as out:
            for row in rows:
                out.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
    result = {"entries": len(current["entries"]), "memory": len(memory["entries"]),
              "pending": len(rows), "states": dict(Counter(r["state"] for r in rows)),
              "areas": dict(Counter(r["key"].split(":", 1)[0] for r in rows)),
              "enabled": False}
    if args.mode == "gate":
        result["status"] = "blocked" if rows else "runtime_review_required"
        result["runtime_checks_pending"] = [
            "native resource overlays", "runtime plural branches",
            "unregistered dynamic and inline copy", "index/detail locale parity",
        ]
    print(json.dumps(result, ensure_ascii=False, sort_keys=True))
    return 1 if args.mode == "gate" else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, TypeError) as error:
        sys.exit(str(error))
