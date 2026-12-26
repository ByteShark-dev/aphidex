#!/usr/bin/env python3
"""Valida la memoria, las fuentes y el gate de integración de pt-BR."""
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
NATIVE_PROJECTION_SHA = "8eb133cf3536b4872dfa6215a69bbd064fd71f4562a46acbec82c615bc4faf41"
ITEM_EVIDENCE = ROOT / "tool/l10n/pt_br_item_evidence.json"
ITEM_EVIDENCE_SHA = "e71219c12ccd3a8a7e16e9b508bfac330c54146b3322dde3c84cdb4d393e2aa1"
ITEM_PROJECTION_SHA = "3da84545b5f1010a4f2621fe7e6117bc7949d42a9233a3a809c26afd1775fdb8"
FINAL_SIX_EVIDENCE = ROOT / "tool/l10n/pt_br_final_six_evidence.json"
FINAL_SIX_SHA = "c421e9effc6ade36c08d6c04678ebcba2ce8ff1086422185d760aa282def0c39"
VERIFIED_TERMS = ROOT / "tool/l10n/pt_br_verified_terms.json"
VERIFIED_TERMS_SHA = "0b5911bc5759efa6e0a4d653ee8d7d71e2d2d86ad2e4c371d9f29edf4419d46c"
ATTACK_EVIDENCE = ROOT / "tool/l10n/pt_br_attack_evidence.json"
ATTACK_EVIDENCE_SHA = "afc1b8ef948928e0e3c11a889a80c79038ada8f886c83a57614157890a146eac"
NINE_LABELS_EVIDENCE_SHA = "67878665d0cd7b593d487a04edc5eb1adbcb527303ef80ff45287206a4d1f58c"
BASE_PENDING_SHA = "fbce65467312460545b55181ec2305726fd90349e59783fd1739d8fa91b3c190"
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
    "detail": ["lib/screens/enemy_detail_screen.dart"],
    "defense": ["lib/screens/defense_detail_screen.dart"],
    "mixr": ["lib/widgets/mixr_defense_section.dart"],
    "effects": ["lib/screens/effect_codex_screen.dart"],
    "combat": ["lib/widgets/combat_information.dart"],
    "settings": ["lib/screens/settings_screen.dart"],
    "progression": ["lib/widgets/progression_sections.dart"],
    "global": ["lib/widgets/global_damage_reduction.dart"],
    "navigation": ["lib/screens/aphidex_home_shell.dart"],
}
LITERAL = r"'(?:\\.|[^'\\\n])*'"
TRIPLE = re.compile(r"\b(?:_t|_effectText|combatText|progressionText|t)\(\s*(?:language\s*,\s*)?(" + LITERAL + r")\s*,\s*(" +
                    LITERAL + r")\s*,\s*(" + LITERAL + r")\s*,?\s*\)")
PRESENTATION = re.compile(r"PtBrOverlay\.surfacePresentation\(\s*'[^']+'\s*,\s*"
                          r"(?:languageCode|l10n\.languageCode|language)\s*,\s*(" + LITERAL + r")")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def read_item_evidence():
    if digest(ITEM_EVIDENCE.read_bytes()) != ITEM_PROJECTION_SHA:
        raise ValueError("La proyección de evidencia de ingredientes cambió")
    return read(ITEM_EVIDENCE)


def read_verified_terms():
    if digest(VERIFIED_TERMS.read_bytes()) != VERIFIED_TERMS_SHA:
        raise ValueError("La proyección de términos verificados cambió")
    data = read(VERIFIED_TERMS)
    if data["evidenceSha256"] != NINE_LABELS_EVIDENCE_SHA:
        raise ValueError("Evidencia de términos incompatible")
    for row in [*data["items"].values(), *data["terms"].values()]:
        game = row["game"]
        if (row["build"] != BUILDS[game] or
                row["glossarySha256"] != HANDOFF_HASHES[f"{game}_glossary_ptbr.json"]):
            raise ValueError("Término de otro build o glosario")
    return data


def read_attack_evidence():
    if digest(ATTACK_EVIDENCE.read_bytes()) != ATTACK_EVIDENCE_SHA:
        raise ValueError("La proyección de evidencia de ataques cambió")
    return read(ATTACK_EVIDENCE)


def dump(path, data):
    Path(path).write_text(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
                          encoding="utf-8")


def recipe_references(include_evidence=True):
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
    if include_evidence and ITEM_EVIDENCE.exists():
        for identity, row in read_item_evidence()["ingredients"].items():
            key = ("g2", identity)
            if key in names or key not in references:
                raise ValueError(f"Referencia de ingrediente cambió: {identity}")
            names[key] = ({"en": row["sourceEn"], "pt-BR": row["label"]},
                          ITEM_EVIDENCE.relative_to(ROOT).as_posix(), row["nativeId"])
    return names, references


def project_item_evidence(path, current):
    """Extrae etiquetas e identidad de la evidencia autorizada, sin copiar volcados."""
    if digest(Path(path).read_bytes()) != ITEM_EVIDENCE_SHA:
        raise ValueError("Hash de evidencia de ingredientes incorrecto")
    source = read(path)
    if (source["build"], source["snapshot"], source["glossarySHA256"], source["pendingSHA256"]) != (
            BUILDS["g2"], SNAPSHOTS["g2"], HANDOFF_HASHES["g2_glossary_ptbr.json"], BASE_PENDING_SHA):
        raise ValueError("La evidencia no corresponde al checkpoint")
    names, references = recipe_references(include_evidence=False)

    def label(term):
        if term.get("format_review_required") or not term.get("pt-BR") or not term.get("en-US"):
            raise ValueError("Etiqueta nativa incompleta")
        return {"sourceEn": term["en-US"], "label": term["pt-BR"],
                "sourceRow": term["source_row"], "field": term["field_path"],
                "table": term["table_key"], "stringId": term["string_id"],
                "resourceSha256": term["resource_sha256"]}

    ingredients, legacy = {}, {}
    for row in source["ingredientItems"]:
        identity = row["id"]
        if (row["nativeId"] != f"grounded2:item:{identity}"
                or row["term"]["source_row"] != identity
                or row["term"]["field_path"] != f"Rows.{identity}.LocalizedDisplayName"
                or row["status"] != "exact_native_item_id"
                or ("g2", identity) in names):
            raise ValueError(f"Identidad de ingrediente incompatible: {identity}")
        expected = {(f"recipe:g2/{recipe}/ingredients/{identity}/name", path)
                    for recipe, path in references.get(("g2", identity), set())}
        actual = {(r["key"], r["path"]) for r in row["references"]}
        if not expected or actual != expected:
            raise ValueError(f"Referencias de ingrediente distintas: {identity}")
        ingredients[identity] = {"nativeId": row["nativeId"], **label(row["term"]),
                                 "references": row["references"]}
    for row in source["legacyItems"]:
        key = row["key"]
        app = current["entries"].get(key)
        identity = key.split("@id=")[1].split("/")[0]
        if (not app or (app["source_sha256"], app["context"], app["source"]) !=
                (row["source_sha256"], row["context"], row["appEnglish"])
                or row["nativeId"] != f"grounded2:item:{identity}"
                or row["term"]["source_row"] != identity):
            raise ValueError(f"Nombre legacy cambiado: {key}")
        legacy[key] = {"nativeId": row["nativeId"], "status": row["status"],
                       "source_sha256": row["source_sha256"], "context": row["context"],
                       **label(row["term"])}
    unresolved = {r["key"]: r["reason"] for r in source["unresolvedLegacy"]}
    if any(key not in current["entries"] for key in unresolved):
        raise ValueError("Conjuntos legacy cambiados")
    buggy = source["buggyName"]
    return {"schema": 1, "locale": "pt-BR", "build": BUILDS["g2"],
            "snapshot": SNAPSHOTS["g2"], "evidenceSha256": ITEM_EVIDENCE_SHA,
            "glossarySha256": source["glossarySHA256"], "ingredients": ingredients,
            "legacy": legacy, "unresolved": unresolved,
            "buggy": {"appId": buggy["appId"], "nativeId": buggy["buggyTechnicalId"],
                      "status": buggy["status"], **label(buggy["term"])}}


def manifest():
    entries = l10n.source_manifest()["entries"]

    def add(key, source, context, path):
        row = {"source": source, "source_sha256": l10n.sha(source), "context": context, "path": path}
        if key in entries and entries[key] != row:
            raise ValueError(f"Colisión de contexto: {key}")
        entries[key] = row

    # Textos de la pantalla de gestión de datos, fuera del diccionario UI.
    path = "lib/i18n/data_management_strings.dart"
    text = (ROOT / path).read_text(encoding="utf-8")
    english = text.split("    'en': {", 1)[1].split("    'ru': {", 1)[0]
    starts = list(re.finditer(r"(?m)^      '(\w+)':\s*", english))
    for i, match in enumerate(starts):
        end = starts[i + 1].start() if i + 1 < len(starts) else len(english)
        literals = list(l10n.STRING.finditer(english[match.end():end]))
        source = "".join(l10n._decode_dart(v[0][1:-1]) for v in literals)
        add(f"dynamic:dataManagement/{match[1]}", source,
            f"Data management / {match[1]}", path)

    for area, paths in INLINE.items():
        for path in paths:
            text = (ROOT / path).read_text(encoding="utf-8")
            for match in [*TRIPLE.finditer(text), *PRESENTATION.finditer(text)]:
                source = l10n._decode_dart(match[1][1:-1])
                # Las cadenas con interpolación Dart conservan sus variables.
                key = f"inline:{area}/{path}/{l10n.sha(source)[:20]}"
                add(key, source, f"{area} / {path} / {l10n.sha(source)[:20]}", path)

    progression_path = "assets/data/progression_v1.json"
    names = read(ROOT / progression_path)["names"]
    add("progression:grounded2:item:GasMask/name", names["grounded2:item:GasMask"]["en"],
        "Progression / grounded2:item:GasMask / name", progression_path)

    # Etiquetas de presentación del recomendador. El ID de esta proyección
    # identifica una opción del recomendador, sin afirmar identidad nativa.
    for game in ("g1", "g2"):
        path = f"assets/data/recommendations_v2/{game}/options.json"
        for option in read(ROOT / path)["weapons"]:
            source = (option.get("name") or {}).get("en") or option["id"]
            add(f"recommendation:{game}/{option['id']}/name", source,
                f"Recommendation option / {game} / {option['id']} / name", path)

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
    # Etiquetas de presentación del recomendador. El ID de esta proyección
    # identifica una opción del recomendador, sin afirmar identidad nativa.
    for game in ("g1", "g2"):
        path = f"assets/data/recommendations_v2/{game}/options.json"
        for option in read(ROOT / path)["weapons"]:
            source = (option.get("name") or {}).get("en") or option["id"]
            add(f"recommendation:{game}/{option['id']}/name", source,
                f"Recommendation option / {game} / {option['id']} / name", path)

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
    names, references = recipe_references(include_evidence=False)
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


def item_memory(current):
    evidence = read_item_evidence()
    if evidence["evidenceSha256"] != ITEM_EVIDENCE_SHA:
        raise ValueError("Procedencia de ingredientes incompatible")
    entries = {}

    def add(key, term, kind, identity, translation=None, editorial=False):
        source = current["entries"][key]
        entries[key] = {
            "source_sha256": source["source_sha256"], "context": source["context"],
            "translation": translation or term["label"],
            "origin": "editorial_draft" if editorial else "native_label", "status": "draft",
            "native_ref": {"game": "g2", "nativeId": term["nativeId"],
                           "evidenceKind": kind, "evidenceKey": identity,
                           "evidenceSha256": ITEM_EVIDENCE_SHA},
        }
        if editorial:
            entries[key]["suffixOrigin"] = "editorial"

    for identity, term in evidence["ingredients"].items():
        add(f"recipe_item:g2/{identity}/name", term, "ingredients", identity)
    for key, term in evidence["legacy"].items():
        source = current["entries"][key]
        if (source["source_sha256"], source["context"]) != (term["source_sha256"], term["context"]):
            raise ValueError(f"Contexto legacy cambiado: {key}")
        if term["status"] == "exact_native_id_and_en":
            if source["source"] != term["sourceEn"]:
                raise ValueError(f"Texto nativo distinto: {key}")
            add(key, term, "legacy", key)
    buggy = evidence["buggy"]
    add(f"creature:{buggy['appId']}/name", buggy, "buggy", "buggy",
        buggy["label"] + " (montaria)", editorial=True)
    return entries


def reuse_family(key):
    """Solo comparte textos idénticos entre campos editoriales equivalentes."""
    if not key.startswith("creature:"):
        return None
    identity, *parts = key.split("/", 1)
    if not parts:
        return None
    game = re.match(r"creature:(g[12])_", identity)
    if not game or parts[0] == "name":
        return None
    path = re.sub(r"/@[^/]+|/\d+(?=/|$)", "", "/" + parts[0])
    return game[1] + path


def editorial_reuse(current, entries):
    groups = {}
    for key, row in sorted(entries.items()):
        source = current["entries"].get(key)
        family = reuse_family(key)
        if (not family or not source or row.get("origin") != "editorial_draft"
                or row.get("native_ref") or row.get("status") not in ("draft", "approved")
                or (row.get("source_sha256"), row.get("context")) !=
                (source["source_sha256"], source["context"])):
            continue
        groups.setdefault((family, source["source_sha256"]), []).append((key, row))
    reused = {}
    for key, source in sorted(current["entries"].items()):
        if key in entries:
            continue
        candidates = groups.get((reuse_family(key), source["source_sha256"]), [])
        if not candidates or len({json.dumps([r["translation"], r.get("pluralForms")],
                                             sort_keys=True) for _, r in candidates}) != 1:
            continue
        donor, row = candidates[0]
        reused[key] = {"source_sha256": source["source_sha256"], "context": source["context"],
                       "translation": row["translation"], "origin": "editorial_reuse",
                       "status": "draft", "reuseFrom": donor}
        if "pluralForms" in row:
            reused[key]["pluralForms"] = row["pluralForms"]
        if "reviewNote" in row:
            reused[key]["reviewNote"] = row["reviewNote"]
        # Solo una revisión editorial explícita se puede reutilizar dentro de
        # la misma familia y con el mismo texto fuente. Los controles técnicos
        # y las etiquetas nativas no conceden aprobación lingüística.
        if (row.get("status") == "approved" and not row.get("reviewNote")
                and row.get("reviewBasis") == "source_context_editorial_ptbr"
                and row.get("reviewed_by")):
            reused[key].update(status="approved", reviewed_by=row["reviewed_by"],
                               reviewBasis="reviewed_source_family", reviewedFrom=donor)
    return reused


def combined(current):
    memory = read(MEMORY)
    editorial, native = memory["entries"], read(NATIVE)["entries"]
    items = item_memory(current)
    if editorial.keys() & native.keys() or (editorial.keys() | native.keys()) & items.keys():
        raise ValueError("Una clave aparece en varias memorias")
    entries = {**editorial, **native, **items}
    attacks = read_attack_evidence()
    for key, evidence in attacks["power"].items():
        row = entries.get(key, {})
        review = row.get("attackEvidence", {})
        if (current["entries"][key]["source"] != evidence["source"]
                or row.get("translation") != evidence["translation"]
                or row.get("status") != "approved"
                or review.get("sha256") != attacks["evidenceSha256"]
                or review.get("technicalId") != evidence["technicalId"]
                or review.get("classification") != "editorial"):
            raise ValueError(f"Revisión de ataque incompatible: {key}")
    for key, row in editorial.items():
        review = row.get("attackEvidence", {})
        if review and (review.get("sha256") != attacks["evidenceSha256"]
                       or (review.get("correction") and
                           (row.get("status") != "approved" or not review.get("previousSourceSha256")))):
            raise ValueError(f"Evidencia de corrección incompatible: {key}")
    if digest(FINAL_SIX_EVIDENCE.read_bytes()) != FINAL_SIX_SHA:
        raise ValueError("La evidencia final cambió")
    final = read(FINAL_SIX_EVIDENCE)
    for key, row in editorial.items():
        finding = row.get("finalSixEvidence")
        if finding and (finding["sha256"] != final["evidenceSha256"]
                        or row["status"] != "approved"
                        or finding["finding"] not in ("quick", "interaction", "fungal", "mant")):
            raise ValueError(f"Revisión final incompatible: {key}")
    verified = read_verified_terms()
    for key, label in verified["items"].items():
        row = entries.get(key)
        identity = label["sourceRow"]
        if (not row or row.get("origin") != "native_label"
                or row.get("native_ref", {}).get("nativeId") !=
                f"grounded{label['game'][-1]}:item:{identity}"
                or current["entries"][key]["source"] != label["en"]
                or row["translation"] != label["ptBR"]):
            raise ValueError(f"Etiqueta oficial incompatible: {key}")
        row["verifiedLabelEvidence"] = {
            "sha256": NINE_LABELS_EVIDENCE_SHA, "build": label["build"],
            "fieldPath": label["fieldPath"], "stringId": label["stringId"],
            "resourceSha256": label["resourceSha256"],
        }
    # La revisión lingüística no altera la etiqueta nativa ni su procedencia.
    for key, review in memory.get("nativeEditorialReviews", {}).items():
        row = entries.get(key)
        if (not row or row.get("origin") != "native_label" or not row.get("native_ref")
                or row.get("status") != "draft"
                or (row["source_sha256"], row["context"], l10n.sha(row["translation"])) !=
                (review["source_sha256"], review["context"], review["translation_sha256"])):
            raise ValueError(f"Revisión de etiqueta nativa incompatible: {key}")
        if review.get("verifiedTerm") and (
                review["verifiedTerm"] != key or key not in verified["items"]):
            raise ValueError(f"Referencia de etiqueta verificada incompatible: {key}")
        row.update(status="approved", reviewed_by=review["reviewed_by"],
                   reviewBasis="native_label_editorial_language_review")
    for key, review in memory.get("derivedEditorialReviews", {}).items():
        row = entries.get(key)
        if (not row or row.get("origin") != "editorial_draft" or row.get("status") != "draft"
                or not row.get("native_ref") or row["native_ref"]["nativeId"] != review["nativeId"]
                or (row["source_sha256"], row["context"], l10n.sha(row["translation"])) !=
                (review["source_sha256"], review["context"], review["translation_sha256"])):
            raise ValueError(f"Revisión editorial derivada incompatible: {key}")
        row.update(status="approved", reviewed_by=review["reviewed_by"],
                   reviewBasis="derived_source_context_editorial_ptbr")
    for key, note in memory.get("nativeReviewNotes", {}).items():
        row = entries.get(key)
        if (not row or row.get("origin") != "native_label" or row.get("status") != "draft"
                or (row["source_sha256"], l10n.sha(row["translation"])) !=
                (note["source_sha256"], note["translation_sha256"])):
            raise ValueError(f"Nota de etiqueta nativa incompatible: {key}")
        row["reviewNote"] = note["reason"]
    for key, row in editorial.items():
        donor_key = row.get("reusedLabelFrom")
        if donor_key:
            donor = entries.get(donor_key, {})
            if (donor.get("status") != "approved" or donor.get("translation") != row["translation"]
                    or current["entries"][donor_key]["source_sha256"] != current["entries"][key]["source_sha256"]):
                raise ValueError(f"Etiqueta reutilizada incompatible: {key}")
    return {"schema": 1, "locale": "pt-BR",
            "entries": {**entries, **editorial_reuse(current, entries)}}


def pt_br_integer_plural(count):
    """Categorías cardinales de pt-BR para contadores enteros de la app."""
    if type(count) is not int:
        raise ValueError("El contador debe ser entero")
    count = abs(count)
    if count in (0, 1):
        return "one"
    return "many" if count % 1_000_000 == 0 else "other"


def validate_texts(current, memory):
    verified = read_verified_terms()
    for key, row in memory["entries"].items():
        if key not in current["entries"] or row.get("status") == "pending":
            continue
        if row.get("termEvidence") and row["termEvidence"] not in verified["terms"]:
            raise ValueError(f"{key}: término verificado desconocido")
        source = current["entries"][key]["source"]
        if row.get("reviewNote") and row.get("status") == "approved":
            raise ValueError(f"{key}: revisión pendiente sin resolver")
        if row.get("status") == "approved":
            if not row.get("reviewed_by") or not row.get("reviewBasis"):
                raise ValueError(f"{key}: aprobación sin evidencia editorial")
            if row.get("origin") == "editorial_reuse":
                donor_key = row.get("reviewedFrom")
                donor = memory["entries"].get(donor_key, {})
                if (not donor_key or donor_key != row.get("reuseFrom")
                        or not reuse_family(key) or reuse_family(key) != reuse_family(donor_key)
                        or donor.get("status") != "approved"
                        or donor.get("source_sha256") != row.get("source_sha256")
                        or donor.get("translation") != row.get("translation")):
                    raise ValueError(f"{key}: revisión reutilizada incompatible")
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
    if digest(NATIVE.read_bytes()) != NATIVE_PROJECTION_SHA:
        raise ValueError("La proyección nativa verificada cambió")
    native_projection = read(NATIVE)["entries"]
    for key, row in memory["entries"].items():
        if row.get("origin") == "native_label" and key in native_projection:
            reference = native_projection[key]
            if (row["translation"], row.get("native_ref")) != (
                    reference["translation"], reference.get("native_ref")):
                raise ValueError(f"Etiqueta distinta de la proyección verificada: {key}")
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
    item_evidence = read_item_evidence()
    aliases_text = (ROOT / "lib/data/generated_equipment_effect_catalog.dart").read_text()
    aliases = dict(re.findall(r"'([A-Za-z0-9_]+)'\s*:\s*'([a-z0-9_]+)'",
                              aliases_text.split("const extractorTechnicalEffectIdAliases", 1)[1].split("};", 1)[0]))
    for key, row in memory["entries"].items():
        ref = row.get("native_ref", {})
        if row.get("origin") != "native_label":
            continue
        if "evidenceKey" in ref:
            term = item_evidence[ref["evidenceKind"]][ref["evidenceKey"]]
            if (ref["evidenceSha256"] != ITEM_EVIDENCE_SHA or ref["nativeId"] != term["nativeId"]
                    or row["translation"] != term["label"]):
                raise ValueError(f"Etiqueta nativa de evidencia cambiada: {key}")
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


def validate_editorial_identities(memory):
    """La evidencia de ID no convierte el nombre editorial en etiqueta nativa."""
    evidence = read_item_evidence()
    for key, row in memory["entries"].items():
        resolution = row.get("identityResolution")
        if not resolution:
            continue
        if row.get("origin") != "editorial_draft" or row.get("native_ref"):
            raise ValueError(f"Resolución editorial marcada como nativa: {key}")
        if resolution.get("evidenceSha256") != ITEM_EVIDENCE_SHA:
            raise ValueError(f"Evidencia editorial cambiada: {key}")
        status = resolution.get("status")
        if status == "exact_native_id_editorial_display":
            term = evidence["legacy"].get(key, {})
            if (term.get("status") != "exact_native_id_but_legacy_display_name_differs_review"
                    or resolution.get("nativeId") != term.get("nativeId")):
                raise ValueError(f"ID editorial incompatible: {key}")
        elif status == "editorial_no_exact_native_id":
            if key not in evidence["unresolved"] or "nativeId" in resolution:
                raise ValueError(f"Identidad editorial sin evidencia: {key}")
        else:
            raise ValueError(f"Resolución editorial desconocida: {key}")


def pending(current, memory):
    validate_texts(current, memory)
    validate_native_sources(memory)
    validate_editorial_identities(memory)
    report = l10n.validate_memory(current, memory)
    if report["errors"]:
        raise ValueError("\n".join(report["errors"]))
    native_review = {r["key"]: r["reason"] for r in read(NATIVE)["review"]}
    evidence = read_item_evidence()
    for key, term in evidence["legacy"].items():
        if term["status"] != "exact_native_id_and_en":
            native_review[key] = term["status"]
        else:
            native_review.pop(key, None)
    native_review.update(evidence["unresolved"])
    native_review[f"creature:{evidence['buggy']['appId']}/name"] = "native_base_label_editorial_suffix"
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
            if memory["entries"].get(key, {}).get("reviewNote"):
                row["reviewNote"] = memory["entries"][key]["reviewNote"]
            resolution = memory["entries"].get(key, {}).get("identityResolution")
            if resolution:
                row["identity_resolution"] = resolution["status"]
            elif key in native_review:
                row["native_review"] = native_review[key]
            if "reuseFrom" in memory["entries"].get(key, {}):
                row["reuseFrom"] = memory["entries"][key]["reuseFrom"]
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


def surface(key):
    family = reuse_family(key)
    if family:
        return family
    kind, _, path = key.partition(":")
    parts = path.split("/")
    if kind == "creature":
        return "creature/name"
    if kind in ("item", "recipe_item", "g2", "inline"):
        return "/".join([kind, parts[0]])
    return kind


def inventory_summary(rows):
    missing = [r for r in rows if r["state"] == "missing"]
    hashes = {r["source_sha256"] for r in missing if r["source_sha256"]}
    by_surface = {}
    for row in missing:
        group = by_surface.setdefault(surface(row["key"]), {"fields": 0, "hashes": set()})
        group["fields"] += 1
        if row["source_sha256"]:
            group["hashes"].add(row["source_sha256"])
    pending_surfaces = {}
    for row in rows:
        group = pending_surfaces.setdefault(surface(row["key"]), {"fields": 0, "hashes": set()})
        group["fields"] += 1
        if row["source_sha256"]:
            group["hashes"].add(row["source_sha256"])
    return {
        "missingFields": len(missing), "missingUniqueHashes": len(hashes),
        "missingBySurface": {k: {"fields": v["fields"], "uniqueHashes": len(v["hashes"])}
                             for k, v in sorted(by_surface.items())},
        "origins": dict(Counter(r["origin"] for r in rows)),
        "pendingBySurface": {k: {"fields": v["fields"], "uniqueHashes": len(v["hashes"])}
                             for k, v in sorted(pending_surfaces.items())},
        "pendingUniqueHashes": len({r["source_sha256"] for r in rows if r["source_sha256"]}),
        "identityResolutions": dict(Counter(r["identity_resolution"] for r in rows
                                            if "identity_resolution" in r)),
    }


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    modes = cli.add_subparsers(dest="mode", required=True)
    native = modes.add_parser("project-native")
    native.add_argument("--handoff", required=True, type=Path)
    native.add_argument("--output", required=True, type=Path)
    items = modes.add_parser("project-item-evidence")
    items.add_argument("--evidence", required=True, type=Path)
    items.add_argument("--output", required=True, type=Path)
    inventory = modes.add_parser("inventory")
    inventory.add_argument("--output", type=Path)
    modes.add_parser("validate")
    gate = modes.add_parser("gate")
    gate.add_argument("--flutter", type=Path, help="SDK Flutter para verificar rutas y widgets")
    args = cli.parse_args()
    current = manifest()
    if args.mode == "project-native":
        dump(args.output, project_native(args.handoff, current))
        return
    if args.mode == "project-item-evidence":
        dump(args.output, project_item_evidence(args.evidence, current))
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
    result.update(inventory_summary(rows))
    result["approvalStates"] = dict(Counter(r["status"] for r in memory["entries"].values()))
    result["nativeLabelsValidated"] = sum(r["origin"] == "native_label"
                                          for r in memory["entries"].values())
    if args.mode == "gate":
        import pt_br_integration_gate as integration
        checks = integration.static_checks()
        checks["runtime"] = bool(args.flutter and integration.runtime_checks(args.flutter))
        result["integrationChecks"] = checks
        result["enabled"] = "'pt'" in (ROOT / "lib/controllers/locale_controller.dart").read_text().split("supportedLanguageCodes = ", 1)[1].split(";", 1)[0]
        result["status"] = "ready_for_qa" if not rows and all(checks.values()) else "blocked"
        result["acceptancePending"] = ["QA tablet/web por Onix"]
    print(json.dumps(result, ensure_ascii=False, sort_keys=True))
    return int(args.mode == "gate" and result["status"] != "ready_for_qa")


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, TypeError) as error:
        sys.exit(str(error))
