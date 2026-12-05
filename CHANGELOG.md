# Changelog

All notable changes to RealScore. Versions follow [semantic versioning](https://semver.org).

## Unreleased

### Added

- Hold Alt for more details. Player tooltips list each Gear Rank milestone (hit cap, crit immunity) with its progress and how the amount adds up (gear, talents, base, and for yourself enchants and buffs), as `/rscore rank` does. The character sheet breakdown lists every weighted stat as amount x weight = points. The key can be changed to Shift or Ctrl on the settings page.

### Changed

- Player tooltips show scores sooner:
  - Gear is checked for loaded items every 0.1 s instead of every 0.5 s.
  - Scores no longer wait for a second inspect when another class's talent descriptions haven't loaded. RealScore and GearScore show right away, and Gear Rank stars follow on a later hover.
  - Moving the mouse off a player no longer throws away an inspect that is still loading, when the player is also a group member, your target or focus, or has a nameplate.
  - Hovering a player shortly after another inspect now inspects them once allowed, instead of waiting for the next hover.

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
