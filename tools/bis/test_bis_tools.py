#!/usr/bin/env python3
"""Tests for the BiS lists: reading the guides, merging two of them, Lua output."""
import os
import pathlib
import tempfile
import unittest

import build_db


def merged(text, first="IV", spec=253, view="overall"):
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "guides.txt")
        pathlib.Path(path).write_text(text)
        guides = build_db.read(path)[spec][view]
    return build_db.merge([guides[g] for g in sorted(guides, key=lambda g: g != first)])


class Merge(unittest.TestCase):
    def test_newer_guide_decides(self):
        text = "253|overall|IV|neck=Aqirbane Reliquary\n253|overall|M|neck=Graft of the Domanaar\n"
        self.assertEqual(merged(text), [(268265, 344, 0, False), (251234, 341, 0, True)])
        self.assertEqual(merged(text, "M"), [(251234, 341, 0, False), (268265, 344, 0, True)])

    def test_set_pieces(self):
        # a boss names the item, a plain set piece takes it from the other guide
        want = [(271490, 344, 268231, False)]
        self.assertEqual(merged("253|overall|IV|shoulders=*@Coiled Altar\n"), want)
        self.assertEqual(merged("253|overall|IV|shoulders=*\n253|overall|M|shoulders=*Soulslither Spaulders\n"), want)
        self.assertEqual(merged("253|overall|IV|shoulders=*\n"), [(271490, 334, 0, False)])

    def test_off_hand_only_with_one_hander(self):
        text = "64|mythicplus|M|main_hand=Chillworn's Infusion Staff\n" \
               "64|mythicplus|IV|main_hand=Polished Lightwood Channeler;off_hand=Aln'hara Lantern\n"
        self.assertEqual([e[3] for e in merged(text, "M", 64, "mythicplus")], [False, True, True])

    def test_third_trinket_is_an_alternative(self):
        text = "253|overall|IV|trinket=Lightspire Core/Lustrous Golden Plumage/Font of Venomous Rage\n"
        self.assertEqual([e[3] for e in merged(text)], [False, False, True])

    def test_missing_ring_comes_from_the_other_guide(self):
        merged = build_db.merge([{"finger": [(1, 334, 0, ())]}, {"finger": [(1, 334, 0, ()), (2, 334, 0, ()), (3, 334, 0, ())]}])
        self.assertEqual(merged, [(1, 334, 0, False), (2, 334, 0, False), (3, 334, 0, True)])

    def test_same_as_overall(self):
        text = "253|overall|IV|neck=Aqirbane Reliquary;back=Silken Voodoo Drape\n" \
               "253|raid|IV|+overall;back=Amani Summoning Shawl\n"
        self.assertEqual([build_db.ITEMS[e[0]]["name"] for e in merged(text, view="raid")],
                         ["Aqirbane Reliquary", "Amani Summoning Shawl"])

    def test_mistakes_are_reported(self):
        for bad in ("neck=No Such Item", "neck=Silken Voodoo Drape", "chest=Hide of Pestilence", "chest=*@Vashnik"):
            with self.assertRaises(SystemExit, msg=bad):
                merged("253|overall|IV|%s\n" % bad)


class RealData(unittest.TestCase):
    def test_every_spec_has_three_full_lists(self):
        specs = build_db.lists()
        self.assertEqual(set(specs), set(build_db.SPECS))
        sets = {i for v in build_db.SEASON["sets"].values() for i in v.values()}
        for spec, views in specs.items():
            for view in build_db.VIEWS:
                best = [e for e in views[view] if not e[3]]
                self.assertIn(len(best), (15, 16), (spec, view))
                for item, _, base, _ in best:
                    place = build_db.SOURCE.get(base or item, "").split(":")[0]
                    if (base or item) in sets or place.startswith("-") or view == "overall":
                        continue
                    self.assertEqual(place in ("0", "1317", "1320", "1324"), view == "raid", (spec, view, item))

    def test_file_is_up_to_date(self):
        path = os.path.join(build_db.HERE, "../../EasiiLoot/BiSData.lua")
        old = pathlib.Path(path).read_text(encoding="utf-8")
        updated = int(old.split("generated = ")[1].split(",")[0])
        self.assertEqual(build_db.lua(build_db.lists(), updated), old)


if __name__ == "__main__":
    unittest.main()
