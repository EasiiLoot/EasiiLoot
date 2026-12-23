"""python3 tools/bis/test_collect.py – calculation and API walk with invented responses, no network."""
import re
import unittest
import collect as c


def gear(**kw):
    g = {s: 100 + i for i, s in enumerate(c.SINGLE)}
    g.update(FINGER_1=1, FINGER_2=2, TRINKET_1=3, TRINKET_2=4, MAIN_HAND=5)
    g.update(kw)
    return g


class FakeApi:
    calls = failed = 0

    def get(self, region, path, ns):
        if path.endswith("period/index"):
            return {"current_period": {"id": 1000}}
        if path.endswith("connected-realm/index"):
            return {"connected_realms": [{"href": "https://eu.api.blizzard.com/data/wow/connected-realm/509?namespace=x"}]}
        if path.endswith("mythic-leaderboard/index"):
            return {"current_leaderboards": [{"id": 7}]}
        if "/period/1000" in path:
            return {"leading_groups": [{"keystone_level": 20 + i % 3, "members": [
                {"profile": {"name": f"Tést{i}", "realm": {"slug": "r"}}, "specialization": {"id": 262}}]} for i in range(30)]}
        if "/period/999" in path:
            return None     # a missing board must not stop the run
        if "hall-of-fame" in path:
            return {"entries": [{"guild": {"name": "The Guild's", "realm": {"slug": "r"}}, "region": region}]}
        if path.endswith("/guild/r/the-guilds/roster"):
            return {"members": [{"character": {"name": f"R{i}", "level": 90, "realm": {"slug": "r"}}} for i in range(12)]
                    + [{"character": {"name": "Low", "level": 10, "realm": {"slug": "r"}}}]}
        if path.endswith("/equipment"):
            g = gear(HEAD=777) if "/r/r" in path else gear()
            return {"equipped_items": [{"slot": {"type": s}, "item": {"id": i}, "level": {"value": 334}} for s, i in g.items()]}
        m = re.search(r"/character/r/(.+)$", path)
        if m:
            assert "low" not in m.group(1)
            # one player has switched to another spec since the run
            return {"active_spec": {"id": 263 if m.group(1).endswith("st5") else 262}, "equipped_item_level": 300}
        raise AssertionError(path)


class Tests(unittest.TestCase):
    def test_most_worn(self):
        sh = c.shares([gear()] * 6 + [gear(HEAD=9, FINGER_1=2, FINGER_2=8, MAIN_HAND=6, OFF_HAND=7)] * 4)
        items = {i: p for i, p, _ in c.pick(sh, {})}
        self.assertEqual(items[100], 60)
        self.assertNotIn(9, items)
        self.assertEqual((items[2], items[1]), (100, 60))   # ring slots are interchangeable
        self.assertEqual(items[5], 60)
        self.assertNotIn(7, items)                          # no off hand next to a two-hander

    def test_overall_needs_both(self):
        r = c.build({"mythicplus": {1: [gear()] * 10, 2: [gear()] * 9}, "raid": {1: [gear(HEAD=9)] * 20}})
        self.assertEqual(sorted(r), [1])                    # spec 2 has too few players
        self.assertEqual(sorted(r[1]), ["mythicplus", "overall", "raid"])
        r = c.build({"mythicplus": {1: [gear()] * 10}, "raid": {}})
        self.assertEqual(sorted(r[1]), ["mythicplus"])

    def test_walk(self):
        c.REGIONS, c.RAID = ["eu"], "some-raid"
        s = c.collect(FakeApi())
        self.assertEqual(len(s["mythicplus"][262]), 29)
        self.assertEqual(len(s["raid"][262]), 12)
        lua = c.to_lua(c.build(s), 123)
        self.assertRegex(lua, r"\{777,100,334\}")
        self.assertNotRegex(lua.lower(), r"t.st\d")         # no character names


if __name__ == "__main__":
    unittest.main()
