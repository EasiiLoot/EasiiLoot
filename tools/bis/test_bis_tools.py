#!/usr/bin/env python3
"""Tests without SimulationCraft: item pool rules, search and Lua output."""
import json
import os
import random
import tempfile
import unittest

import build_db
import simbis


def fake_items():
    """Every season item as a mail piece of the right slot would be too much; a few are enough."""
    def it(i, inv, cls=4, sub=0, stats=()):
        return dict(id=i, name="Item %d" % i, inv=inv, cls=cls, sub=sub, stats=set(stats))
    items = {i: it(i, 0) for v in simbis.SEASON["sources"].values() for i in v}
    items.update({i: it(i, 0, sub=3) for i in simbis.SETS[3].values()})
    items[268231] = it(268231, 3, sub=3, stats=(73, 49, 32))      # raid shoulders, The Coiled Altar
    items[251131] = it(251131, 3, sub=3, stats=(73, 40, 32))      # dungeon shoulders
    items[268246] = it(268246, 3, sub=2, stats=(73, 49, 32))      # leather, wrong armor
    items[268207] = it(268207, 15, cls=2, sub=2, stats=(3, 32))   # bow
    items[270175] = it(270175, 12, stats=(32,))                   # trinket for melee and hunters
    items[270162] = it(270162, 12, stats=(5,))                    # healer trinket
    items[244584] = it(244584, 9, sub=3, stats=(73, 24, 25))      # crafted bracers
    return items


class Pool(unittest.TestCase):
    def pool(self, view):
        return simbis.build_pool(fake_items(), "Hunter_Beast_Mastery", view)

    def test_views_split_by_source(self):
        keys = lambda v: {c.key for c in self.pool(v)["shoulders"]}
        self.assertEqual(keys("raid"), {"268231", "token"})
        self.assertEqual(keys("mythicplus"), {"251131"})
        self.assertEqual(keys("overall"), {"268231", "251131", "token"})

    def test_levels_and_catalyst(self):
        c = next(c for c in self.pool("raid")["shoulders"] if c.key == "268231")
        self.assertEqual((c.item["id"], c.ilvl, c.base["id"]), (271490, 344, 268231))
        self.assertIn("redirected_base_stats=268231", c.text)
        self.assertEqual(self.pool("mythicplus")["shoulders"][0].ilvl, 334)

    def test_usable_items(self):
        p = self.pool("raid")
        self.assertEqual([c.key for c in p["trinket"]], ["270175"])
        self.assertEqual([c.key for c in p["main_hand"]], ["268207"])

    def test_crafted_in_every_view(self):
        for v in ("raid", "mythicplus", "overall"):
            crafted = [c for c in self.pool(v)["wrists"] if c.embellished]
            self.assertEqual(len(crafted), 6)
            self.assertEqual(crafted[0].ilvl, 331)


class Weights(unittest.TestCase):
    def test_weights_add_up(self):
        for view, styles in simbis.STYLES.items():
            self.assertAlmostEqual(sum(styles.values()), 1, msg=view)


class FakeSim:
    """Scores gear by a hidden value per item instead of simulating it."""
    count, started = 0, 0

    def __init__(self, value):
        self.value = value

    def run(self, gear, sets, error):
        def total(g):
            n = sum(c.embellished for c in g.values() if c)
            return sum(self.value[c.key] for c in g.values() if c) - (1 if n > 2 else 0)
        return {n: 1 + total({**gear, **x}) - total(gear) for n, x in sets.items()}


class Search(unittest.TestCase):
    def test_finds_best_with_two_embellishments(self):
        def cand(key, emb=False):
            return simbis.Cand(key, dict(id=1, name=key), 334, "", "", emb)
        rnd, value, pool = random.Random(1), {}, {}
        for slot in ("neck", "main_hand", "finger", "trinket", "head"):
            pool[slot] = [cand("%s%d" % (slot, i)) for i in range(5)]
        pool["two_hand"] = [cand("staff%d" % i) for i in range(3)]
        for slot in simbis.CRAFT_SLOTS:
            pool[slot] = [cand("%s%d" % (slot, i)) for i in range(3)] + [cand("%sc%d" % (slot, i), True) for i in range(2)]
        for cands in pool.values():
            for c in cands:
                value[c.key] = rnd.random() / 100 + (0.02 if c.embellished else 0)
        simbis.log = lambda *a: None
        gear, _ = simbis.search(FakeSim(value), pool, "1", "1")
        for slot in ("neck", "main_hand", "head"):
            self.assertEqual(gear[slot].key, max(pool[slot], key=lambda c: value[c.key]).key)
        for slot in ("finger", "trinket"):
            best = sorted((c.key for c in pool[slot]), key=value.get)[-2:]
            self.assertEqual({gear[slot + "1"].key, gear[slot + "2"].key}, set(best))
        self.assertEqual(sum(c.embellished for c in gear.values()), 2)
        # a two-hander that beats both hands together replaces them
        value["staff1"] = 1
        gear, _ = simbis.search(FakeSim(value), pool, "1", "1")
        self.assertEqual(gear["main_hand"].key, "staff1")
        self.assertNotIn("off_hand", gear)

    def test_equal_items_do_not_flip(self):
        """Items that differ by less than the noise keep their place."""
        rnd, lines = random.Random(2), []

        class Noisy(FakeSim):
            def run(self, gear, sets, error):
                return {n: v + rnd.uniform(-0.0004, 0.0004) for n, v in super().run(gear, sets, error).items()}
        pool = {s: [simbis.Cand("%s%d" % (s, i), dict(id=1, name=s), 334, "", "", False) for i in range(6)]
                for s in ("neck", "main_hand", "finger", "trinket", "head")}
        value = {c.key: 0.0 for cands in pool.values() for c in cands}
        value["neck3"] = 0.01
        simbis.log = lambda *a: lines.append(a[0])
        gear, _ = simbis.search(Noisy(value), pool, "1", "1")
        self.assertEqual(gear["neck"].key, "neck3")
        self.assertTrue([x for x in lines if x.startswith("round")][-1].endswith("stable"))

    def test_pools_of_all_specs(self):
        """Needs the item data of a SimulationCraft checkout: SIMC=<path>."""
        if not os.environ.get("SIMC"):
            self.skipTest("SIMC not set")
        items = simbis.load_items(os.environ["SIMC"])
        for spec, (_, _, _, _, _, layout) in simbis.SPECS.items():
            for view in ("raid", "mythicplus", "overall"):
                pool = simbis.build_pool(items, spec, view)
                need = set(simbis.TIER) | {"neck", "back", "wrists", "waist", "feet", "finger", "trinket", "main_hand"}
                if layout not in ("main", "either"):
                    need.add("off_hand")
                self.assertLessEqual(need, set(pool), (spec, view))


class Output(unittest.TestCase):
    def test_simulated_list(self):
        def item(i, base=None):
            return dict(id=i, name="", ilvl=334, source="", key=str(i), base=base and dict(id=base, name=""))
        with tempfile.TemporaryDirectory() as d:
            json.dump(dict(spec=253, view="raid", gear=dict(neck=item(1), head=item(2, 3)),
                           ranking=dict(neck=[dict(items=[item(1)], loss=0), dict(items=[item(4)], loss=0.12),
                                              dict(items=[item(5)], loss=0.9)], craft=[dict(items=[item(6)], loss=0)])),
                      open(os.path.join(d, "a.json"), "w"))
            entries = build_db.simulated(d)[253]["raid"]["entries"]
        self.assertEqual(entries, [(1, 334, 0, None), (2, 334, 3, None), (4, 334, 0, 0.12)])
        text = build_db.lua({253: dict(raid=dict(kind="sim", entries=entries))}, 5)
        self.assertIn("{ 2, 334, 3 },", text)
        self.assertIn("{ 4, 334, 0, 0.12 },", text)

    def test_healer_lines_are_complete(self):
        seen = {}
        for line in open(os.path.join(simbis.HERE, "healers.txt")):
            if line.strip() and not line.startswith("#"):
                spec, view, guide, rest = line.strip().split("|")
                seen.setdefault(int(spec), set()).add(view)
                slots = dict(p.split("=") for p in rest.split(";"))
                self.assertEqual(len(slots["finger"].split("/")), 2)
                self.assertEqual(len(slots["trinket"].split("/")), 2)
                self.assertGreaterEqual(len(slots), 12)
        self.assertEqual(seen, {s: {"overall", "raid", "mythicplus"} for s in build_db.HEALERS})


if __name__ == "__main__":
    unittest.main()
