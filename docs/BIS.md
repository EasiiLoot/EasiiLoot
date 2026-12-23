# BiS lists

`EasiiLoot/BiSData.lua` holds three lists per specialization: overall, M+ (dungeon items only) and raid (raid items only). Crafted items count in all three.

| Specs | How the list is made |
|---|---|
| 24 damage and 5 tank specs | Simulated with [SimulationCraft](https://github.com/simulationcraft/simc) by `tools/bis/simbis.py` |
| 7 healer specs | Compiled from public class guides in `tools/bis/healers.txt`, because SimulationCraft does not simulate healing |
| Balance, Devastation, Augmentation, Guardian | No list yet: SimulationCraft has no profile for them this season |

## Simulated lists

- Starting point is SimulationCraft's own profile of the spec: talents, enchants, gems and consumables stay as they are. The M+ simulation uses a Mythic+ talent build from a public guide.
- Fights last five minutes. Raid list: half one target (`Patchwerk`), half a boss with adds (`HecticAddCleave`). M+ list: `DungeonSlice`. Overall list: half raid, half dungeon. One target alone would favour stats that are worth little as soon as adds appear, for example haste for Beast Mastery.
- Items count fully upgraded: 334, neck, trinkets and weapons 341, The Coiled Altar and Ula'tek 344, crafted 331 or 337.
- Head, shoulders, chest, hands and legs are always the class set. The tool compares which item to convert at the Catalyst, since the set piece keeps its stats.
- At most two crafted items with an embellishment: Arcanoweave Lining on armor, Hunter's Ritual Stone on weapons and off-hands. Other embellishments are not compared.
- One slot after another is optimised until nothing changes, rings and trinkets as pairs. The first round sorts out weak items, the later ones simulate the six closest again with 0.1 % error (dungeons 0.17 %). After the first round an item is only replaced by one that is more than 0.15 % better, because many items are equal within the accuracy. Items up to 0.3 % behind are listed as "nearly as good".
- Trash drops with random stats are left out, nobody can farm them deliberately.
- Tanks are ranked by damage, not by survival.

## Healer lists

Two guides per spec: [Icy Veins](https://www.icy-veins.com/wow/) and [Method](https://www.method.gg/guides). Only the recommendation itself is used, no text. If they disagree, the more recently updated guide decides and the other item is listed as an alternative. The file is edited by hand after a new patch.

## Building the file

```
python3 tools/bis/simbis.py --simc <checkout with built engine/simc> --spec Hunter_Beast_Mastery \
    --profile <checkout>/profiles/MID2/MID2_Hunter_Beast_Mastery.simc --view raid --out results/bm-raid.json
python3 tools/bis/build_db.py --simc <checkout> --results results --out EasiiLoot/BiSData.lua
```

The workflow `BiS data` does the same on GitHub whenever `tools/bis/run.json` changes. That file names the specs to simulate and their Mythic+ talents. The result is an artifact, nothing is committed or released.

SimulationCraft (GPL-3) is only run as a program. No code, profile or action list of it is part of this repository or the addon.

`tools/bis/season.json` lists the items of the season by boss (from [Raidbots Static Data](https://www.raidbots.com/developers)). A new season needs a new file, new set piece IDs and new item levels in `simbis.py`.

Tests: `python3 tools/bis/test_bis_tools.py`, `lua5.1 tools/test_bis.lua`.
