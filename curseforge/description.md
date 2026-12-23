# EasiiLoot

See your Raidbots Droptimizer or QE Live results in game. EasiiLoot shows the best expected upgrade for every Mythic+ dungeon, raid boss and bonus roll, so you know which key to run and which boss matters for you this week.

## How it works

1. Run a [Raidbots](https://www.raidbots.com) Droptimizer for your raid and/or Mythic+ dungeons. Healers run the Upgrade Finder on [QE Live](https://questionablyepic.com/live/upgradefinder) instead.
2. In game, log in on the character you simmed, switch to that spec, type `/eloot import` and paste the report link. EasiiLoot shows you the address of the page to copy.
3. Open that address in your browser, copy the whole page (Ctrl+A, Ctrl+C), paste it into the same field and click **Import**.

**Prefer an app?** The **EasiiLoot Companion** for Windows turns several report links into one import string and copies it for you. It never touches your WoW folder. Get it from the [GitHub releases](https://github.com/EasiiLoot/EasiiLoot/releases). The repository also has a Python script that builds the same string.

## Features

- **Dungeons and raids:** best upgrade per dungeon and per raid boss, sorted by gain. Expand a row to see every item with its DPS gain, use the tooltip or shift-click to link it. Each dungeon has a teleport button if you know the spell.
- **Bonus rolls:** a separate tab for the Raidbots bonus roll Droptimizer.
- **BiS lists:** the best items for all 40 specs, compiled from public class guides (Icy Veins, Method), with three lists per spec (overall, M+, raid). See where each item drops and what you still need.
- **Group finder:** M+ and raid groups show your best upgrade for that dungeon or raid.
- **Loot rolls:** the roll window shows what the item is worth to you, the bonus roll window your best possible upgrade and the average.
- **Tooltips:** items with a simulated upgrade show "EasiiLoot expected upgrade +x %" in the loot window, the Adventure Guide, chat links and your bags.
- **Loot alerts:** when an upgrade for you drops, for you or for someone in your group, a small window lists it with a ready-made whisper to ask for a trade.
- **Weekly plan:** average gain per drop for each dungeon and raid, plus what to expect from the Great Vault.
- **Group tab:** shows who in your party benefits most from each dungeon or boss, and which keystones the group holds. Works for everyone in the group who runs EasiiLoot.
- **Owned items:** items you already have at the same or higher item level are greyed out or hidden.
- Profiles per character and spec, 7 color themes, English and German UI, minimap button.

## Commands

`/eloot` (or `/easiiloot`) opens the window.

| Command | What it does |
|---|---|
| `/eloot import` | Open the import tab |
| `/eloot raid`, `/eloot dungeon`, `/eloot plan`, `/eloot group` | Open a tab |
| `/eloot bis` | Open the BiS lists |
| `/eloot settings` | Open the settings |
| `/eloot en`, `/eloot de` | Switch the language |
| `/eloot minimap` | Show or hide the minimap button |
| `/eloot discord` | Show the Discord invite link |
| `/eloot testloot` | Preview the loot alert window |

## Good to know

- Retail only.
- The data is only as fresh as your last sim. EasiiLoot warns you when your equipped gear has changed since then.
- The Companion is not code-signed yet, so Windows SmartScreen may warn the first time. Click *More info*, then *Run anyway*.

## Feedback, Discord and source

Bug reports and ideas are welcome on [GitHub Issues](https://github.com/EasiiLoot/EasiiLoot/issues) or on the [EasiiLoot Discord](https://discord.gg/kCBU3ZPDMb). EasiiLoot is open source under the MIT license.

EasiiLoot is a fan project and is not affiliated with or endorsed by Raidbots, QE Live or Blizzard Entertainment.
