#!/usr/bin/env python3
"""Genera y verifica los recursos de presentación de pt-BR."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path

import pt_br_localization as pt


def located(node, symbolic=(), physical=()):
    """Conserva los localizadores de l10n_incremental y su posición en el JSON."""
    yield symbolic, physical, node
    if isinstance(node, dict):
        for key, value in node.items():
            if key not in pt.l10n.SKIP:
                yield from located(value, symbolic + (key,), physical + (key,))
    elif isinstance(node, list):
        hints = [next((f"{k}={v[k]}" for k in
                       ("id", "publicId", "technicalId", "itemRow", "name", "item")
                       if isinstance(v.get(k), str) and v[k]), None)
                 if isinstance(v, dict) else None for v in node]
        counts, occurrences = Counter(hints), Counter()
        for index, (hint, value) in enumerate(zip(hints, node)):
            occurrences[hint] += 1
            key = ("@" + hint.replace("%", "%25").replace("/", "%2F") +
                   (f"#{occurrences[hint]}" if counts[hint] > 1 else "")) if hint else index
            yield from located(value, symbolic + (key,), physical + (index,))


def build():
    current = pt.manifest()
    memory = pt.combined(current)
    pt.validate_texts(current, memory)
    pt.validate_native_sources(memory)
    pt.validate_editorial_identities(memory)
    if pt.l10n.validate_memory(current, memory)["errors"]:
        raise ValueError("La memoria contiene errores")
    entries = memory["entries"]
    creatures, shared = {}, {}
    for path in sorted((pt.ROOT / "assets/data/creatures/en/details").glob("*.json")):
        data = pt.read(path)
        rows = []
        for symbolic, physical, value in located(data):
            key = f"creature:{path.stem}/" + "/".join(map(str, symbolic))
            if key not in entries:
                continue
            source = current["entries"].get(key)
            if not source or not isinstance(value, str) or value != source["source"]:
                raise ValueError(f"Fuente de overlay distinta: {key}")
            rows.append({"path": list(physical), "source": value,
                         "text": entries[key]["translation"]})
        creatures[path.stem] = rows
    # Los catálogos compartidos conservan IDs y estructuras originales.
    for kind in ("equipment", "defenses", "mixr"):
        path = pt.ROOT / f"assets/data/g2/{kind}.json"
        rows = []
        for symbolic, physical, value in located(pt.read(path)):
            key = f"g2:{kind}/" + "/".join(map(str, symbolic))
            if key in entries:
                if not isinstance(value, dict) or value.get("en") != current["entries"][key]["source"]:
                    raise ValueError(f"Nombre compartido distinto: {key}")
                rows.append({"path": list(physical), "source": value["en"],
                             "text": entries[key]["translation"]})
        shared[kind] = rows
    labels = {k: r["translation"] for k, r in entries.items()
              if k.startswith(("item:", "recipe_item:", "effect:", "recommendation:"))}
    return {"schema": 1, "locale": "pt-BR", "creatures": creatures,
            "shared": shared, "labels": labels}


def dart_string(value):
    return json.dumps(value, ensure_ascii=False).replace("$", r"\$")


def progression_names(current, entries):
    names = pt.read(pt.ROOT / "assets/data/progression_v1.json")["names"]
    result = {}
    for identity, label in names.items():
        namespace, kind, item = identity.split(":")
        if namespace not in ("grounded1", "grounded2") or kind != "item":
            raise ValueError(f"Identidad de progresión desconocida: {identity}")
        game = "g" + namespace[-1]
        candidates = [f"recipe_item:{game}/{item}/name", f"item:{game}/{item}/name",
                      f"recommendation:{game}/{item}/name"]
        if game == "g2":
            candidates.append(f"g2:equipment/items/@id={item}/name")
        candidates.append(f"progression:{identity}/name")
        for key in candidates:
            if key in entries and current["entries"][key]["source"] == label["en"]:
                result[identity] = entries[key]["translation"]
                break
        else:
            raise ValueError(f"Nombre de progresión sin correspondencia exacta: {identity}")
    return result


def dart_values():
    current = pt.manifest()
    memory = pt.combined(current)["entries"]
    groups = defaultdict(dict)
    by_surface = defaultdict(set)
    templates = {}
    template_one = {}
    for key, row in memory.items():
        value = row["translation"]
        if key.startswith(("ui:", "dynamic:", "map:")):
            kind, identity = key.split(":", 1)
            groups[kind][identity] = value
        if key.startswith(("inline:", "map:")):
            source = current["entries"][key]["source"]
            by_surface[current["entries"][key]["path"] + "|" + source].add(value)
            if "$" in source:
                templates[key] = value
                if "pluralForms" in row:
                    template_one[key] = row["pluralForms"]["one"]
    # Una misma frase puede tener traducciones distintas según el contexto.
    groups["inlineBySurface"] = {source: next(iter(values)) for source, values in by_surface.items()
                                 if len(values) == 1 and "$" not in source}
    groups["progressionNames"] = progression_names(current, memory)
    groups["templates"] = templates
    groups["templateOne"] = template_one
    out = ["// GENERATED by tool/pt_br_runtime_overlay.py. Presentation resources.",
           "class PtBrPreviewValues {"]
    groups["labels"] = {k: v["translation"] for k, v in memory.items()
                        if k.startswith(("item:", "recipe_item:", "effect:", "recommendation:"))}
    for kind in ("ui", "dynamic", "map", "inlineBySurface", "templates", "templateOne", "labels", "progressionNames"):
        out.append(f"  static const {'messages' if kind == 'dynamic' else kind} = <String, String>{{")
        out.extend(f"    {dart_string(k)}: {dart_string(v)}," for k, v in sorted(groups[kind].items()))
        out.append("  };")
    out.append("}")
    return "\n".join(out) + "\n"


def native_preview():
    memory = pt.combined(pt.manifest())["entries"]
    android = {}
    ios = {}
    for key, row in memory.items():
        if key == "native:android/appLabel":
            android["app_name"] = row["translation"]
        elif key.startswith("native:android/string/"):
            android[key.rsplit("/", 1)[1]] = row["translation"]
        elif key.startswith("native:ios/"):
            ios[key.rsplit("/", 1)[1]] = row["translation"]
    from xml.etree.ElementTree import Element, SubElement, tostring
    root = Element("resources")
    for key, value in sorted(android.items()):
        SubElement(root, "string", {"name": key}).text = value
    xml = '<?xml version="1.0" encoding="utf-8"?>\n' + tostring(root, encoding="unicode") + "\n"
    strings = "".join(f"{json.dumps(k, ensure_ascii=False)} = {json.dumps(v, ensure_ascii=False)};\n"
                      for k, v in sorted(ios.items()))
    return xml, strings


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args()
    xml, strings = native_preview()
    outputs = {
        pt.ROOT / "assets/data/pt_br_preview.json": json.dumps(build(), ensure_ascii=False, separators=(",", ":"), sort_keys=True) + "\n",
        pt.ROOT / "lib/i18n/pt_br_preview_values.dart": dart_values(),
        pt.ROOT / "tool/l10n/pt_br_native_preview/strings.xml": xml,
        pt.ROOT / "tool/l10n/pt_br_native_preview/InfoPlist.strings": strings,
    }
    for path, text in outputs.items():
        if args.write:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
        elif not path.exists() or path.read_text(encoding="utf-8") != text:
            raise SystemExit(f"Overlay desactualizado: {path.relative_to(pt.ROOT)}")
    print(f"Overlays {'generados' if args.write else 'verificados'}: {len(outputs)}")


if __name__ == "__main__":
    main()
