# BiS database

`EasiiLoot/BiSData.lua` holds, per specialization, the item most top players wear in each slot. In the repository it is an empty placeholder. `tools/bis/collect.py` builds the real file from the official Battle.net API.

| List | Players |
|---|---|
| M+ | Best Mythic+ leaderboard runs of the last two weeks, up to 50 per spec |
| Raid | Characters of Hall of Fame guilds, highest item level first, up to 50 per spec |
| Overall | Mean of both shares |

Fewer than 10 players: no list. "BiS" therefore means "most worn at the top", not a simulation of your character.

## Running it

The workflow `BiS data` needs the repository secrets `BNET_CLIENT_ID` and `BNET_CLIENT_SECRET` from <https://develop.battle.net/access/clients>. The raid slug has a default in the workflow; the repository variable `BIS_RAID` overrides it for a new season. It leaves the file as an artifact for 30 days and publishes nothing.

Tests: `python3 tools/bis/test_collect.py`, `lua5.1 tools/test_bis.lua`.

## Rules from Blizzard's [Developer API Terms of Use](https://www.blizzard.com/en-us/legal/a2989b50-5f16-43b1-abec-2ae17cc09dd6/blizzard-developer-api-terms-of-use)

- The addon names Blizzard as the source of the data. Blizzard does not endorse EasiiLoot.
- Data is at most 30 days old. The addon stops showing an older database.
- Features using the data stay free and are not used for advertising.

## Privacy

The collector reads public character profiles (name, realm, spec, equipment) and keeps them in memory while it runs. Only item IDs, item levels and percentages are saved. The addon contains no player names and sends nothing to us. The data is provided "as is". Questions or requests: [Discord](https://discord.gg/kCBU3ZPDMb).
