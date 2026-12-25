"""Normalize the existing V10.4 model for a local simulator. No extraction."""
import argparse
import functools
import itertools
import json
import pathlib
import sys

parser = argparse.ArgumentParser()
parser.add_argument("prototype", type=pathlib.Path)
parser.add_argument("options", type=pathlib.Path)
parser.add_argument("output", type=pathlib.Path)
parser.add_argument("--target")
args = parser.parse_args()
root = args.prototype.resolve()
output = args.output.resolve()
output.mkdir(parents=True, exist_ok=True)
original_write = pathlib.Path.write_text
def guarded(path, value, *a, **kw):
    if output in path.resolve().parents:
        return original_write(path, value, *a, **kw)
    if path.name == "environment_v10_2_manifest.json" and root in path.resolve().parents:
        return len(value)  # import-time research report, deliberately suppressed
    raise RuntimeError("Unexpected write: " + path.name)
pathlib.Path.write_text = guarded
sys.path.insert(0, str(root))
import forge_v10_4 as F
M, Q, V, E = F.M, F.Q, F.M.V, F.M.E
original_flavor_types = F.flavor_types
@functools.lru_cache(maxsize=2000)
def flavor_types_cached(flavor, level, wid):
    return original_flavor_types({"flavor": flavor, "level": level}, wid)
F.flavor_types = lambda cfg, wid: flavor_types_cached(cfg["flavor"], cfg["level"], wid)
options = json.loads(args.options.read_text())["weapons"]
S, A = V.S, V.A
states = ("StatusEffect.Burning", "StatusEffect.Freeze", "StatusEffect.Pucker")
constants = {
    "player": {k: M.PLAYER[k] for k in ("MaxSwimSpeed", "MaxWalkSpeed", "MaxSprintSpeed", "MaxAcceleration", "JumpZVelocity")},
    "parryStun": M.PARRY_BASE, "flyingStun": M.PARRY_FLY,
    "infectionMultiplier": S["InfectionDamageDebuffShort"]["Value"],
    "infectionDuration": min(S["InfectionDamageDebuffShort"]["Duration"], S["InfectionSpeedDebuffShort"]["Duration"]),
    "guardActions": {k: v["BlockDuration"] for k,v in M.P["guard_actions"].items()
                     if isinstance(v, dict) and "BlockDuration" in v},
}
(output / "constants.json").write_text(json.dumps(constants, separators=(",", ":")))
gaps = {}
for cid, p in M.ALL.items():
    if args.target and cid != args.target:
        continue
    if p["blockers"]:
        gaps[cid] = p["blockers"]
        continue
    try:
        c = V.C[cid]
        config, unknown = E.profile(c)
        movement = {k: p["movement"].get(k) for k in (
            "MaxFlySpeed", "MaxSwimSpeed", "MaxSprintSpeed", "MaxWalkSpeed",
            "MaxAcceleration", "GravityScale")}
        abilities = []
        good = [a for a in p["abilities"] if (a.get("attack") or {}).get("damage", 0) > 0
                and (a.get("attack") or {}).get("ai") and a["id"] not in
                ("BlockDefensive", "BlockOffensive", "SpiderWolfRiposte")]
        preferred = ([a for a in good if a["scope"] == "boss_table_candidate"]
                     if p["technicalId"] == "Centipede" else
                     [a for a in good if a["scope"] == "listed"] or good)
        for a in preferred or good:
            v = a["attack"]
            abilities.append({"id": a["id"], "cooldown": a["cooldown"],
                "damage": v["damage"], "range": v.get("range"), "duration": v.get("duration"),
                "ranged": v.get("ranged"), "damageType": v.get("damage_type") or "",
                "ai": {k:v["ai"][k] for k in ("MinDist","MaxDist","PreferredMaxDist",
                       "PreferredDistPostLunge","PreferredHeight") if k in v["ai"]}})
        guard = p["guards"][0] if p["guards"] else None
        guard_kind = None if not guard else ("CA_BlockDefensive" if guard["id"] == "BlockDefensive"
            or (guard.get("attack") or {}).get("action", "").endswith("CA_BlockDefensive") else "CA_BlockOffensive")
        target = {
            "medium": "underwater" if p["water_only"] else "surface",
            "hp": p["source_hp"], "fly": p["flying"], "boss": p["technicalId"] == "Centipede",
            "movement": movement, "token": p.get("token"), "reaction": p["reaction"],
            "abilities": abilities, "statusConfig": config, "unknown": unknown,
            "guardDuration": constants["guardActions"].get(guard_kind, 0),
            "guardCooldown": guard.get("cooldown", 6) if guard else 0,
            "stunImmune": any(S.get(k, {}).get("Type", "").endswith("::StunImmunity") for k in p["statuses"]),
            "mitigation": {k: V.mods(c, [k])[0] for k in
                ("venom","burning","gas","fresh","stabbing","shock","spicy")},
            "plans": [], "planGaps": [],
        }
        if target["boss"]:
            pts, cum, keys, dur = M.boss_path("BP_Centipede_Boss_Paths_Phase2")
            target["path"] = []
            for frame in range(500):
                xyz = M.position(pts, cum, M.curve(keys, min(frame * M.DT, dur)), True)
                target["path"].append([xyz[0]-pts[0][0], xyz[1]-pts[0][1], max(0,xyz[2]-pts[0][2])])
        water = p["water_only"]
        for option in options:
            wid = option["id"]
            if wid not in F.W:
                continue
            w = F.W[wid]
            for route in option["routes_by_medium"].get(target["medium"], []):
                ammo, mode, route_id = route["ammo"], route["attack_mode"], route["attack_route"]
                if wid == "Harpoon" and mode == "charged":
                    continue
                flavors = ["base"] + [f for f in F.options(wid, 4) if f != "base"]
                for flavor in flavors:
                    level = 0 if flavor == "base" else 4
                    cfg = F.config(wid, level, flavor)
                    F.active = cfg
                    try:
                        plan = F.plan(cid, wid, ammo, mode, route_id)
                        if not plan:
                            continue
                        factor = F.mod(cfg)
                        flavor_data = F.ROUTES.get(flavor, {})
                        result = {
                            "weapon": wid, "ammo": ammo, "mode": mode, "route": route_id,
                            "flavor": flavor, "cycle": plan["cycle"], "events": plan["events"],
                            "ranges": plan["ranges"], "ranged": plan["ranged"], "reach": plan["reach"],
                            "bonusStep": F.G["BonusDamageTypeStatModifierPerLevel"] if flavor_data.get("DamageType")
                                else F.G["BonusStatModifierPerLevel"],
                            "canBlock": w["combat"]["canBlock"], "blockMultiplier": w["combat"].get("blockDamageMultiplier", 1),
                            "tiers": {}, "hits": [], "hazard": plan.get("hazard"),
                        }
                        for tier in F.tier_options(wid):
                            result["tiers"][str(tier)] = [
                                F.tier_bonus({**cfg, "tier":tier, "tier_rule":rule}, mode, plan["ranged"])
                                for rule in ("absolute","cumulative")]
                        gear = [S[k] for k in V.effect_refs(w)]
                        for i, info in enumerate(plan["infos"]):
                            d, types, tags, builds, extra, fin = info
                            raw = plan["raws"][i]
                            rd = raw.get({"normal":"DamageData","charged":"ChargedDamageData","perfect":"PerfectChargedDamageData"}[mode], {})
                            unit = ({**d, "damage":1.}, types, tags, builds, extra, fin)
                            variants = []
                            for mask in range(8):
                                state = {s for j,s in enumerate(states) if mask & (1 << j)}
                                for opening in (False, True):
                                    multiplier = E.damage_for(c, w, unit, mode, plan["scales"][i], state, opening)[0]
                                    heals = 0.; shred = 0.; linked = []
                                    for q in gear:
                                        if not V.conditional(q, tags, V.tags[cid] | state, mode, opening, fin):
                                            continue
                                        typ = q.get("Type", "").split("::")[-1]
                                        row = (q.get("ExtraData") or {}).get("RowName")
                                        if typ == "LifeSteal":
                                            heals += q["Value"]
                                        if q.get("Value") != 1. or not row:
                                            continue
                                        if typ == "ApplyAttackEffect" and row == "ApplyAttackEffectStabResistDown":
                                            shred = S[row]["Duration"]
                                        elif typ == "TriggerExtraAttack" and row in (
                                            "UniqueTaserTrigger","UniqueTaztArmTrigger","ComboFinishAoESpicy",
                                            "WoollyFistComboFinishChillAoE"):
                                            data = A[row]["DamageData"]
                                            key = (data.get("DamageType") or {}).get("ObjectPath","").split("/")[-1].split(".")[0]
                                            typem = {"BP_ShockDamage":"shock","BP_SpicyDamage":"spicy","BP_FreshDamage":"fresh"}
                                            if key in typem:
                                                builds2 = []
                                                for ref in data.get("StatusEffects", []):
                                                    s = S.get(ref.get("RowName"), {})
                                                    kind = E.BUILDS.get(s.get("Type","").split("::")[-1])
                                                    if kind and s.get("Interval") == 0:
                                                        builds2.append([kind, abs(s["Value"])])
                                                linked.append([data["Damage"] * V.mods(c,[typem[key]])[0], builds2])
                                    variants.append([multiplier, heals, shred, linked])
                            ar = [x.get("RowName") for x in rd.get("StatusEffects", [])]
                            stun = sum(S[z]["Value"] for z in set(ar) if z in S and
                                S[z]["Type"].endswith("::Stun") and not S[z].get("EffectTags"))
                            flying_stun = sum(S[z]["Value"] for z in set(ar) if z in S and
                                S[z]["Type"].endswith("::Stun") and S[z].get("EffectTags") == ["StatusEffect.Flying"])
                            result["hits"].append({
                                "base": d["damage"] / factor, "variants": variants, "builds": [[x[0],x[1]] for x in builds],
                                "stun": rd.get("HitStun",0) + stun, "flyStun": flying_stun,
                                "stabbing": "stabbing" in types,
                                "infection": "InfectionDamageDebuffShort" in ar and "InfectionSpeedDebuffShort" in ar,
                            })
                        if wid == "SplinterCannon" and mode == "normal":
                            rad, _ = F.K.P.collision_proxy(cid)
                            pattern = A["SplinterCannonShot"]["ProjectilePatternOffsets"]
                            import math
                            result["pellets"] = [ [math.tan(math.radians(x["Rotation"]["Yaw"])),
                                math.tan(math.radians(x["Rotation"]["Pitch"]))] for x in pattern]
                            result["radius"] = rad
                        target["plans"].append(result)
                    except (KeyError, ValueError, TypeError, IndexError, AssertionError) as exc:
                        target["planGaps"].append([wid, mode, flavor, type(exc).__name__, str(exc)[:80]])
                    finally:
                        F.active = None
        (output / (cid + ".json")).write_text(json.dumps(target, separators=(",", ":")))
        print(cid, len(target["plans"]), len(target["planGaps"]), flush=True)
    except (KeyError, ValueError, TypeError, IndexError, AssertionError) as exc:
        gaps[cid] = [type(exc).__name__, str(exc)[:100]]
(output / "gaps.json").write_text(json.dumps(gaps, separators=(",", ":")))
