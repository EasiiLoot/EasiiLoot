#!/usr/bin/env python3
"""Writes EasiiLoot/BiSData.lua from guides.txt.

  build_db.py [--out <BiSData.lua>] [--updated YYYY-MM-DD]

Entry in the Lua file: { item id, item level, id of the item to convert at the
Catalyst (0 = none), true if it is only an alternative }.
"""
import argparse
import calendar
import json
import os
import pathlib
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SEASON = json.loads(pathlib.Path(HERE, "season.json").read_text(encoding="utf-8"))
ITEMS = {int(i): dict(name=n, slot=s, armor=a) for i, (n, s, a) in SEASON["items"].items()}
SOURCE = {i: s for s, ids in SEASON["sources"].items() for i in ids}
BY_NAME = {ITEMS[i]["name"].lower(): i for i in SOURCE}
LEVELS = SEASON["levels"]
LATE = {"1320:2883", "1320:2895"}          # The Coiled Altar, Ula'tek
TIER = ("head", "shoulders", "chest", "hands", "legs")
VIEWS = ("overall", "mythicplus", "raid")
SPECS = {}   # spec id -> (class id, armor)
for _cls, _armor, _ids in (
        (1, 4, (71, 72, 73)), (2, 4, (65, 66, 70)), (3, 3, (253, 254, 255)), (4, 2, (259, 260, 261)),
        (5, 1, (256, 257, 258)), (6, 4, (250, 251, 252)), (7, 3, (262, 263, 264)), (8, 1, (62, 63, 64)),
        (9, 1, (265, 266, 267)), (10, 2, (268, 269, 270)), (11, 2, (102, 103, 104, 105)),
        (12, 2, (577, 581, 1480)), (13, 3, (1467, 1468, 1473))):
    SPECS.update({i: (_cls, _armor) for i in _ids})
# The newer guide decides where two guides differ, the other item becomes the
# alternative. Checked on 30 Dec 2026: Method is newer for every spec.
NEWEST = {i: "M" for i in SPECS}
PLACES = {
    "Coiled Altar": "1320:2883", "Ula'tek": "1320:2895", "Kith'ix": "1324:2896", "Nek'zali": "1320:2888",
    "Vashnik": "1320:2882", "Sszorak": "1320:2871", "Twin Fangs": "1320:2887", "Nymrissa Wavecaller": "1317:2849",
    "Temple of Sethraliss": "1030", "Kings' Rest": "1041", "Ruby Life Pools": "1202", "Murder Row": "1304",
    "The Blinding Vale": "1309", "Den of Nalorakk": "1311", "Voidscar Arena": "1313", "Altar of Fangs": "1322",
}
ALIAS = {"The Coiled Altar": "Coiled Altar", "Nek'zali the Soulcoiler": "Nek'zali"}


class GuideError(Exception):
    pass


def level(item, slot):
    source, forged = SOURCE[item], slot in ("neck", "trinket", "main_hand", "off_hand")
    if source.startswith("-88:"):
        return LEVELS["crafted_forged" if forged and slot != "trinket" else "crafted"]
    if source in LATE:
        return LEVELS["last_bosses"]
    return LEVELS["forged" if forged else "base"]


def dropped_at(place, slot, armor):
    """Items of this slot and armor type from a boss or dungeon."""
    place = PLACES[ALIAS.get(place, place)]
    return [i for i, s in SOURCE.items() if ITEMS[i]["slot"] == slot and ITEMS[i]["armor"] == armor
            and (s == place or s.split(":")[0] == place)]


def pick(name, slot, spec):
    """One item of a guide -> (item id, item level, catalyst source, possible sources)"""
    cls, armor = SPECS[spec]
    piece, name = name.startswith("*"), name.lstrip("*")
    options = []
    if name.startswith("@"):
        options = dropped_at(name[1:], slot, armor)
        if not options:
            raise GuideError("%s: nothing drops at %s" % (slot, name[1:]))
        item = options[0] if len(options) == 1 else 0
    elif name:
        item = BY_NAME.get(name.lower())
        if not item:
            raise GuideError("unknown item %s" % name)
        want = "weapon" if slot in ("main_hand", "off_hand") else slot
        if ITEMS[item]["slot"] != want or ITEMS[item]["armor"] not in (0, armor):
            raise GuideError("%s is not for %s" % (name, slot))
    else:
        item = 0
    if not piece:
        return item, level(item, slot), 0, ()
    return SEASON["sets"][str(cls)][slot], level(item, slot) if item else LEVELS["base"], item, tuple(options)


def read(path):
    """spec -> view -> guide -> slot -> [pick]"""
    raw = {}
    for number, line in enumerate(pathlib.Path(path).read_text(encoding="utf-8").splitlines(), 1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        spec, view, guide, rest = line.split("|")
        spec, slots = int(spec), {}
        try:
            for part in rest.split(";"):
                if part.startswith("+"):
                    slots.update(raw[spec][part[1:]][guide])
                    continue
                slot, value = part.split("=")
                slots[slot] = [pick(name, slot, spec) for name in value.split("/")]
        except (GuideError, KeyError, ValueError) as err:
            sys.exit("%s:%d: %s" % (os.path.basename(path), number, err))
        raw.setdefault(spec, {}).setdefault(view, {})[guide] = slots
    return raw


def merge(order):
    """Guides, newest first -> [(item id, item level, catalyst source, alternative)]"""
    entries, seen = [], set()

    def add(p, alternative):
        if (p[0], p[2]) not in seen:
            seen.add((p[0], p[2]))
            entries.append((p[0], p[1], p[2], alternative))

    for slot in dict.fromkeys(s for g in order for s in g):
        # The newest guide's two-hander leaves no room for the other guide's off-hand.
        picks = next(g[slot] for g in order if slot in g)
        if slot == "off_hand" and slot not in order[0] and "main_hand" in order[0]:
            picks = []
        if slot in TIER and picks and not picks[0][2]:
            # A guide that names the item to convert beats one that only says "set piece".
            for g in order:
                other = g.get(slot, [(0, 0, 0, ())])[0]
                if other[0] == picks[0][0] and other[2] and (not picks[0][3] or other[2] in picks[0][3]):
                    picks = [other]
                    break
        room = 2 if slot in ("finger", "trinket") else 1
        if picks and len(picks) < room:
            # A guide may name only one ring, the next guide fills the second place.
            spare = [p for g in order for p in g.get(slot, []) if p[0] not in {q[0] for q in picks}]
            picks = picks + spare[:room - len(picks)]
        for n, p in enumerate(picks):
            add(p, n >= room)
        for g in order:
            for p in g.get(slot, []):
                if p[2] or p[0] not in {q[0] for q in picks}:
                    add(p, True)
    return entries


def lists(path=os.path.join(HERE, "guides.txt")):
    out = {}
    for spec, views in read(path).items():
        first = NEWEST.get(spec, "IV")
        for view, guides in views.items():
            out.setdefault(spec, {})[view] = merge([guides[g] for g in sorted(guides, key=lambda g: g != first)])
    return out


def lua(specs, updated):
    rows = ["-- Written by tools/bis/build_db.py, do not edit. How the lists are made: docs/BIS.md",
            "local _, ns = ...", "ns.BISDATA = {", "    generated = %d," % updated, "    specs = {"]
    for spec in sorted(specs):
        rows.append("        [%d] = {" % spec)
        for view in VIEWS:
            if view in specs[spec]:
                rows.append("            %s = {" % view)
                rows += ["                { %d, %d, %d%s }," % (*e[:3], ", true" if e[3] else "") for e in specs[spec][view]]
                rows.append("            },")
        rows.append("        },")
    return "\n".join(rows + ["    },", "}", ""])


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--out", default=os.path.join(HERE, "../../EasiiLoot/BiSData.lua"))
    a.add_argument("--updated", default=time.strftime("%Y-%m-%d"), help="day the guides were last checked")
    o = a.parse_args()
    specs = lists()
    text = lua(specs, calendar.timegm(time.strptime(o.updated, "%Y-%m-%d")))
    pathlib.Path(o.out).write_text(text, encoding="utf-8", newline="\n")
    print("%d specs written" % len(specs))


if __name__ == "__main__":
    main()
