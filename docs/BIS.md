# BiS lists

`EasiiLoot/BiSData.lua` holds three lists for each of the 40 specializations: overall, M+ (dungeon items only) and raid (raid items only). Crafted items count in all three.

The lists are compiled by hand from two public guides per spec: [Icy Veins](https://www.icy-veins.com/wow/) and [Method](https://www.method.gg/guides). Only the recommendation itself is used (which item in which slot), no text. The addon names both as the source.

## Rules

- If the guides disagree, the more recently updated one decides (`NEWEST` in `build_db.py`) and the other item is listed as an alternative.
- For set pieces the list names the item to convert at the Catalyst, if a guide does. If only one guide names it, that one counts.
- Not every Method guide has all three lists for this season. Those lists rest on Icy Veins alone. Outdated tables from an earlier season are left out.
- Items count fully upgraded: 334, neck, trinkets and weapons 341, The Coiled Altar and Ula'tek 344, crafted 331 or 337.

## Updating

1. Compare `tools/bis/guides.txt` with the guides and change what is different. The format is explained at the top of the file.
2. `python3 tools/bis/build_db.py` writes `EasiiLoot/BiSData.lua`. Unknown item names, wrong slots and wrong armor types stop it.
3. Tests: `python3 tools/bis/test_bis_tools.py`, `lua5.1 tools/test_bis.lua`.

`tools/bis/season.json` lists the items of the season by boss (from [Raidbots Static Data](https://www.raidbots.com/developers)), the class sets and the item levels. A new season needs a new file and new `PLACES`.
