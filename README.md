# EasiiLoot

**Raidbots Droptimizer results in World of Warcraft.** EasiiLoot shows your best expected upgrade for every dungeon, raid boss and bonus roll directly in game, so you know where to spend your keys and your time.

> Addon v1.1.0, Companion v1.3.0. Retail only. Questions, bugs and ideas: [EasiiLoot Discord](https://discord.gg/kCBU3ZPDMb).

## How it works

1. Run a [Raidbots](https://www.raidbots.com) Droptimizer for your raid and/or Mythic+ dungeons. Healers run the Upgrade Finder on [QE Live](https://questionablyepic.com/live/upgradefinder) instead.
2. Paste the report links into the **EasiiLoot Companion** (Windows app). It builds one import string and copies it for you.
3. In game: `/eloot import`, paste, **Import**.

The Companion never writes into your WoW folder. It only produces a string to copy.

**Without the Companion:** paste the report link into the import field. EasiiLoot shows you the address of the report's `data.csv`. Open it in your browser, copy the whole page and paste it into the same field. Do this once per report, logged in on the simmed character and spec, because the file names neither spec nor realm. QE Live links work the same way and already contain spec and realm.

## Features

- **Dungeons & Raids:** best upgrade per dungeon and per raid boss, sorted by gain, with item list, tooltip and shift-click links. Dungeon teleport buttons right next to each dungeon.
- **Bonus rolls:** separate tab for the Raidbots bonus roll Droptimizer.
- **BiS list:** the best items for your spec, built into the addon. They are compiled from public class guides (Icy Veins, Method). There are three lists per spec (overall, M+, raid); the settings decide which one marks items as BiS in the addon and in tooltips. The tab shows slot, source and what you still need. See [docs/BIS.md](docs/BIS.md).
- **Tooltips:** every item with a simulated upgrade shows "EasiiLoot expected upgrade +x %" everywhere (loot window, Adventure Guide, chat links, bags).
- **Group finder:** M+ and raid groups show your best upgrade for that dungeon or raid, with the items in the tooltip.
- **Loot rolls:** the roll window shows what the item is worth to you, the bonus roll window your best possible upgrade and the average.
- **Loot alerts:** a popup when an upgrade for you drops, for you or someone in your group, with a ready-to-send whisper.
- **Weekly plan:** average gain per drop and Great Vault expectation.
- **Group tab:** see who in your party or raid benefits most from each dungeon or boss, and which keys the group holds.
- **Owned items:** items you already have at the same or higher item level are greyed out or hidden.
- Profiles per character and spec, English and German UI, minimap button.

## Repository layout

| Path | What |
|---|---|
| `EasiiLoot/` | The addon. Copy this folder to `World of Warcraft/_retail_/Interface/AddOns/`. |
| `companion/` | EasiiLoot Companion, a portable Windows app (Go + WebView2). See [companion/BUILD.md](companion/BUILD.md). |
| `tools/` | `raidbots_to_import.py`, the Python reference implementation of the converter, plus test fixtures. |
| `docs/` | [Import format, SavedVariables and addon messages](docs/FORMAT.md). |

## Installation

Download the latest release from the [Releases](../../releases) page:

- **Addon:** unzip `EasiiLoot` into `World of Warcraft/_retail_/Interface/AddOns/`.
- **Companion:** `EasiiLoot-Companion.exe` is portable, no installer. It needs the Microsoft Edge WebView2 Runtime (preinstalled on Windows 10/11). Windows SmartScreen may warn because the file is not code-signed yet: *More info* → *Run anyway*.

## Commands

`/easiiloot` or `/eloot` opens the window.

| Command | Effect |
|---|---|
| `/eloot raid`, `/eloot dungeon`, `/eloot import`, `/eloot plan`, `/eloot group`, `/eloot settings` | Open a specific tab |
| `/eloot en`, `/eloot de` | Switch language |
| `/eloot bis` | Open the BiS list |
| `/eloot news` | Show what is new in this version |
| `/eloot minimap` | Toggle the minimap button |
| `/eloot discord` | Show the Discord invite link |
| `/eloot tooltip` | Toggle the tooltip line |
| `/eloot loot` / `/eloot testloot` | Toggle loot alerts / show a preview |
| `/eloot lfg` | Toggle the value in the group finder |
| `/eloot roll` / `/eloot testroll` | Toggle the value on loot rolls / show a preview |
| `/eloot owned` | Hide or show items you already own |
| `/eloot bonus` | Hide or show the bonus roll tab |
| `/eloot grouptest` | Add two local test members to the group tab |

## Without the Companion

`tools/raidbots_to_import.py` uses only the Python standard library and builds the same string:

```sh
python tools/raidbots_to_import.py https://www.raidbots.com/simbot/report/<RaidReportID> <MPlusReportID>
```

`tools/sample_import_string.txt` contains a string with made-up test data to try the UI.

## Releasing

Bump `## Version` in `EasiiLoot/EasiiLoot.toc` (and the Companion version in `companion/winres/winres.json` if it changed), commit, then push a matching tag, e.g. `git tag v1.0.1 && git push origin v1.0.1`. The [Release workflow](.github/workflows/release.yml) tests and builds both files and publishes them as a pre-release.

## Not affiliated

EasiiLoot is a fan project. It is not affiliated with or endorsed by Raidbots, QE Live or Blizzard Entertainment.

## License

[MIT](LICENSE)
