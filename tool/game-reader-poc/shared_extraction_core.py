"""Shared deterministic primitives for Maine/Augusta structure analysis."""
from __future__ import annotations

import hashlib
import json
import re
from difflib import SequenceMatcher
from typing import Any

_GAME_REF = re.compile(r"/Game/[A-Za-z0-9_./-]+")
_NON_ALNUM = re.compile(r"[^a-z0-9]+")


def canonical_json(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def digest_json(value: Any) -> str:
    return hashlib.sha256(canonical_json(value).encode("utf-8")).hexdigest()


def value_shape(value: Any, depth: int = 0) -> dict[str, Any]:
    """Describe JSON structure without retaining scalar values."""
    if isinstance(value, dict):
        keys = sorted(str(key) for key in value)
        if depth < 3:
            return {"type": "object", "fields": {str(key): value_shape(value[key], depth + 1) for key in keys[:80]}, "truncated": len(keys) > 80}
        return {"type": "object", "keys": keys[:80], "truncated": len(keys) > 80}
    if isinstance(value, list):
        kinds = sorted({type(item).__name__ for item in value})
        first_shape = value_shape(value[0], depth + 1) if value and depth < 2 else None
        return {"type": "array", "count": len(value), "item_types": kinds, "sample_shape": first_shape}
    if value is None:
        return {"type": "null"}
    return {"type": type(value).__name__}


def reference_packages(value: Any) -> set[str]:
    refs: set[str] = set()

    def visit(item: Any) -> None:
        if isinstance(item, dict):
            for child in item.values():
                visit(child)
        elif isinstance(item, (list, tuple)):
            for child in item:
                visit(child)
        elif isinstance(item, str):
            for match in _GAME_REF.findall(item):
                path = match.split(".", 1)[0].rstrip(".")
                if path and not path.casefold().startswith("/game/transient"):
                    refs.add(path)

    visit(value)
    return refs


def property_shapes(export: dict[str, Any]) -> dict[str, dict[str, Any]]:
    props = export.get("Properties")
    if not isinstance(props, dict):
        return {}
    return {str(name): value_shape(value) for name, value in sorted(props.items(), key=lambda pair: str(pair[0]).casefold())}


def row_shapes(export: dict[str, Any]) -> dict[str, dict[str, Any]]:
    rows = export.get("Rows")
    found: dict[str, dict[str, Any]] = {}
    if isinstance(rows, dict):
        items = rows.items()
    elif isinstance(rows, list):
        items = ((str(row.get("Name") or row.get("Key") or row.get("RowName") or index), row.get("Value", row))
                 for index, row in enumerate(rows) if isinstance(row, dict))
    else:
        return found
    for name, value in items:
        found[str(name)] = value_shape(value)
    return found


def normalized_name(name: str) -> str:
    return _NON_ALNUM.sub("", name.casefold())


def compare_name_sets(left: set[str], right: set[str]) -> dict[str, Any]:
    common = left & right
    left_only, right_only = left - right, right - left
    candidates: list[dict[str, Any]] = []
    used_right: set[str] = set()
    right_by_normalized: dict[str, list[str]] = {}
    for name in right_only:
        right_by_normalized.setdefault(normalized_name(name), []).append(name)
    for name in sorted(left_only, key=str.casefold):
        normalized = normalized_name(name)
        exact_aliases = [other for other in right_by_normalized.get(normalized, []) if other not in used_right]
        if len(exact_aliases) == 1:
            other = exact_aliases[0]
            candidates.append({"maine": name, "augusta": other, "match": "normalized_name_candidate"})
            used_right.add(other)
            continue
        fuzzy = sorted(((SequenceMatcher(None, normalized, normalized_name(other)).ratio(), other)
                        for other in right_only if other not in used_right), reverse=True)
        if fuzzy and fuzzy[0][0] >= 0.86 and (len(fuzzy) == 1 or fuzzy[0][0] - fuzzy[1][0] >= 0.08):
            candidates.append({"maine": name, "augusta": fuzzy[0][1], "match": "fuzzy_candidate_only", "similarity": round(fuzzy[0][0], 3)})
            used_right.add(fuzzy[0][1])
    return {
        "identical": sorted(common, key=str.casefold),
        "renamed_candidates": candidates,
        "maine_exclusive": sorted(left_only - {x["maine"] for x in candidates}, key=str.casefold),
        "augusta_exclusive": sorted(right_only - {x["augusta"] for x in candidates}, key=str.casefold),
    }


def compare_exports(maine: dict[str, Any], augusta: dict[str, Any]) -> dict[str, Any]:
    left, right = property_shapes(maine), property_shapes(augusta)
    fields = compare_name_sets(set(left), set(right))
    common = set(fields["identical"])
    type_drift = [name for name in sorted(common, key=str.casefold) if left[name] != right[name]]
    mclass, aclass = str(maine.get("Class", "unknown")), str(augusta.get("Class", "unknown"))
    msuper = maine.get("Super") or maine.get("SuperStruct")
    asuper = augusta.get("Super") or augusta.get("SuperStruct")
    superclass_equal = canonical_json(msuper) == canonical_json(asuper)
    if not fields["maine_exclusive"] and not fields["augusta_exclusive"] and not fields["renamed_candidates"] and not type_drift and mclass == aclass and superclass_equal:
        relation = "identical_structure"
    elif mclass == aclass and superclass_equal and len(common) >= max(1, int(min(len(left), len(right)) * 0.7)):
        relation = "equivalent_with_differences"
    else:
        relation = "partially_compatible"
    refs_left, refs_right = reference_packages(maine), reference_packages(augusta)
    return {
        "maine": {"name": maine.get("Name"), "class": mclass, "super": msuper, "property_shapes": left, "references": sorted(refs_left)},
        "augusta": {"name": augusta.get("Name"), "class": aclass, "super": asuper, "property_shapes": right, "references": sorted(refs_right)},
        "relation": relation,
        "properties": fields,
        "property_shape_differences": type_drift,
        "inheritance": {"identical_parent": superclass_equal, "maine_parent": msuper, "augusta_parent": asuper},
        "references": {"shared": sorted(refs_left & refs_right), "maine_exclusive": sorted(refs_left - refs_right), "augusta_exclusive": sorted(refs_right - refs_left)},
    }


def table_entity_rows(export: dict[str, Any], terms: tuple[str, ...]) -> dict[str, dict[str, Any]]:
    needle = tuple(term.casefold() for term in terms)
    return {name: shape for name, shape in row_shapes(export).items() if any(term in name.casefold() for term in needle)}


def staging_envelope(entity_id: str, technical_data: dict[str, Any], field_provenance: dict[str, Any], editorial: dict[str, Any] | None = None) -> dict[str, Any]:
    """Keep extracted facts isolated from existing Aphidex editorial state."""
    import copy

    return {
        "entityId": entity_id,
        "data": copy.deepcopy(technical_data),
        "fieldProvenance": copy.deepcopy(field_provenance),
        "editorial": copy.deepcopy(editorial) if editorial is not None else {"status": "not_loaded_not_modified"},
        "catalogWrite": "disabled",
    }
