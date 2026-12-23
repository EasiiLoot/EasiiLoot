#!/usr/bin/env python3
"""Writes EasiiLoot/BiSData.lua from simulation results and healers.txt.

  build_db.py --simc <checkout> --results <dir with *.json from simbis.py> --out <BiSData.lua>

Entry in the Lua file: { item id, item level, id of the item to convert at the
Catalyst (0 = none), gap }. gap: nil = best in slot, otherwise an alternative;
simulated lists give the loss in percent, guide lists give -1. A fifth field
holds the two secondary stats of a crafted item, e.g. "32/36" = crit and haste.
"""
import argparse
import glob
import json
import os
import sys
import time

import simbis

MAX_GAP = 0.3       # percent; closer than this counts as practically equal
VIEWS = ("overall", "mythicplus", "raid")
HEALERS = {  # spec id: (class id, armor)
    65: (2, 4), 105: (11, 2), 256: (5, 1), 257: (5, 1), 264: (7, 3), 270: (10, 2), 1468: (13, 3),
}
# The newer guide decides where two guides differ, the other item becomes the alternative.
NEWEST = {105: "M", 257: "M", 270: "M"}
PLACES = {
    "The Coiled Altar": {"1320:2883"}, "Ula'tek": {"1320:2895"}, "Kith'ix": {"1324:2896"},
    "Nek'zali the Soulcoiler": {"1320:2888"}, "Nymrissa Wavecaller": {"1317:2849"},
    "Temple of Sethraliss": 1030, "Kings' Rest": 1041, "Murder Row": 1304,
    "Voidscar Arena": 1313, "Den of Nalorakk": 1311,
}


def level(item, source, slot):
    if source.startswith("-88:"):
        return simbis.CRAFTED_FORGED if slot in ("neck", "main_hand", "off_hand") else simbis.CRAFTED
    if source in simbis.LATE:
        return simbis.LAST_BOSSES
    return simbis.VENOMFORGED if slot in ("neck", "trinket", "main_hand", "off_hand") else simbis.BASE


def healers(items):
    """spec -> view -> [entry]"""
    source = {i: s for s, ids in simbis.SEASON["sources"].items() for i in ids}
    by_name = {items[i]["name"].lower(): i for i in source}
    raw = {}
    for number, line in enumerate(open(os.path.join(simbis.HERE, "healers.txt")), 1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        spec, view, guide, rest = line.split("|")
        spec = int(spec)
        cls, armor = HEALERS[spec]
        slots = {}
        for part in rest.split(";"):
            slot, value = part.split("=")
            picks = []
            for name in value.split("/"):
                piece = name.startswith("*")
                name = name.lstrip("*")
                base = 0
                if name.startswith("@"):
                    place = PLACES[name[1:]]
                    base = [i for i, s in source.items() if simbis.INV.get(items[i]["inv"]) == slot
                            and items[i]["cls"] == 4 and items[i]["sub"] == armor
                            and (s in place if isinstance(place, set) else s.split(":")[0] == str(place))]
                    if len(base) != 1:
                        sys.exit("healers.txt:%d: %s %s matches %s" % (number, slot, name, [items[b]["name"] for b in base]))
                    base = base[0]
                elif name:
                    if name.lower() not in by_name:
                        sys.exit("healers.txt:%d: unknown item %s" % (number, name))
                    base = by_name[name.lower()]
                    inv = simbis.INV.get(items[base]["inv"], "weapon")
                    if inv != (slot if slot not in ("main_hand", "off_hand") else "weapon"):
                        sys.exit("healers.txt:%d: %s is not for %s" % (number, name, slot))
                if piece:
                    lvl = level(None, source[base], slot) if base else simbis.BASE
                    picks.append((simbis.SETS[cls][slot], lvl, base))
                else:
                    picks.append((base, level(None, source[base], slot), 0))
            slots[slot] = picks
        raw.setdefault(spec, {}).setdefault(view, {})[guide] = slots
    out = {}
    for spec, views in raw.items():
        for view, guides in views.items():
            first = NEWEST.get(spec, "IV")
            order = [guides[g] for g in sorted(guides, key=lambda g: g != first)]
            entries = []
            for slot in dict.fromkeys(s for g in order for s in g):
                picks = next(g[slot] for g in order if slot in g)
                # a guide that names the item to convert beats one that only says "set piece"
                if picks[0][2] == 0 and slot in simbis.TIER:
                    for g in order:
                        if slot in g and g[slot][0][0] == picks[0][0] and g[slot][0][2]:
                            picks = g[slot]
                            break
                entries += [p + (None,) for p in picks]
                seen = {(p[0], p[2]) for p in picks}
                for g in order:
                    for p in g.get(slot, []):
                        vague = p[2] == 0 and any(p[0] == q[0] for q in picks)
                        if (p[0], p[2]) not in seen and not vague:
                            seen.add((p[0], p[2]))
                            entries.append(p + (-1,))
            out.setdefault(spec, {})[view] = dict(kind="guide", entries=entries)
    return out


def simulated(folder):
    out = {}
    for path in sorted(glob.glob(os.path.join(folder, "*.json"))):
        data = json.load(open(path))
        entries, best = [], {(g["id"], (g["base"] or {}).get("id", 0)) for g in data["gear"].values()}
        for g in data["gear"].values():
            stats = g["key"].split(":")[1] if ":" in g["key"] else None
            entries.append((g["id"], g["ilvl"], (g["base"] or {}).get("id", 0), None) + ((stats,) if stats else ()))
        seen = set(best)
        for slot, ranking in data["ranking"].items():
            if slot == "craft":
                continue
            for row in ranking:
                if row["loss"] > MAX_GAP:
                    break
                if row["loss"] <= 0:
                    row["loss"] = 0.01
                for i in row["items"]:
                    key = (i["id"], (i["base"] or {}).get("id", 0))
                    if key not in seen:
                        seen.add(key)
                        entries.append((i["id"], i["ilvl"], key[1], row["loss"]))
        out.setdefault(data["spec"], {})[data["view"]] = dict(kind="sim", entries=entries)
    return out


def lua(specs, now):
    rows = ["-- Written by tools/bis/build_db.py, do not edit. How the lists are made: docs/BIS.md",
            "local _, ns = ...", "ns.BISDATA = {", "    generated = %d," % now, "    specs = {"]
    for spec in sorted(specs):
        rows.append("        [%d] = {" % spec)
        for view in VIEWS:
            data = specs[spec].get(view)
            if not data:
                continue
            rows.append('            %s = { kind = "%s",' % (view, data["kind"]))
            for e in data["entries"]:
                gap = ", nil" if len(e) > 4 and e[3] is None else "" if e[3] is None else ", %g" % e[3]
                rows.append("                { %d, %d, %d%s%s }," % (e[0], e[1], e[2], gap, ', "%s"' % e[4] if len(e) > 4 else ""))
            rows.append("            },")
        rows.append("        },")
    return "\n".join(rows + ["    },", "}", ""])


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--simc", required=True)
    a.add_argument("--results", required=True)
    a.add_argument("--out", required=True)
    o = a.parse_args()
    items = simbis.load_items(o.simc)
    specs = healers(items)
    specs.update(simulated(o.results))
    open(o.out, "w", encoding="utf-8").write(lua(specs, int(time.time())))
    print("%d specs written" % len(specs))


if __name__ == "__main__":
    main()
