# Changelog

Each `## vX.Y.Z` section is uploaded as the changelog of that version on CurseForge, so keep the heading format.

## v1.1.4

### Changed
- **BiS lists updated (December 30):** Method has updated its guides more recently than Icy Veins for every spec, so its picks now come first and the Icy Veins picks are listed as alternatives where they differ. About one in seven BiS items changes. Lists that Method does not have still come from Icy Veins.
- Survival Hunter (trinket, head, weapon) and Enhancement Shaman (head) follow the current Method lists.

## v1.1.3

### Fixed
- **Set pieces you own:** the same set piece can have different stats, depending on the item it was made from at the Catalyst. The BiS list, the weekly plan and tooltips now only show a set piece as owned if you have the version with those stats. Before, the BiS piece and its alternative were both marked as owned.

## v1.1.2

### Fixed
- **Weekly plan:** items you already have at the same or a higher item level no longer count as upgrades. This affects dungeons, raid bosses, the best bonus roll and the Great Vault values.

## v1.1.1

- Set pieces from the Catalyst show the stats of the item that drops in that dungeon or raid, instead of the same default stats everywhere. The tooltip also names that item.
- Set pieces are only marked as BiS where the item with the right stats drops.
- Please import your Raidbots reports again to get the correct stats. Import strings from the Companion app do not contain the needed information, use the import in game.

## v1.1.0

### New
- **Import without the Companion:** paste a Raidbots report link into the import tab and EasiiLoot shows you which page to copy. No app needed, on any system. Import strings from the Companion 1.2 keep working, there is no new Companion version.
- **QE Live for healers:** import your Upgrade Finder report from QE Live the same way. Healers see HPS instead of DPS.
- **BiS lists:** a new tab with the best items for all 40 specs, compiled from public class guides (Icy Veins, Method). There are three lists per spec: overall, M+ and raid. Pick the one you follow in the settings. Its items are marked in the addon and in tooltips. Open it with `/eloot bis`.
- **Group finder:** M+ and raid groups show your best upgrade for that dungeon or raid. The tooltip lists the items and their type.
- **Loot rolls:** the roll window shows what the item is worth to you. The bonus roll window shows your best possible upgrade and the average. `/eloot testroll` shows a preview.
- **What's new window:** after an update, a small window lists the new features once per account. It waits until you are out of combat and out of instances. `/eloot news` opens it again.

### Changed
- Item tooltips in the addon show the simmed item level instead of the base version.
- A character without imported data no longer shows the values of another character. You can still pick one in the menu at the bottom left.

## v1.0.4

- Minor bug fixes.

## v1.0.3

### Fixed
- **Loot popup:** bonus rolls and other soulbound extras from other players no longer show up after a boss with group loot. If the boss has a loot roll window, only the items from that window count.

## v1.0.2

### Fixed
- **Loot popup:** items you get from a trade, an upgrade or the Catalyst no longer show up as "ask for trade". Only real drops inside instances count.
- **Gear changed warning:** no longer reports changed slots when Raidbots simmed your equipped gear upgraded. A slot only counts as changed if the item is different or now has a higher item level than in the sim.

## v1.0.0

First release on CurseForge.

### New
- **Discord link:** the import tab now has a Community card with the EasiiLoot Discord invite. Click the field and copy it with Ctrl+C. `/eloot discord` shows the link as well.

## v0.10.1

### New
- **Settings menu:** open it with **Settings** in the bottom right of the window or with `/eloot settings`.
- **7 color themes**, each with a matching logo.
- Options for window size, minimap button, loot popup, item tooltip, sounds, the outdated data warning, the bonus roll tab and group sharing.

### Fixed
- The boss column no longer overlaps the DPS values.
- Correct indentation in the raid list.
- The mouse wheel now scrolls about 3 rows at a time.
- Long item and boss names wrap instead of being cut off.

## v0.9.2

### Fixed
- Loot popup: a new drop no longer overwrites the previous one, so the trade whisper always goes to the right player.
- Bonus roll loot from other players no longer shows up in the popup (it is soulbound).

### Changed
- The loot popup is now a small window that collects all drops of the encounter, sorted by upgrade. Rows can be closed one by one and disappear after 3 minutes.
- New command `/eloot testloot` shows test drops.
