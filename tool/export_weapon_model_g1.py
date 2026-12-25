"""Export compact simulation inputs from the existing private G1 prototype.

No game access. Run with -B and an explicit prototype directory.
"""
import argparse
import json
import pathlib
import sys

parser = argparse.ArgumentParser()
parser.add_argument("prototype", type=pathlib.Path)
parser.add_argument("links", type=pathlib.Path)
parser.add_argument("options", type=pathlib.Path)
parser.add_argument("output", type=pathlib.Path)
args = parser.parse_args()
sys.path.insert(0, str(args.prototype))
import forge_g1_v0_5 as F

M, R = F.M, F.R
links = json.loads(args.links.read_text())["links"]
options = json.loads(args.options.read_text())["weapons"]
by_weapon = {w["id"]: w for w in options}
args.output.mkdir(exist_ok=True)
player = {k: R.PLAYER[k] for k in (
    "MaxSwimSprintSpeed", "MaxSwimSpeed", "MaxSprintSpeed", "MaxWalkSpeed",
    "JumpZVelocity",
)}
constants = {
    "player": player, "critMultiplier": M.CRIT,
    "baseForge": F.F.BASE, "bonusForge": F.F.BONUS, "elementForge": F.F.ELEMENT,
    "legendaryForge": F.F.G["LegendaryStatModifierPerLevel"],
    "parryRange": R.BLOCK_ATTACK["Range"],
    "parryStun": R.BLOCK_ATTACK["DamageData"]["HitStun"],
    "flyingStun": M.STATUS["StunFlyingCreature"]["Value"],
    "crossbowDuration": M.STATUS["CrossbowDebuffReloadProc"]["Duration"],
    "crossbowMultiplier": M.STATUS["CrossbowDebuffReloadProc"]["Value"],
}
(args.output / "constants.json").write_text(json.dumps(constants, separators=(",", ":")))
base = {e["id"]: e for e in M.BASE}
gaps = {}
for link in links:
    native, app = link.get("nativeId"), link["appId"]
    if not native or native not in base:
        continue
    e = base[native]
    try:
        p = F.prep(e)
        m = p["movement"]
        fly = m.get("NavAgentProps", {}).get("bCanFly") is True
        water = native in M.AQUATIC
        speed = m.get("MaxSwimSpeed") if water else m.get("MaxFlySpeed") if fly else m.get("MaxWalkSpeed")
        if not p.get("hp") or not speed or not p["attacks"]:
            gaps[app] = {"native": native, "health": bool(p.get("hp")),
                         "speed": bool(speed), "timedAttacks": len(p["attacks"])}
            continue
        rx = p["reaction"]
        attacks = []
        for a in p["attacks"]:
            ai = a["ai"]
            attacks.append({
                "id": a["ability"], "hit": a["timing"]["hit"],
                "seconds": a["timing"]["seconds"], "cooldown": a["cooldown"],
                "priority": a["priority"], "damage": a["damage"], "range": a["range"],
                "projectile": a["projectile"], "blockable": a["blockable"],
                "ai": {k: ai[k] for k in ("MinDist", "MaxDist", "PreferredMaxDist",
                       "PreferredDistPostLunge", "PreferredHeight") if k in ai},
            })
        target = {
            "medium": "underwater" if water else "surface", "hp": p["hp"],
            "speed": speed, "fly": fly,
            "ai": {k: p["ai"][k] for k in ("TokenCooldown", "PreferredMinimumHeight",
                    "bNeverFlee", "bAllowStrafe") if k in p["ai"]},
            "reaction": {k: rx[k] for k in ("MaxStunValue", "StunDuration", "StunDecayRate",
                          "StunCooldown", "bOnlyStunWhileFlying") if k in rx},
            "immuneFlyingStun": R.status_immune(p, M.STATUS["StunFlyingCreature"]),
            "attacks": attacks, "plans": [],
        }
        for r in M.candidates(e):
            w = r["weapon"]
            if w not in by_weapon or r["conditional_hit"]:
                continue
            route = ",".join(r["source_attacks"])
            medium = target["medium"]
            routes = by_weapon[w]["routes_by_medium"].get(medium, [])
            if not any((x["ammo"], x["attack_mode"], x["attack_route"]) ==
                       (r["ammo"], r["mode"], route) for x in routes):
                continue
            flavors = ["base"] + [v for v in F.paths(w, 6, 4) if v != "base"]
            for flavor in flavors:
                level = 0 if flavor == "base" else 6
                u = F.configured(e, r, level, flavor, 4)
                if not u or u.get("blocked"):
                    continue
                ex = F.enhance(e, p, u)
                events = []
                for i, h in enumerate(u["hit_events"]):
                    name = u["source_attacks"][i]
                    atk = M.ATT[name]
                    reach = atk.get("ChargedRange", 0) if r["mode"] == "charged" and atk.get("ChargedRange", 0) > 0 else atk.get("Range", 0)
                    dots, debuffs = [], []
                    for status in h[2]:
                        a = M.STATUS.get(status, {})
                        if R.status_immune(p, a):
                            continue
                        effect = M.effect(e, p, status) if status in M.STATUS else None
                        if effect:
                            dots.append([effect["key"], effect["damage"], effect["duration"], effect["interval"]])
                        typ = str(a.get("Type")).split("::")[-1]
                        if typ in ("AttackSpeed", "AttackDamage", "MoveSpeed") and a.get("Duration", 0) > 0 and 0 < a.get("Value", 1) < 1:
                            debuffs.append([typ, a["Value"], a["Duration"]])
                        if typ == "Stun" and fly:
                            debuffs.append(["Stun", a["Value"], 0])
                    events.append([h[0], h[1] / u["upgrade_factor"], reach, h[3],
                                   atk.get("StaminaCost", 0), dots, debuffs])
                plan = {
                    "weapon": w, "ammo": r["ammo"], "mode": r["mode"], "route": route,
                    "flavor": flavor, "factor": u["upgrade_factor"], "events": events,
                    "cycle": u["cycle_seconds"], "ranged": r["projectile"],
                    "block": M.ITEMS[w]["bCanBlock"],
                    "cannotBlockAttacking": M.ITEMS[w].get("bCannotBlockWhileAttacking", False),
                    "blockMultiplier": M.ITEMS[w].get("BlockDamageMultiplier", 1),
                    "blockStamina": M.ITEMS[w].get("BlockStaminaCost", 0),
                    "speed": ex["speed"], "crit": ex["crit_chance"], "critExtra": ex["crit_extra"],
                    "extra": ex["extra"], "heals": ex["heals"], "critDaze": [],
                }
                for j, n, chance in ex["crit_daze"]:
                    a = M.STATUS.get(n, {})
                    if a and not R.status_immune(p, a) and a.get("Duration", 0) > 0:
                        plan["critDaze"].append([j, str(a["Type"]).split("::")[-1], a["Value"], a["Duration"], chance])
                if w in F.INFUSED:
                    rolls = {}
                    for key, a in F.POOL.items():
                        typ = a["Type"].split("::")[-1]
                        if a["Type"] not in F.supported:
                            continue
                        if typ == "AttackDamage":
                            factors = []
                            for i, name in enumerate(u["source_attacks"]):
                                factors.append(F.damage_mult(a, e, M.ATT[name], u["damage_types"][i]["effective"]))
                            rolls[key] = ["damage", factors]
                        elif typ == "CriticalHitChance":
                            rolls[key] = ["crit", a["Value"]]
                        elif typ == "CriticalDamage":
                            rolls[key] = ["critDamage", a["Value"]]
                        elif typ == "LifeSteal":
                            indices = [i for i, name in enumerate(u["source_attacks"])
                                if F.any_tag(a.get("DamageSourceTags", []), M.ATT[name].get("Tags", []))
                                and F.any_tag(a.get("DamageTargetTags", []), F.creature_tags(e))]
                            rolls[key] = ["heal", a["Value"], indices]
                    plan["rolls"] = rolls
                target["plans"].append(plan)
        if not target["plans"]:
            gaps[app] = {"native": native, "reason": "no supported attack routes"}
        (args.output / (app + ".json")).write_text(json.dumps(target, separators=(",", ":")))
        print(app, len(target["plans"]), flush=True)
    except (KeyError, ValueError, TypeError, StopIteration, IndexError) as exc:
        gaps[app] = {"native": native, "reason": type(exc).__name__, "field": str(exc)[:100]}
(args.output / "gaps.json").write_text(json.dumps(gaps, separators=(",", ":")))
