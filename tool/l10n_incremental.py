#!/usr/bin/env python3
"""Aphidex translation inventory and verification; reads the repository only."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import sys
import unicodedata
import plistlib
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = 1
# Explicit editorial fields in creature details, not game mechanics or paths.
FIELDS = frozenset("""
name nameEn description behavior interactionWithPlayer interactionWithCreatures
strategy environments respawnInfo item inflicts specialTraits appearanceCondition
tell howToAvoid attackDamageSummary lesserMutationsDescription lesserMutations
recommendations combatTips label summary trigger newPatterns aggressionChange
weakpoints detail
""".split())
NOTE_PARENTS = frozenset("attacks loot advancedLootTable infusions rewardUnlocks bossPhases lootTransformations".split())
SKIP = frozenset("quality sourceProvenance presentationOverrideProvenance buggyProfile".split())
COMMON = ("equipment", "defenses", "mixr")
STRING = re.compile(r"'(?:\\.|[^'\\\n])*'")
VAR = re.compile(r"\$\{([A-Za-z_]\w*(?:\.\w+)*)\}|\$([A-Za-z_]\w*)")
ARG = re.compile(r"\s*([A-Za-z_]\w*)\s*(?:,\s*(plural|selectordinal|select)\s*,\s*)?")
PRINTF = re.compile(r"%%|%((?:[1-9][0-9]*\$)?)([@diuoxXfeEgGcs])")
MAP_COPY = re.compile(r"/\* l10n:map\.([A-Za-z0-9_]+) \*/\s*")
ANDROID_NS = "{http://schemas.android.com/apk/res/android}"
CASE = re.compile(r"\s*(=?[A-Za-z0-9_-]+)\s*\{")


def sha(text):
    return hashlib.sha256(unicodedata.normalize("NFC", text).encode()).hexdigest()


def read(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def source_manifest(root=ROOT):
    entries = {}

    def add(key, text, context, path):
        if not isinstance(text, str) or not text.strip():
            return
        if key in entries:
            raise ValueError(f"Duplicate translation key: {key}")
        entries[key] = {"source": text, "source_sha256": sha(text), "context": context, "path": path}

    path = "lib/i18n/app_localizations.dart"
    dut = (root / path).read_text(encoding="utf-8").split("_localizedValues = {", 1)[1]
    english = dut.split("    'en': {", 1)[1].split("    'ru': {", 1)[0]
    begin = list(re.finditer(r"(?m)^      '(\w+)':\s*", english))
    if not begin:
        raise ValueError("English UI dictionary was not found")
    for n, match in enumerate(begin):
        end = begin[n + 1].start() if n + 1 < len(begin) else len(english)
        row = english[match.end():end].strip()
        literals = list(STRING.finditer(row))
        if not literals or not re.fullmatch(r"[\s,}]*", STRING.sub("", row)):
            raise ValueError(f"Unsupported Dart dictionary entry {match[1]}")
        joined = "".join(_decode_dart(item[0][1:-1]) for item in literals)
        add("ui:" + match[1], joined, "UI / " + match[1], path)

    for file in sorted((root / "assets/data/creatures/en/details").glob("*.json")):
        data = read(file)
        path = file.relative_to(root).as_posix()
        if data["id"] != file.stem:
            raise ValueError(f"Creature ID does not match path: {path}")
        for keys, text in _creature_strings(data):
            locator = "/".join(map(str, keys))
            add(f"creature:{file.stem}/{locator}", text, f"{data['name']} / {locator}", path)
    for kind in COMMON:
        file = root / f"assets/data/g2/{kind}.json"
        path = file.relative_to(root).as_posix()
        for keys, node in _walk(read(file)):
            if keys[-1:] == ("name",) and isinstance(node, dict) and "en" in node:
                locator = "/".join(map(str, keys))
                add(f"g2:{kind}/{locator}", node["en"], f"{kind} / {locator}", path)
    dynamic_path = "tool/l10n/dynamic_en.json"
    for key, text in read(root / dynamic_path).items():
        add(f"dynamic:{key}", text, f"UI dynamic / {key}", dynamic_path)
    map_path = "lib/screens/map_screen.dart"
    map_source = (root / map_path).read_text(encoding="utf-8")
    for marker in MAP_COPY.finditer(map_source):
        literal = STRING.match(map_source, marker.end())
        if not literal:
            raise ValueError(f"Invalid map copy at {marker[1]}")
        add(f"map:{marker[1]}", _decode_dart(literal[0][1:-1]), f"Map / {marker[1]}", map_path)
    for key, text, path in _native_source(root):
        add(f"native:{key}", text, f"Native / {key}", path)
    return {"schema": SCHEMA, "entries": entries}


def _native_source(root):
    apple = "ios/Runner/Info.plist"
    ios = plistlib.loads((root / apple).read_bytes())
    for key, text in sorted(ios.items()):
        if key in {"CFBundleDisplayName", "CFBundleName"} or key.endswith("UsageDescription"):
            if not isinstance(text, str):
                raise ValueError(f"iOS string {key} must be text")
            if not text.startswith("$("):
                yield ("ios/" + key, text, apple)

    manifest_path = "android/app/src/main/AndroidManifest.xml"
    manifest = ElementTree.parse(root / manifest_path).getroot()
    app = manifest.find("application")
    if app is None:
        raise ValueError("Android manifest has no application")
    label = app.get(ANDROID_NS + "label", "")
    if label and not label.startswith("@"):
        yield ("android/appLabel", label, manifest_path)
    rows = set()
    default_values = root / "android/app/src/main/res/values"
    for filename in sorted(default_values.glob("*.xml")):
        resources = ElementTree.parse(filename).getroot()
        path = filename.relative_to(root).as_posix()
        for node in resources:
            short = node.get("name")
            if not short or node.get("translatable") == "false":
                continue
            if node.tag == "string":
                rows.add(short)
                yield ("android/string/" + short, "".join(node.itertext()), path)
            elif node.tag in {"plurals", "string-array"}:
                for index, item in enumerate(node.findall("item")):
                    variant = item.attrib["quantity"] if node.tag == "plurals" else str(index)
                    yield (f"android/{node.tag}/{short}/{variant}", "".join(item.itertext()), path)
    if label.startswith("@string/") and label.split("/", 1)[1] not in rows:
        raise ValueError("Android app label points at an uninventoried string")



def _decode_dart(text):
    escapes = {"n": "\n", "r": "\r", "t": "\t", "'": "'", '"': '"', "$": "$", "\\": "\\"}
    return re.sub(r"\\(u[0-9a-fA-F]{4}|.)",
                  lambda m: chr(int(m[1][1:], 16)) if m[1].startswith("u") and len(m[1]) == 5
                  else escapes.get(m[1], m[0]), text)


def _walk(node, keys=()):
    yield keys, node
    if isinstance(node, dict):
        for key, value in node.items():
            if key not in SKIP:
                yield from _walk(value, keys + (key,))
    if isinstance(node, list):
        hints = [next((f"{k}={row[k]}" for k in ("id", "publicId", "technicalId", "itemRow", "name", "item")
                       if isinstance(row.get(k), str) and row[k]), None) if isinstance(row, dict) else None
                 for row in node]
        counts = Counter(h for h in hints if h)
        occurrences = Counter()
        for n, (hint, value) in enumerate(zip(hints, node)):
            # When no stable ID exists, position is deliberately visible:
            # a reorder may require re-review, never silent approval on changed text.
            occurrences[hint] += 1
            key = ("@" + hint.replace("%", "%25").replace("/", "%2F") +
                   (f"#{occurrences[hint]}" if counts[hint] > 1 else "")) if hint else n
            yield from _walk(value, keys + (key,))


def _creature_strings(node):
    for keys, text in _walk(node):
        if not isinstance(text, str) or not keys:
            continue
        if (keys[-1] in FIELDS or keys[-2:] == ("attackDamageSummary", "en")
                or len(keys) > 1 and keys[-2] in {"environments", "inflicts", "specialTraits",
                                                "newPatterns", "weakpoints", "lesserMutations", "combatTips"}
                or keys[-1] == "notes" and NOTE_PARENTS.intersection(keys)):
            if not text.startswith(("assets/", "/Game/")):
                yield keys, text


def delta(before, after):
    previous, current = before["entries"], after["entries"]
    return {"new": sorted(current.keys() - previous.keys()),
            "changed": sorted(k for k in current.keys() & previous.keys()
                              if any(current[k][f] != previous[k][f] for f in ("source_sha256", "context", "path"))),
            "removed": sorted(previous.keys() - current.keys())}


def message_signature(text):
    """Recognize named Dart placeholders and a conservative ICU subset."""
    values = Counter()

    def sequence(i, closing=False, scope=()):
        if len(scope) > 20:
            raise ValueError("Message nesting too deep")
        while i < len(text):
            if text[i] == "}" and closing:
                return i + 1
            if text[i] == "}":
                raise ValueError("Unmatched closing brace")
            native = PRINTF.match(text, i)
            if native:
                if native[0] != "%%":
                    values[(*scope, "printf", native[1], native[2])] += 1
                i = native.end()
                continue
            variable = VAR.match(text, i)
            if variable:
                values[(*scope, "var", variable[1] or variable[2])] += 1
                i = variable.end()
                continue
            if text[i] != "{":
                i += 1
                continue
            m = ARG.match(text, i + 1)
            if not m:
                raise ValueError("Unsupported placeholder syntax")
            name, kind = m.groups()
            i = m.end()
            if not kind:
                if text[i:i + 1] != "}":
                    raise ValueError("Unclosed placeholder")
                values[(*scope, "var", name)] += 1
                i += 1
                continue
            cases = []
            while i < len(text):
                while i < len(text) and text[i].isspace():
                    i += 1
                if text[i:i + 1] == "}":
                    break
                c = CASE.match(text, i)
                if not c:
                    raise ValueError("Invalid plural/select case")
                cases.append(c[1])
                i = sequence(c.end(), True, (*scope, (kind, name, c[1])))
            if i == len(text) or "other" not in cases or len(set(cases)) != len(cases):
                raise ValueError("Plural/select needs unique cases and other")
            values[(*scope, kind, name, tuple(sorted(cases)))] += 1
            i += 1
        if closing:
            raise ValueError("Unclosed message block")
        return i

    sequence(0)
    return values


def validate_memory(manifest, memory, strict=False):
    if memory.get("schema") != SCHEMA or not re.fullmatch(r"[a-z]{2}(?:-[A-Z]{2})?", memory.get("locale", "")):
        raise ValueError("Invalid memory schema or locale")
    changes = {}
    errors = []
    for key, item in memory["entries"].items():
        current = manifest["entries"].get(key)
        status = item["status"]
        if not current:
            changes[key] = "removed"
            continue
        if status not in {"pending", "draft", "approved"}:
            errors.append(f"{key}: invalid review state")
        if (item.get("source_sha256"), item.get("context")) != (current["source_sha256"], current["context"]):
            changes[key] = "stale"
            continue
        if status in {"draft", "approved"}:
            text = item.get("translation")
            try:
                if not isinstance(text, str) or not text.strip() or "\ufffd" in text:
                    raise ValueError("empty translation or replacement character")
                if message_signature(text) != message_signature(current["source"]):
                    raise ValueError("placeholder or plural signature differs")
            except ValueError as error:
                errors.append(f"{key}: {error}")
            if status == "approved" and not item.get("reviewed_by"):
                errors.append(f"{key}: approval needs reviewer")
        if status != "approved":
            changes[key] = status
    for key in manifest["entries"].keys() - memory["entries"].keys():
        changes[key] = "missing"
    if strict and changes:
        errors.append(f"{len(changes)} pending/stale/removed rows")
    return {"states": dict(Counter(changes.values())), "review_queue": sorted(changes),
            "errors": errors}


def protect_structure(source, candidate, editable, path=()):
    """Permit only registered string edits; paths use raw JSON keys/positions."""
    if type(source) is not type(candidate):
        raise ValueError(f"{path}: schema/type changed")
    if isinstance(source, dict):
        if source.keys() != candidate.keys():
            raise ValueError(f"{path}: keys changed")
        for key, value in source.items():
            protect_structure(value, candidate[key], editable, path + (key,))
    elif isinstance(source, list):
        if len(source) != len(candidate):
            raise ValueError(f"{path}: number of entries changed")
        for index, value in enumerate(source):
            protect_structure(value, candidate[index], editable, path + (index,))
    elif source != candidate:
        if (not isinstance(source, str) or path not in editable or not candidate.strip()
                or "\ufffd" in candidate or path[-1] in {"id", "technicalId", "publicId"}
                or source.startswith(("assets/", "/Game/")) or candidate.startswith(("assets/", "/Game/"))):
            raise ValueError(f"{path}: protected data changed")
        if message_signature(source) != message_signature(candidate):
            raise ValueError(f"{path}: placeholder or plural signature differs")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    mode = cli.add_subparsers(dest="mode", required=True)
    mode.add_parser("inventory")
    mode.add_parser("coverage")
    changes = mode.add_parser("delta")
    changes.add_argument("previous", type=Path)
    validation = mode.add_parser("validate")
    validation.add_argument("memory", type=Path)
    validation.add_argument("--strict", action="store_true")
    guard = mode.add_parser("protect-json")
    guard.add_argument("source", type=Path)
    guard.add_argument("candidate", type=Path)
    guard.add_argument("editable_paths", type=Path)
    args = cli.parse_args()
    try:
        if args.mode == "protect-json":
            paths = {tuple(x) for x in read(args.editable_paths)}
            protect_structure(read(args.source), read(args.candidate), paths)
            result = {"ok": True}
        else:
            manifest = source_manifest()
            if args.mode == "coverage":
                result = {"entries": len(manifest["entries"]),
                          "areas": dict(Counter(k.split(":")[0] for k in manifest["entries"])),
                          "uncovered": ["unregistered dynamic scenarios and other screens with inline copy",
                                        "recommendation presentation overrides and embedded variant names",
                                        "resource overlays for target languages not yet implemented"]}
            elif args.mode == "inventory":
                result = manifest
            elif args.mode == "delta":
                result = delta(read(args.previous), manifest)
            else:
                result = validate_memory(manifest, read(args.memory), args.strict)
        print(json.dumps(result, ensure_ascii=False, sort_keys=True))
        return int(bool(result.get("errors")))
    except (KeyError, OSError, TypeError, ValueError) as error:
        print(str(error), file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
