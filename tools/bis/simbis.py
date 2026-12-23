#!/usr/bin/env python3
"""Computes best-in-slot lists by simulating them with SimulationCraft.

SimulationCraft is only called as an external program. Nothing of it ends up
in this repository: the result holds item ids, item levels and percentages.

  simbis.py --simc <checkout with built engine/simc> --profile <x.simc>
            --view raid|mythicplus|overall --out result.json [--talents STR]

Search: every slot is optimised on its own while the others stay fixed
(rings, trinkets and one-hand weapons as pairs), repeated until nothing
changes. Close candidates are simulated again with a smaller error.
"""
import argparse
import itertools
import json
import os
import re
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))

# Item levels of fully upgraded items, Midnight Season 2.
BASE, LAST_BOSSES, VENOMFORGED, CRAFTED, CRAFTED_FORGED = 334, 344, 341, 331, 337
LATE = {"1320:2883", "1320:2895"}          # The Coiled Altar, Ula'tek
RAIDS = {1320, 1324, 1317}
CRAFT = -88

SETS = {  # class id: tier pieces by slot
    1: dict(head=271456, shoulders=271454, chest=271459, hands=271457, legs=271455),
    2: dict(head=271465, shoulders=271463, chest=271468, hands=271466, legs=271464),
    3: dict(head=271492, shoulders=271490, chest=271495, hands=271493, legs=271491),
    4: dict(head=271510, shoulders=271508, chest=271513, hands=271511, legs=271509),
    5: dict(head=271555, shoulders=271553, chest=271558, hands=271556, legs=271554),
    6: dict(head=271474, shoulders=271472, chest=271477, hands=271475, legs=271473),
    7: dict(head=271483, shoulders=271481, chest=271486, hands=271484, legs=271482),
    8: dict(head=271564, shoulders=271562, chest=271567, hands=271565, legs=271563),
    9: dict(head=271546, shoulders=271544, chest=271549, hands=271547, legs=271545),
    10: dict(head=271519, shoulders=271517, chest=271522, hands=271520, legs=271518),
    11: dict(head=271528, shoulders=271526, chest=271531, hands=271529, legs=271527),
    12: dict(head=271537, shoulders=271535, chest=271540, hands=271538, legs=271536),
    13: dict(head=271501, shoulders=271499, chest=271504, hands=271502, legs=271500),
}
TIER = ("head", "shoulders", "chest", "hands", "legs")
INV = {1: "head", 2: "neck", 3: "shoulders", 5: "chest", 20: "chest", 6: "waist", 7: "legs", 8: "feet",
       9: "wrists", 10: "hands", 11: "finger", 12: "trinket", 16: "back"}

CLOTH, LEATHER, MAIL, PLATE = 1, 2, 3, 4
# Weapon item subclasses
AXE, AXE2, BOW, GUN, MACE, MACE2, POLEARM, SWORD, SWORD2, GLAIVE, STAFF, FIST, DAGGER, XBOW, WAND = \
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 13, 15, 18, 19
RANGED, HEAVY, AGI2H = {BOW, GUN, XBOW}, {AXE2, MACE2, POLEARM, SWORD2}, {POLEARM, STAFF}
PLATE1H, MAGIC1H = {AXE, MACE, SWORD}, {SWORD, DAGGER, WAND}
# Layouts: main = one weapon; dual = one in each hand; shield = one-hand and shield;
# caster = staff, or one-hand and off-hand (shield allowed for shamans);
# titan = a two-hander in each hand; either = two-hander or dual
# profile name part: (spec id, class id, armor, primary stat, weapon subclasses, layout)
SPECS = {
    "Death_Knight_Blood": (250, 6, PLATE, "str", HEAVY, "main"),
    "Death_Knight_Frost": (251, 6, PLATE, "str", PLATE1H, "dual"),
    "Death_Knight_Unholy": (252, 6, PLATE, "str", HEAVY, "main"),
    "Demon_Hunter_Devourer": (1480, 12, LEATHER, "int", {AXE, SWORD, GLAIVE, FIST, DAGGER}, "dual"),
    "Demon_Hunter_Havoc": (577, 12, LEATHER, "agi", {AXE, SWORD, GLAIVE, FIST}, "dual"),
    "Demon_Hunter_Vengeance": (581, 12, LEATHER, "agi", {AXE, SWORD, GLAIVE, FIST}, "dual"),
    "Druid_Feral": (103, 11, LEATHER, "agi", {MACE2, POLEARM, STAFF}, "main"),
    "Hunter_Beast_Mastery": (253, 3, MAIL, "agi", RANGED, "main"),
    "Hunter_Marksmanship": (254, 3, MAIL, "agi", RANGED, "main"),
    "Hunter_Survival": (255, 3, MAIL, "agi", {AXE2, POLEARM, SWORD2, STAFF}, "main"),
    "Mage_Arcane": (62, 8, CLOTH, "int", MAGIC1H | {STAFF}, "caster"),
    "Mage_Fire": (63, 8, CLOTH, "int", MAGIC1H | {STAFF}, "caster"),
    "Mage_Frost": (64, 8, CLOTH, "int", MAGIC1H | {STAFF}, "caster"),
    "Monk_Brewmaster": (268, 10, LEATHER, "agi", AGI2H | {AXE, MACE, SWORD, FIST}, "either"),
    "Monk_Windwalker": (269, 10, LEATHER, "agi", AGI2H | {AXE, MACE, SWORD, FIST}, "either"),
    "Paladin_Protection": (66, 2, PLATE, "str", PLATE1H, "shield"),
    "Paladin_Retribution": (70, 2, PLATE, "str", HEAVY, "main"),
    "Priest_Shadow": (258, 5, CLOTH, "int", {MACE, DAGGER, WAND, STAFF}, "caster"),
    "Rogue_Assassination": (259, 4, LEATHER, "agi", {DAGGER}, "dual"),
    "Rogue_Outlaw": (260, 4, LEATHER, "agi", {AXE, MACE, SWORD, FIST, DAGGER}, "dual"),
    "Rogue_Subtlety": (261, 4, LEATHER, "agi", {DAGGER}, "dual"),
    "Shaman_Elemental": (262, 7, MAIL, "int", {AXE, MACE, FIST, DAGGER, STAFF}, "caster"),
    "Shaman_Enhancement": (263, 7, MAIL, "agi", {AXE, MACE, FIST}, "dual"),
    "Warlock_Affliction": (265, 9, CLOTH, "int", MAGIC1H | {STAFF}, "caster"),
    "Warlock_Demonology": (266, 9, CLOTH, "int", MAGIC1H | {STAFF}, "caster"),
    "Warlock_Destruction": (267, 9, CLOTH, "int", MAGIC1H | {STAFF}, "caster"),
    "Warrior_Arms": (71, 1, PLATE, "str", HEAVY, "main"),
    "Warrior_Fury": (72, 1, PLATE, "str", HEAVY, "titan"),
    "Warrior_Protection": (73, 1, PLATE, "str", PLATE1H, "shield"),
}
TWO_HAND, ONE_HAND, SHIELD, HELD = {17}, {13, 21}, 14, 23
PRIMARY = {"agi": {3, 71, 72, 73}, "str": {4, 71, 72, 74}, "int": {5, 71, 73, 74}}

PLAIN_SKIP = {244679}      # Murder Row Fishhook, a fishing gag weapon with its own effect

# Crafted items: every pair of secondary stats, with the one embellishment
# the class guides agree on (Arcanoweave Lining). At most two embellishments.
CRAFT_BONUS = "8960/12214/12384/13751/13836/9627"
# Crafted off-hands and one-hand weapons carry Hunter's Ritual Stone instead.
WEAPON_BONUS = "8960/12214/13771/13751/13836/9627"
CRAFT_SLOTS = ("wrists", "waist", "feet", "back", "off_hand")
LINING_SLOTS = ("wrists", "waist", "feet", "back")
STATS = {32: "crit", 36: "haste", 49: "mastery", 40: "vers"}


def load_items(simc):
    """id -> (name, inventory type, class, subclass, {stat ids})"""
    base = os.path.join(simc, "engine/dbc/generated/item_data.inc")
    text = open(base, encoding="utf-8").read()
    want = {i for v in SEASON["sources"].values() for i in v} | {i for s in SETS.values() for i in s.values()}
    start = text.index("__item_stats_data")
    block = text[text.index("{", start):text.index("};", start)]
    stats = [int(m) for m in re.findall(r"\{\s*(-?\d+),\s*-?\d+,\s*[-\d.ef]+\s*\}", block)]
    out = {}
    for m in re.finditer(r'\{ "((?:[^"\\]|\\.)*)", (\d+), ([^\n]*)', text):
        i = int(m[2])
        if i not in want:
            continue
        f = [x.strip() for x in m[3].split(",")]
        ref = re.search(r"item_stats_data\[(\d+)\], (\d+)", m[3])
        first, count = (int(ref[1]), int(ref[2])) if ref else (0, 0)
        out[i] = dict(id=i, name=m[1].replace("\\", ""), inv=int(f[8]), cls=int(f[9]), sub=int(f[10]),
                      stats=set(stats[first:first + count]))
    missing = want - set(out)
    if missing:
        sys.exit("items unknown to SimulationCraft: %s" % sorted(missing))
    return out


SEASON = json.load(open(os.path.join(HERE, "season.json")))
NEEDS_SPEC = {i: set(specs) for specs, ids in SEASON["specs"] for i in ids}


def slug(name):
    return re.sub(r"[^a-z0-9]+", "_", name.lower().replace("'", "")).strip("_")


class Cand:
    """One possible item in one slot."""
    def __init__(self, key, item, ilvl, text, source, embellished=False, base=None):
        self.key, self.item, self.ilvl, self.text = key, item, ilvl, text
        self.source, self.embellished, self.base = source, embellished, base


def weapon_slots(it, weapons, layout, cls):
    """Slots a weapon, shield or held item can go into for this spec."""
    if it["cls"] == 4:
        if it["inv"] == SHIELD:
            return ["off_hand"] if layout == "shield" or (layout == "caster" and cls == 7) else []
        return ["off_hand"] if layout == "caster" else []
    if it["sub"] not in weapons:
        return []
    two = it["inv"] in TWO_HAND or it["sub"] in RANGED
    if layout == "main":
        return ["main_hand"] if two else []
    if layout == "titan":
        return ["main_hand", "off_hand"] if two else []
    if two:
        return ["two_hand"] if layout in ("caster", "either") else []
    return ["main_hand"] if layout in ("shield", "caster") else ["main_hand", "off_hand"]


def build_pool(items, spec, view):
    spec_id, cls, armor, primary, weapons, layout = SPECS[spec]
    pool = {}

    def add(slot, cand):
        pool.setdefault(slot, []).append(cand)

    def usable(it):
        if it["id"] in NEEDS_SPEC and spec_id not in NEEDS_SPEC[it["id"]]:
            return False
        prim = it["stats"] & {3, 4, 5, 71, 72, 73, 74}
        return not prim or bool(prim & PRIMARY[primary])

    for source, ids in SEASON["sources"].items():
        inst = int(source.split(":")[0])
        crafted = inst == CRAFT
        if not crafted and view != "overall" and (inst in RAIDS) != (view == "raid"):
            continue
        for i in ids:
            it = items[i]
            slot = INV.get(it["inv"])
            weapon = it["cls"] == 2 or it["inv"] in (SHIELD, HELD)
            if weapon:
                slots = weapon_slots(it, weapons, layout, cls)
            elif it["cls"] != 4 or slot is None or (it["sub"] in (1, 2, 3, 4) and slot != "back" and it["sub"] != armor):
                continue
            else:
                slots = [slot]
            if not usable(it):
                continue
            forged = weapon or slot in ("neck", "trinket")
            bonus = [str(b) for b in SEASON["bonus"].get(str(i), [])]
            if crafted:
                if {24, 25} <= it["stats"] and len(it["stats"] & {32, 36, 40, 49}) == 0 and i not in PLAIN_SKIP:
                    for slot in slots:
                        if slot not in CRAFT_SLOTS:
                            continue
                        level, bonus_text = (CRAFTED_FORGED, WEAPON_BONUS) if weapon else (CRAFTED, CRAFT_BONUS)
                        for a, b in itertools.combinations(STATS, 2):
                            add(slot, Cand("%d:%d/%d" % (i, a, b), it, level,
                                           "id=%d,bonus_id=%s,ilevel=%d,crafted_stats=%d/%d"
                                           % (i, bonus_text, level, a, b), source, True))
                continue
            ilvl = LAST_BOSSES if source in LATE else VENOMFORGED if forged else BASE
            if slot in TIER:
                piece = items[SETS[cls][slot]]
                add(slot, Cand(str(i), piece, ilvl, "id=%d,ilevel=%d,redirected_base_stats=%d%s" % (
                    piece["id"], ilvl, i, ",bonus_id=" + "/".join(bonus) if bonus else ""), source, base=it))
                continue
            for slot in slots:
                add(slot, Cand(str(i), it, ilvl, "id=%d,ilevel=%d%s" % (
                    i, ilvl, ",bonus_id=" + "/".join(bonus) if bonus else ""), source))
    if view != "mythicplus":            # set tokens from the raid keep the stats of the set piece
        for slot, i in SETS[cls].items():
            add(slot, Cand("token", items[i], BASE, "id=%d,ilevel=%d" % (i, BASE), "token"))
    return pool


def profile_extras(path):
    """Enchants and gems of the profile, per slot."""
    extra = {}
    for line in open(path):
        m = re.match(r"(head|neck|shoulders?|back|chest|wrists?|hands|waist|legs|feet|finger[12]|main_hand|off_hand)=", line)
        if not m:
            continue
        slot = {"shoulder": "shoulders", "wrist": "wrists"}.get(m[1], m[1])
        extra[slot] = "".join("," + k for k in re.findall(r"(?:enchant_id|gem_id)=[\d/]+", line))
    return extra


# Extra sockets everybody can add to these slots.
SOCKET = {"head": "13695", "wrists": "13750", "waist": "13750"}


def fits(gear):
    """A unique weapon cannot be in both hands."""
    a, b = gear.get("main_hand"), gear.get("off_hand")
    return not (a and b and a.item["id"] == b.item["id"] and a.item["id"] in UNIQUE_WEAPONS)


UNIQUE_WEAPONS = {268202, 268209, 271092, 271093}


# How each list is simulated: fight style -> weight. One target alone overrates
# stats such as haste for some specs, so raids get half a fight with adds.
STYLES = {
    "raid": {"Patchwerk": 0.5, "HecticAddCleave": 0.5},
    "mythicplus": {"DungeonSlice": 1},
    "overall": {"Patchwerk": 0.25, "HecticAddCleave": 0.25, "DungeonSlice": 0.5},
}
# Fights with adds vary more. The same error would take many times as long.
ERROR_FACTOR = {"HecticAddCleave": 1.4, "DungeonSlice": 1.7}


class Sim:
    def __init__(self, simc, profile, talents, threads, styles):
        self.simc, self.profile, self.talents, self.threads, self.styles = simc, profile, talents, threads, styles
        self.count, self.extra, self.started = 0, profile_extras(profile), time.time()

    def line(self, slot, cand):
        if cand is None:
            return slot + "="
        text = cand.text
        if slot in SOCKET:
            text = text.replace("bonus_id=", "bonus_id=%s/" % SOCKET[slot]) if "bonus_id=" in text \
                else text + ",bonus_id=" + SOCKET[slot]
        return "%s=%s,%s%s" % (slot, slug(cand.item["name"]), text, self.extra.get(slot, ""))

    def run(self, gear, sets, error):
        """sets: name -> {slot: cand}. Returns name -> score (1 = equal to gear)."""
        total = {n: 0.0 for n in sets}
        for style, weight in self.styles.items():
            err = float(error) * ERROR_FACTOR.get(style, 1)
            lines = [self.profile]
            if style in self.talents:
                lines.append("talents=" + self.talents[style])
            lines += [self.line(s, c) for s, c in gear.items()]
            lines += ["fight_style=" + style, "target_error=%.3g" % err, "iterations=100000",
                      "threads=%d" % self.threads, "profileset_work_threads=1"]
            for name, change in sets.items():
                lines += ['profileset."%s"+=%s' % (name, self.line(s, c)) for s, c in change.items()]
            with tempfile.TemporaryDirectory() as tmp:
                src, out = os.path.join(tmp, "in.simc"), os.path.join(tmp, "out.json")
                open(src, "w").write("\n".join(lines + ["json2=" + out]))
                p = subprocess.run([os.path.join(self.simc, "engine/simc"), src], capture_output=True, text=True)
                if p.returncode or not os.path.exists(out):
                    sys.exit("simc failed: " + (p.stdout[-800:] + p.stderr[-800:]))
                sim = json.load(open(out))["sim"]
            base = sim["players"][0]["collected_data"]["dps"]["mean"]
            res = {r["name"]: r["mean"] for r in sim.get("profilesets", {}).get("results", [])}
            if set(res) != set(sets):
                sys.exit("simc returned %d of %d sets" % (len(res), len(sets)))
            for n, v in res.items():
                total[n] += v / base * weight
            self.count += len(sets) + 1
        return total


def log(*a):
    print(*a, flush=True)


# Many items are equally good within the accuracy of the simulation. The search
# only swaps an item for one that is better by more than this (0.15 %), else
# every round would pick another random one of them.
MARGIN = 0.0015


def search(sim, pool, coarse, fine, rounds=4):
    craft = [s for s in CRAFT_SLOTS if any(c.embellished for c in pool.get(s, []))]
    drops = {s: [c for c in cands if not c.embellished] for s, cands in pool.items()}
    single = [s for s in pool if s not in ("finger", "trinket", "main_hand", "off_hand", "two_hand")]
    gear = {s: max(drops[s], key=lambda c: c.ilvl) for s in single}
    for s in ("finger", "trinket"):
        gear[s + "1"], gear[s + "2"] = sorted(pool[s], key=lambda c: -c.ilvl)[:2]
    pairs = [{"main_hand": a, "off_hand": b} for a in pool.get("main_hand", []) for b in drops.get("off_hand", [])]
    pairs = [x for x in pairs if fits(x)] or [{"main_hand": a} for a in pool.get("main_hand", [])]
    gear.update(max(pairs, key=lambda x: sum(c.ilvl for c in x.values())))
    ranking = {}

    seen = {}        # slot -> {item keys: score} of the last round
    held = {}        # slot -> item keys chosen in the last round

    def rank(slot, sets):
        """First round: coarse pass over everything. Later rounds: only what was
        less than 1.5 % behind, with a fine pass over what is still close. The
        chosen one comes first: the last choice, unless another beats it clearly."""
        def sig(x):
            return tuple((k, c and c.key) for k, c in x.items())
        old = seen.get(slot)
        if old:
            top = max(old.values())
            sets = [x for x in sets if old.get(sig(x), top) >= top - 0.015 or sig(x) == held[slot]]
        named = {"s%d" % n: x for n, x in enumerate(sets)}
        last = next((n for n in named if sig(named[n]) == held.get(slot)), None)
        score = sim.run(gear, named, coarse)
        cut = max(score.values()) - 0.006
        close = sorted((n for n in named if score[n] >= cut), key=lambda n: -score[n])[:6]
        if last and last not in close:
            close.append(last)
        if old and len(close) > 1:
            fineres = sim.run(gear, {n: named[n] for n in close}, fine)
            rest = min(fineres.values())
            score = {n: fineres[n] if n in fineres else min(score[n], rest - 1e-6) for n in named}
        seen[slot] = {sig(named[n]): score[n] for n in named}
        order = sorted(named, key=lambda n: -score[n])
        if last and score[last] >= score[order[0]] - MARGIN:
            order.remove(last)
            order.insert(0, last)
        held[slot] = sig(named[order[0]])
        return [(named[n], score[n]) for n in order]

    def pick(slot, sets):
        if len(sets) < 2:
            return False
        res = ranking[slot] = rank(slot, sets)
        new = {k: c for k, c in res[0][0].items()}
        differs = any((gear.get(k) and gear[k].key) != (c and c.key) for k, c in new.items())
        gear.update(new)
        return differs

    for number in range(rounds):
        changed = False
        for s in ("trinket", "finger"):
            changed |= pick(s, [{s + "1": a, s + "2": b} for a, b in itertools.combinations(pool[s], 2)])
        for s in ("main_hand", "off_hand"):     # with a two-hander equipped the pairs below decide
            if s in pool and gear.get(s) and (s not in craft):
                changed |= pick(s, [x for x in ({s: c} for c in pool[s]) if fits({**gear, **x})])
        for s in single:
            if s not in craft:
                changed |= pick(s, [{s: c} for c in pool[s]])
        # Only two items may be embellished: find the best crafted and the best
        # dropped item of each slot first, then try all pairs of crafted slots.
        best = {}
        for s in craft:
            if s == "off_hand" and gear.get(s) is None:
                gear.update(max(pairs, key=lambda x: sum(c.ilvl for c in x.values())))
            sets = [x for x in ({s: c} for c in pool[s]) if fits({**gear, **x})]
            kinds = [rank((s, e), [x for x in sets if x[s].embellished == e]) for e in (True, False)]
            best[s] = tuple(k[0][0][s] for k in kinds)
            ranking[s] = sorted(kinds[0] + kinds[1], key=lambda x: -x[1])
        combos = [{s: best[s][0 if s in on else 1] for s in craft}
                  for n in (0, 1, 2) for on in itertools.combinations(craft, n)]
        changed |= pick("craft", combos)
        if pool.get("two_hand"):
            hands = {k: gear.get(k) for k in ("main_hand", "off_hand") if k in pool}
            sets = [hands] if hands.get("main_hand") else []
            changed |= pick("two_hand", sets + [{"main_hand": c, "off_hand": None} for c in pool["two_hand"]])
        log("round %d: %d sims, %.0f s%s" % (number + 1, sim.count, time.time() - sim.started, "" if changed else ", stable"))
        for s, c in gear.items():
            if c:
                log("   %-10s %s %s" % (s, c.key, (c.base or c.item)["name"]))
        if number and not changed:
            break
    return {s: c for s, c in gear.items() if c}, ranking


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--simc", required=True)
    a.add_argument("--profile", required=True)
    a.add_argument("--spec", required=True, choices=sorted(SPECS))
    a.add_argument("--view", required=True, choices=("raid", "mythicplus", "overall"))
    a.add_argument("--talents-mplus", default="", help="talent string for the dungeon simulation")
    a.add_argument("--out", required=True)
    a.add_argument("--coarse", default="0.3")
    a.add_argument("--fine", default="0.1")
    a.add_argument("--threads", type=int, default=os.cpu_count())
    o = a.parse_args()
    styles = STYLES[o.view]
    talents = {"DungeonSlice": o.talents_mplus} if o.talents_mplus else {}
    pool = build_pool(load_items(o.simc), o.spec, o.view)
    log(o.spec, o.view, {s: len(c) for s, c in pool.items()})
    sim = Sim(o.simc, os.path.abspath(o.profile), talents, o.threads, styles)
    gear, ranking = search(sim, pool, o.coarse, o.fine)

    def show(c):
        return dict(id=c.item["id"], name=c.item["name"], ilvl=c.ilvl, source=c.source, key=c.key,
                    base=c.base and dict(id=c.base["id"], name=c.base["name"]))
    def losses(slot, rows):
        """Alternatives with their loss in percent compared to the chosen item."""
        keys = {c.key for c in gear.values()}
        score = next((v for x, v in rows if all(c is None or c.key in keys for c in x.values())), rows[0][1])
        out = []
        for x, v in rows:
            own = gear.get(slot)
            if slot in CRAFT_SLOTS and own and not own.embellished and x[slot].embellished:
                continue        # would be a third embellishment
            out.append(dict(items=[show(c) for c in x.values() if c], loss=round(max(0, score - v) * 100, 2)))
        return sorted(out, key=lambda x: x["loss"])[:8]
    result = dict(spec=SPECS[o.spec][0], view=o.view, sims=sim.count, seconds=round(time.time() - sim.started),
                  gear={s: show(c) for s, c in gear.items()},
                  ranking={s: losses(s, r) for s, r in ranking.items()})
    json.dump(result, open(o.out, "w"), indent=1)


if __name__ == "__main__":
    main()
