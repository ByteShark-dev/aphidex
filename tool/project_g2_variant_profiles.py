"""Proyecta evidencia privada verificada a parámetros de consulta, sin tablas crudas.

Uso: python3 tool/project_g2_variant_profiles.py EVIDENCIA [--check]
No ejecuta ni importa el extractor. El archivo de entrada debe ser el aprobado.
"""
import argparse
import hashlib
import json
from pathlib import Path
from g2_fname_resolution import apply_resolutions

SHA = "43a99680cfb4a6791a42e7ca2140888c164e8537e4070929b0911a23cafc1362"
BUILD = "26399478"
SNAPSHOT = "4ebd58b853427e6a11db6077"
OUT = Path("assets/data/weapon_models_v2/g2_variant_profiles.json")
# Solo bits identificados en la evidencia. Los restantes se conservan sin interpretar.
BITS = {1: "general", 8: "stabbing", 32: "gas", 64: "fresh",
        128: "slashing", 512: "explosive", 1024: "shock", 2048: "salty",
        4096: "spicy", 131072: "sour", 4194304: "venom", 8388608: "water"}
PATH_TYPES = {"BP_GasDamage": "gas", "BP_PoisonDamage": "poison",
              "BP_GeneralDamage": "general", "BP_VenomDamage": "venom"}
ATTACK_TYPES = {**PATH_TYPES, "BP_StabbingDamage": "stabbing",
    "BP_SlashingDamage": "slashing", "BP_ChoppingDamage": "chopping",
    "BP_ChoppingSlashingDamage": "choppingSlashing",
    "BP_ChoppingSlashingUnblockableDamage": "choppingSlashingUnblockable",
    "BP_GeneralUnblockableDamage": "generalUnblockable",
    "BP_GeneralRangedDamage": "generalRanged", "BP_ExplosiveDamage": "explosive",
    "BP_SourDamage": "sour", "BP_SourDirectHitDamage": "sourDirectHit",
    "BP_FreshDirectHitDamage": "freshDirectHit", "BP_SizzleDamage": "sizzle",
    "BP_SizzleDirectHitDamage": "sizzleDirectHit"}


def path(ref):
    return ref["ObjectPath"].rsplit(".", 1)[0]


def status(row, origin):
    v = row["values"]
    kind = v["Type"].split("::")[-1]
    mask = v.get("DamageTypeFlags") or 0
    types = [name for bit, name in BITS.items() if mask & bit]
    rest = mask & ~sum(BITS)
    direct = v.get("DamageType")
    if isinstance(direct, dict):
        name = path(direct).split("/")[-1]
        if name in PATH_TYPES and PATH_TYPES[name] not in types:
            types.append(PATH_TYPES[name])
        elif name not in PATH_TYPES:
            rest |= 1
    tagged = any(v.get(k) for k in ("ApplicationTags", "EffectTags",
                 "DamageSourceTags", "DamageTargetTags"))
    unique = v.get("UniqueTag") or {}
    extra = v.get("ExtraData") or {}
    conditional = (tagged or unique.get("TagName", "None") != "None"
                   or v.get("ApplyType", "").split("::")[-1] != "None"
                   or extra.get("RowName", "None") != "None"
                   or v.get("DurationType", "").split("::")[-1] != "Infinite")
    return {"kind": kind, "value": v.get("Value"), "types": types,
            "unclassified": bool(rest or not types), "conditional": bool(conditional),
            "origin": origin, "duration": v.get("Duration"),
            "durationType": v.get("DurationType", "").split("::")[-1],
            "tags": {k: v.get(k, []) for k in ("ApplicationTags", "EffectTags",
                     "DamageSourceTags", "DamageTargetTags")}}


def ability_summary(a):
    config = a["ability"]
    attack = a.get("attack")
    def damage_summary(hit):
        ref = hit.get("DamageType")
        native = path(ref).split("/")[-1] if isinstance(ref, dict) else None
        return {"damage": hit.get("Damage"),
                "type": ATTACK_TYPES.get(native),
                "typeKnown": native in ATTACK_TYPES,
                "statusCount": len(hit.get("StatusEffects") or []),
                "hazardCount": len(hit.get("Hazards") or [])}
    return {"id": a["id"], "scope": a["scope"],
            "cooldown": config.get("Cooldown"),
            "cooldownTrigger": (config.get("CooldownTrigger") or "").split("::")[-1],
            "conditions": [x.split("::")[-1] for x in config.get("AbilityConditions", [])],
            "healthRatioThreshold": config.get("HealthRatioThreshold"),
            "priority": config.get("Priority"),
            "attack": None if not attack else {
                "range": attack.get("Range"), "duration": attack.get("Duration"),
                "ranged": attack.get("bRangedAttack"),
                "primary": damage_summary(attack.get("DamageData") or {}),
                "secondary": [damage_summary(h) for h in attack.get("DamageDataSecondary", [])],
            }}


def project_profile(p, extra=()):
    statuses = [status(s, "actor") for s in p["defaultStatuses"]]
    statuses.extend(status(s, origin) for origin, s in extra)
    r, m = p["reaction"], p["movement"]
    return {
        "health": p["health"],
        "reaction": {k: r[k] for k in ("MaxStunValue", "StunDuration",
            "StunCooldown", "StunDecayRate", "MaxPoise", "PoiseDecayRate",
            "bOnlyStunWhileFlying") if k in r},
        "movement": {k: m[k] for k in ("MaxWalkSpeed", "MaxSprintSpeed",
            "MaxSwimSpeed", "MaxFlySpeed", "MaxAcceleration") if k in m},
        "navigation": {k: v for k, v in (m.get("NavAgentProps") or {}).items()
                       if k in ("bCanWalk", "bCanSwim", "bCanFly")},
        "statuses": statuses,
        "abilities": [ability_summary(a) for a in p["abilities"]],
        "unresolvedAbilities": len(p["unresolvedReferences"]),
        "tokenCooldown": p["tokenCooldown"],
        "lineageVerified": not p["missingParents"] and not p["missingControllerParents"],
    }


def build(d):
    if d["build"] != BUILD or d["snapshot"] != SNAPSHOT:
        raise ValueError("Build o snapshot inesperado")
    effects = d["runtimeEffects"]
    encounters, infusions = {}, {}
    for r in d["encounters"]:
        key = r["appId"] + ":" + r["variantId"]
        if key in encounters:
            raise ValueError(key)
        profile = project_profile(r["profile"])
        catalog = r["catalogSourceStatus"]
        profile["baseModelReuseCandidate"] = (
            r["baseProfileActor"] == r["profile"]["actor"]
            and r["catalogStats"].get("health") == r["profile"]["health"]
            and not catalog["hiddenContextualModifiers"]
            and not catalog["extractionWarnings"]
            and not catalog["unresolvedAttacks"]
            and not r["profile"]["unresolvedReferences"])
        encounters[key] = profile
    for r in d["infusions"]:
        root = effects[r["runtimeContainer"]]["properties"]["RuntimeEffects"]
        roots = [path(x["RuntimeEffect"]) for x in root
                 if x["Condition"].endswith("::AlwaysValid")]
        selector = next((p for p in roots if p.endswith("/RE_OGRE_Selector_CandyType")), None)
        defaults = next(p for p in roots if "/RE_OGRE_DefaultModifiers" in p)
        for affinity in r["verifiedCandidates"]:
            native = {"fresh": "Mint", "sour": "Sour", "spicy": "Spicy"}[affinity]
            choices = (effects[selector]["properties"]["RuntimeEffects"]
                       if selector else root)
            branch = next(path(x["RuntimeEffect"]) for x in choices
                          if path(x["RuntimeEffect"]).endswith("/RE_OGRE_CandyType_" + native)
                          and x["Condition"].endswith("::AlwaysValid"))
            children = effects[branch]["properties"]["RuntimeEffects"]
            listed = next(path(x["RuntimeEffect"]) for x in children
                if path(x["RuntimeEffect"]).endswith("/RE_OGRE_StatusEffectList_" + native)
                and x["Condition"].endswith("::AlwaysValid"))
            extra = [(origin, s) for origin, ref in (("ogreDefault", defaults),
                     ("affinity", listed)) for s in effects[ref]["nativeStatusRows"]]
            key = r["appId"] + ":" + affinity
            if key in infusions:
                raise ValueError(key)
            infusions[key] = project_profile(r["profile"], extra)
        for affinity in r["notProven"]:
            if r["appId"] + ":" + affinity in infusions:
                raise ValueError("Afinidad contradictoria")
    if len(encounters) != 63 or len(infusions) != 52:
        raise ValueError("Cobertura inesperada")
    return apply_resolutions({"schema": 1, "build": BUILD, "snapshot": SNAPSHOT,
                              "sourceSha256": SHA, "encounters": encounters,
                              "infusions": infusions})


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("evidence", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    raw = args.evidence.read_bytes()
    if hashlib.sha256(raw).hexdigest() != SHA:
        raise SystemExit("SHA256 de evidencia incorrecto")
    result = json.dumps(build(json.loads(raw)), ensure_ascii=False,
                        separators=(",", ":"), sort_keys=True) + "\n"
    if args.check:
        if OUT.read_text() != result:
            raise SystemExit("Proyección desactualizada")
    else:
        OUT.write_text(result)


if __name__ == "__main__":
    main()
