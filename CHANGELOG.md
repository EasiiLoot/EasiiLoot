# Changelog

Each `## vX.Y.Z` section is uploaded as the changelog of that version on CurseForge, so keep the heading format.

## v1.0.4

### New
- **Ctrl-click** an item in any list to try it on in the dressing room. **Shift-click** still links it in chat.
- After an update, EasiiLoot tells you once in chat what is new.
- **Version check:** if someone in your group or guild has a newer EasiiLoot, you get a notice in chat once per session.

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
