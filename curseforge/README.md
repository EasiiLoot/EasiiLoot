# CurseForge project page

Texts for the CurseForge project. Paste them by hand in the CurseForge authors console; nothing here is uploaded automatically.

| Field | Value |
|---|---|
| Name | EasiiLoot |
| Summary | Raidbots Droptimizer and QE Live results in game, no extra app needed: your best upgrade for every dungeon, raid boss and bonus roll. |
| Main category | Data Export (also: Boss Encounters, Dungeons & Raids, Tooltip) |
| License | MIT License |
| Source | https://github.com/EasiiLoot/EasiiLoot |
| Issues | https://github.com/EasiiLoot/EasiiLoot/issues |
| Discord | https://discord.gg/kCBU3ZPDMb |
| Description | [description.md](description.md) (choose Markdown as the editor format) |

## Automatic uploads

`.github/workflows/release.yml` uploads the addon to CurseForge when a tag `v1.0.0` or later is pushed (`v0.*` tags only create the GitHub pre-release). It needs two settings in the GitHub repository (Settings → Secrets and variables → Actions):

- Secret `CF_API_KEY`: an API token from https://legacy.curseforge.com/account/api-tokens
- Variable `CF_PROJECT_ID`: the project ID shown on the CurseForge project page ("About Project")

Without them the CurseForge step is skipped. The package contents are defined in `/.pkgmeta`, the changelog comes from the matching `## vX.Y.Z` section in `/CHANGELOG.md`.
