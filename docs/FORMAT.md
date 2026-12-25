# EasiiLoot data formats

## Import string (version 1)

```
RBDT1:<Base64( zlib( UTF-8 JSON ) )>
```

- Prefix `RBDT1:` = format version 1.
- Standard Base64 alphabet (URL-safe is accepted too). Line breaks and spaces are ignored.
- Compression: zlib (recommended). Deflate and gzip are detected as well, and so is uncompressed JSON (first byte `{`).
- Decoded in game with `C_EncodingUtil.DecodeBase64 / DecompressString / DeserializeJSON` (available since 11.1.5).

### Payload JSON

```jsonc
{
  "v": 1,                          // required
  "generatedAt": 1797117020,       // Unix time, optional
  "replace": false,                // true = delete all existing instances of this character first
  "character": {                   // all optional; without name the logged-in character is used
    "name": "Name", "realm": "Realm", "spec": "Frost Mage", "class": "MAGE",
    "equipped": { "finger1": [228888, 678] }   // slot -> [itemId, ilvl], for the "gear changed" warning
  },
  "reports": [
    {
      "reportId": "AbCdEf123",     // Raidbots report ID
      "kind": "raid",              // "raid" | "dungeon" | "bonus" -> selects the tab
      "source": "raid",            // only for kind "bonus": "raid" | "dungeon"
      "instanceId": 1296,          // required: Encounter Journal instance ID (same as Raidbots)
      "instanceName": "…",         // optional, otherwise EJ_GetInstanceInfo
      "difficulty": "raid-mythic", // Raidbots difficulty, e.g. raid-normal/heroic/mythic, mythic-plus-10
      "baseDps": 1000000.0,        // DPS (HPS for healers) of current gear (sim.players[0].collected_data.dps.mean)
      "metric": "dps",             // optional (dps/hps)
      "simmedAt": 1797110000,      // optional, from simbot.date; "data is X days old" warning
      "itemCount": 40,             // optional, loot pool size for the weekly plan
      "encounterItemCounts": { "2639": 8 }, // optional, pool size per boss
      "items": [
        {
          "itemId": 228888,        // required
          "sourceId": 193765,      // optional, set pieces from the Catalyst: the item that drops. Its secondary stats carry over
          "dps": 31000.0,          // required: gain = profileset.mean - baseDps
          "pct": 3.1,              // optional, otherwise dps / baseDps * 100
          "ilvl": 678, "slot": "finger2",
          "encounterId": 2639, "encounter": "Boss name",
          "name": "Item name",     // optional, the addon uses the in-game name
          "bonusIds": [10390, 6652] // optional, for exact tooltips and item level
        }
      ]
    }
  ]
}
```

Import rules: items with `dps <= 0` are dropped. Identical `itemId` + `encounterId` + `sourceId` (for example ring 1 / ring 2) is reduced to the best value. A report replaces existing data with the same `kind:instanceId:difficulty`; everything else is kept, so raid and M+ reports can be imported one after another.

## Raidbots `data.csv` pasted into the addon

`EasiiLoot/RaidbotsCSV.lua` turns the raw text of `/simbot/report/<id>/data.csv` into the payload above.

- Columns `name,dps_mean,…`; only the first two are used. The first row without `/` in the name is the character (baseline), item rows use the same name format as `data.json` (see below).
- Not in the file: spec, class, realm, gear, sim date, bonus IDs, item and instance names. The addon uses the logged-in character (the name must match), its active spec and current gear, and the import time. Without bonus IDs the item tooltip shows the base item; the simulated item level is listed separately.
- M+ rows do not name the dungeon (`instanceId <= 0`). The addon reads the loot lists of the current season's dungeons from the Encounter Journal and looks up the item, or the source item for catalyst rows. Items without a match are skipped and counted in the import message.
- The last field of a catalyst row is kept as `sourceId`. The addon adds it to the item link as modifier 64 (the client's own marker for the source item), so the tooltip shows the stats of the item that drops. Import strings from the Companion 1.2.0 do not contain it.
- Rows `-1/<dungeonInstanceId>/dungeon-mythic-weekly…` mark a bonus roll report. A bonus roll report without any dungeon row cannot be told apart from a raid vault report and is imported as raid.

## SavedVariables

File: `WTF/Account/<ACCOUNT>/SavedVariables/EasiiLoot.lua`

```lua
EasiiLootDB = {
  schema = 1,
  lastImported = "Name-Realm",
  profiles = {
    ["Name-Realm|Spec"] = {
      name = "Name", realm = "Realm", spec = "Frost Mage", class = "MAGE",
      updated = 1797117020,
      instances = {
        ["raid:1296:raid-mythic"] = {          -- key: kind:instanceId:difficulty
          kind = "raid", instanceId = 1296, difficulty = "raid-mythic",
          name = "…", reportId = "AbCdEf123", baseDps = 1000000, metric = "dps", simmedAt = 0,
          items = {
            { itemId = 228888, dps = 31000, pct = 3.1, ilvl = 678, slot = "finger2",
              encounterId = 2639, encounter = "Boss name", name = "…", bonusIds = { 10390 } },
          },
          -- bestPct/bestDps are computed by the addon on load
        },
      },
    },
  },
  ui = { pos = {...}, lastTab = "raid", lang = "en" },  -- managed by the addon
}
```

WoW reads SavedVariables only on login or `/reload` and overwrites the file on logout or reload. That is why the Companion does not write this file and only produces an import string.

## Mapping Raidbots `data.json` -> payload

- `simbot.simType` must be `"droptimizer"`.
- Baseline: `sim.players[0].collected_data.dps.mean`.
- Results: `sim.profilesets.results[]`. `name` is `instanceId/encounterId/difficulty/itemId/ilvl/enchantId/slot////catalystSourceId`, gain = `mean - baseline`.
- Names: `simbot.meta.itemLibrary[]` (items incl. `sources[]`) and `simbot.meta.instanceLibrary[]` (instances and encounters).
- M+ reports have `instanceId = -1`; the dungeon is taken from the item's `itemLibrary[].sources[]`.
- Negative `encounterId` (trash) is skipped.
- `bonusIds` come from `itemLibrary[].bonus_id`, matched by itemId + raw instanceId/encounterId of the row + difficulty + ilvl.
- Bonus roll reports: instance `-101`, difficulty `bonus-roll-…`. Dungeon rows look like `-1/<dungeonInstanceId>/dungeon-mythic-weekly10/<itemId>/<ilvl>`; the converter then sets `instanceId = <dungeonInstanceId>` and `encounterId = 0`.

## Mapping QE Live upgrade reports -> payload (healers)

Source: `https://questionablyepic.com/api/getUpgradeReport.php?reportID=<id>`, the endpoint QE Live's own report page uses. The link is `questionablyepic.com/live/upgradereport/<id>` (12 lowercase letters).

- The body is a JSON string that contains JSON again, so it is decoded twice. Unknown IDs return `{"status": "Report not found"}`.
- `results[]`: `item`, `level`, `dropLoc` (`Raid`/`Dungeon`, `Crafted` and `Delves` are skipped), `dropType`, `dropDifficulty`, `rawDiff` (HPS) -> `dps`, `percDiff` (already percent) -> `pct`. `metric` is `"hps"`.
- `dropType`: `max` (fully upgraded, default) or `drop` (item level as dropped) -> raid/dungeon tab, `bonus` -> bonus roll tab. Dungeon reports without `max` rows use `bonus`, which is the same track there.
- `dropDifficulty`: raid 0-3 = LFR, normal, heroic, mythic. Dungeon 0-7 = M0, +2, +4, +5, +6, +7, +8, +10. This index is defined by QE Live and has to be checked every season.
- `baseDps` is derived from `rawDiff / percDiff`. QE Live uses a typical HPS value per spec, so the percentage is the reliable number.
- The report has no boss. Boss and dungeon come from the Raidbots static data (`encounter-items.json`, `instances.json`), cached for 24 hours. Tier pieces have no boss of their own there: the token that lists the piece in `contains` does (the token with the fewest pieces, so not the any-slot curio). Raid items without any match are stored with `encounterId = 0`.
- `contentType` is the healing profile (raid or dungeon) used for **all** items. If a raid and a dungeon report are converted together, each tab uses the matching one.

### QE Live directly in the addon

`EasiiLoot/QELive.lua` converts the same report in game. The user pastes the link, opens the `getUpgradeReport.php` address in the browser and pastes the whole page back. Differences to `tools/raidbots_to_import.py`: always `max`, bosses and dungeons come from the Adventure Guide, and tier pieces from the `TIER` table, which has to be renewed every season (tokens in `encounter-items.json`, field `contains`). `content` (`Raid`/`Dungeon`) is stored per instance so that a raid report does not overwrite a matching dungeon report of about the same age.

## Group addon messages

Prefix `EasiiLoot`, channel PARTY / RAID / INSTANCE_CHAT. Each message is at most 240 characters.

| Message | Meaning |
|---|---|
| `H\|1\|spec\|class\|simTime\|keyMapId\|keyLevel` | Header. Key fields are optional (challenge map ID from `C_MythicPlus.GetOwnedKeystoneChallengeMapID`); older versions ignore them. |
| `D\|instanceId:pct*100,…` | Best gain per dungeon |
| `R\|encounterId:pct*100,…` | Best gain per raid boss |
| `E` | End of data |
| `Q` | Request data from the other members |

Data is sent on joining a group, after an import, on a spec change and when your own keystone changes, never during chat lockdown.

## Dungeon teleports

The teleport spell for each dungeon is mapped in `EasiiLoot/UI.lua` -> `PORTS` (key = Encounter Journal instance ID). Add new entries there for a new season.

## BiS lists

`EasiiLoot/BiSData.lua` is generated ([BIS.md](BIS.md)): `ns.BISDATA.specs[specId][view]` with `view` = `overall`, `mythicplus` or `raid`. Each list holds entries `{ itemId, item level, catalyst source, alternative }`. Catalyst source is the item to convert (0 = none). `alternative` is `true` for items that only the other guide recommends, best in slot items leave it out. Slot and drop location come from the game client. `EasiiLootDB.ui.bisView` holds the preferred view.
