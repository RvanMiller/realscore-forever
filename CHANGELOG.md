# Changelog

All notable changes to RealScore. Versions follow [semantic versioning](https://semver.org).

## 0.1.0-beta.1 (2026-12-04)

First version, for World of Warcraft: Forever (Interface 16001).

### Added

- RealScore: gear rated with stat weights for every class and talent tree. The spec is the talent tree with the most points.
- Gear Rank: 0–5 stars for gear milestones. Hit cap (8% melee and ranged, 17% spells) for damage dealers and tanks, and crit immunity (440 defense) for tanks. Your own rank uses the game's totals; other players' add their talents' hit and defense.
- Traditional GearScore (GearScoreLite formula), which can be turned off.
- Scores on the character sheet, in player tooltips and in item tooltips (with the gain or loss against what you wear).
- Scoring other players by inspecting them on mouseover or with `/rscore score target`.
- Score sharing between RealScore users in your group and guild.
- Your own stat weights and Gear Rank targets per spec (`/rscore weight`, `/rscore cap`).
- Settings page under Options → AddOns → RealScore.
- Commands: `score`, `rank`, `stats`, `item`, `weights`, `weight`, `cap`, `toggle`, `gs`, `options`, `debug`, `diag`, `version`.

### Fixed during development

- The game's inspect window could show empty gear slots: RealScore released the inspect data before the window had read it.
