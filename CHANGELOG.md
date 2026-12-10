# Changelog

All notable changes to RealScore. Versions follow [semantic versioning](https://semver.org).

## 1.0.0 (2026-12-10)

The first stable release. It has everything from the 0.1.0 betas below, and it is published as a release on CurseForge, so the CurseForge app finds and installs it without opting into betas. Weights keep being tuned from the debug data players share (`/rscore export`).

### Changed

- RealScore has a star icon in the AddOns list.
- The README now has screenshots, and planned work has moved to [ROADMAP.md](https://github.com/RvanMiller/realscore-forever/blob/main/ROADMAP.md).

## 0.1.0-beta.9 (2026-12-10)

To test: `/realscore rank target` on a tank with a defense enchant (bracers or neck) should count it in the Crit immunity milestone's gear part. `/realscore score target items` should list every enchant with its stats, and say which enchants hadn't loaded if any. On a healer, `/realscore rank` should show Healing readiness with a percent, and `/realscore diag healer` the model's numbers next to the game's: please send those for each healer class.

### Added

- Healing readiness, a new milestone for healers (experimental). It estimates how much your gear lets you heal over a 5-minute boss fight, counting healing power, Intellect, Spirit (with Meditation, Reflection, Mindfulness or Reverence) and MP5, and compares it with your class's best pre-raid gear. The star comes at 85%. Hold the details key to see the healing and how you compare with the raid gear known so far. Healers now have 2 stars. Feedback welcome: does it match who is ready to raid?

### Fixed

- Other players' enchants are counted again. An enchant often loads a moment after its item, and RealScore didn't wait for it, so about two in three enchants were missed: their stats (a defense enchant on a tank's bracers, for example) didn't count toward scores or milestones. RealScore now waits for them like it waits for items, and the score and rank commands say when one still couldn't be read.
- Enchants whose wording RealScore didn't know are now read: "Damage Spells", school damage ("Nature Damage +20"), and "rating" wordings such as "Defense Rating".
- An enchant's hit, crit, defense, dodge, parry and block now add up with the same stats from items in `/realscore stats`, instead of showing as a separate line.

## 0.1.0-beta.8 (2026-12-09)

To test: `/realscore weights` on a tank should show a scale of 0.69, on a healer 0.83 and on a caster 1.18, and on melee and ranged 1. A Feral Druid's tooltip score should rise noticeably, and a Combat Rogue's drop slightly.

### Changed

- Scores now compare across roles. Players with equally good gear used to score very differently by role: tanks highest, then healers, casters lowest. Each role's scores are now scaled, from 779 players' inspected gear: tanks × 0.69, healers × 0.83, casters × 1.18. Melee and ranged are unchanged. `/realscore weights` shows your spec's scale. Scores shared by RealScore 0.1.0-beta.6 and earlier aren't scaled yet, so they can differ from an inspect until those players update.
- Combat Rogues' off-hand weapon DPS now counts 0.6 of the main hand's (1.8, down from 2.2), as for Fury Warriors: Sinister Strike and finishers use the main hand only.
- Feral Druids' weapon DPS now counts much more (2.5, up from 1.0). In WoW Forever, cat and bear attacks use the weapon's damage, so the weapon is a big part of a Feral's damage.

### Fixed

- The inspect log no longer saves players whose inspect returned no gear at all.

## 0.1.0-beta.6 (2026-12-09)

To test: a "Help improve RealScore?" dialog appears a few seconds after login. Say yes, hover over a few players, then `/rscore export`. The window should show an export string and counts. "I sent this" should empty `/rscore log` and `/rscore unknowns`, while Close should keep them.

### Added

- Help tune RealScore by sharing debug data. The first time you log in, RealScore asks whether it may collect the gear, talents and scores of players you inspect, and item stats and enchants it can't read yet. Change your answer any time on the settings page or with `/rscore telemetry on|off`. The data stays on your computer: `/rscore export` (or "Share data..." on the settings page) shows it as text to copy and send, and nothing leaves unless you do that. Exports never include player names, guilds or GUIDs. Click "I sent this" after sending, so the next export only has new data. With enough to share, RealScore reminds you at most once a day, when you are in an inn or a city.

## 0.1.0-beta.5 (2026-12-09)

To test: on a Hunter with Survival Tactics, `/realscore diag` should show no hit from it, and the hit cap milestone should count only gear and other talents.

### Fixed

- Survival Tactics (Hunter) no longer counts toward the hit cap milestone. Its hit (5% / 10%) applies only to traps and Feign Death, not to attacks, but it was counted as hit for everything.

## 0.1.0-beta.4 (2026-12-09)

To test: hover over or inspect a player who uses the Attune addon but not RealScore. Their Raid attunements milestone should fill in within a few seconds. `/rscore debug share` logs the survey and the answer.

### Changed

- A player wearing the Drakefire Amulet now counts as attuned to Onyxia's Lair, whatever their Attune addon reports: the amulet is the attunement quest's reward. Attune doesn't always record a quest finished before it was installed.

### Fixed

- Players using the Attune addon were never asked for their raid attunements, so the Raid attunements milestone stayed "unknown" for them. RealScore whispered the survey to "First-Surname", a name that reads as a player on another realm, instead of "First Surname". Scores shared by other RealScore users are matched to players by the same name, and now use it too.

## 0.1.0-beta.3 (2026-12-09)

### Added

- Raid attunements milestone for every role: a star when you are attuned to every raid that needs it. For now that is Onyxia's Lair (Drakefire Amulet for the Alliance, Blood of the Black Dragon Champion for the Horde). Another player's quests can't be seen, so RealScore users now share their attunements along with their score, and players using the Attune addon are asked for theirs: RealScore sends their Attune one silent survey per session after scoring them (it answers on its own, with nothing in their chat; turn it off with `/rscore toggle attune` or on the settings page). For anyone else the milestone shows "unknown" and gives no star.
- `/rscore debug share` (also on the settings page) logs score sharing in chat: each message sent and received, and why one was ignored (for example another RealScore version). `/rscore shared` lists what was sent and received this session.
- `/rscore log on` starts an inspect log: the gear, talents and scores of every player you inspect are saved with your settings, to help tune the weights. Off by default; `/rscore log` shows what has been saved and `/rscore log clear` deletes it.
- Enchants now count toward RealScore and milestones, yours and other players', read from each item's enchant line ("Enchanted: Strength +5"). Enchants with no numbers in their text, such as Crusader, don't count yet. Item tooltips still compare items without their enchants, so a new item isn't marked down for the enchant on the one you wear. `/rscore item` and `/rscore stats items` show each enchant and what it counted as. Holding Alt over a RealScore (character sheet, player tooltips) shows how much of it comes from enchants, e.g. 669 (631+38) with the enchants' part in green; scores shared by other RealScore users don't carry it.
- `/rscore unknowns on` starts an unknowns log: enchants RealScore can't read (such as Crusader), item stats it doesn't recognize (such as spell penetration) and every kind of "Equip:" line, from your gear, inspected players' gear and any gear whose tooltip you see. Saved with your settings, to fix many at once. Off by default; `/rscore unknowns` lists what has been found and `/rscore unknowns clear` deletes it.

### Changed

- Item tooltips no longer show a RealScore for items your class can't equip: armor or weapon types it can never use (plate for a Druid, wands for a Warrior), off-hand weapons for classes that can't dual-wield (Shamans can't in Forever), and items for other classes ("Classes: Paladin"). Items you are too low level for are still scored, and so are mail and plate before you can wear them at level 40.
- Scores can now be scaled per spec by what its main stat costs on items, so that equally good gear scores about the same for every spec. Every spec's scale is 1 for now, so scores don't change: healers and casters already score below physical specs, and the scales will be set from inspect logs. `/realscore weights` shows a spec's scale, and score breakdowns show the scaled weights. Raising your main stat's weight with `/realscore weight` now scales the spec's other weights down instead of raising the score.
- Enhancement Shamans' hit past the melee hit cap (8%) now keeps 30% of its weight up to the spell hit cap (17%), because it still helps their shocks and Lightning Bolt. Past 17% it still counts nothing. With Maelstrom Weapon's hit, many Enhancement Shamans are past the melee cap from talents alone.
- Shared scores use a new message version, so scores from 0.1.0-beta.2 and earlier are no longer shown, and those versions don't show yours.

### Fixed

- Talent hit is read from the number that follows "chance to hit" instead of the first percent in the sentence. Nature's Reach (Druid) counted its range bonus as hit (10% / 20% instead of 2% / 4%), which overstated the hit cap milestone for Druids with the talent.

### Removed

- The Epic gear milestone. Its target (every slot epic, item level 60+) was a placeholder, and the Raid attunements milestone now gives every role a star to reach. Tanks now have 3 stars, damage dealers 2 and healers 1.

## 0.1.0-beta.2 (2026-12-05)

### Added

- Epic gear milestone for every role: a star when every gear slot holds an epic item of item level 60 or more (the off hand doesn't count with a two-hander). Its progress counts the slots that do ("15 / 16 slots").
- Hold Alt for more details. Player tooltips list each milestone (hit cap, crit immunity) with its progress and how the amount adds up (gear, talents, base, and for yourself enchants and buffs), as `/rscore rank` does. The character sheet breakdown lists every weighted stat as amount x weight = points. The key can be changed to Shift or Ctrl on the settings page.
- Talents that turn one stat into another now raise that stat's weight. Mental Dexterity (Shaman) gives attack power equal to 33 / 66 / 100% of Intellect, so with 3 ranks Enhancement's Intellect weight goes from 0.15 to 0.65. `/realscore weights` and `/realscore score` show what talents added.

### Changed

- Hit counts in full only up to the hit cap (the Hit cap milestone's target, after what talents give). Past it, hit is worth nothing for melee, ranged and tanks, and a quarter of its weight for casters. Item tooltips compare hit with what the rest of your gear already has, so extra hit past the cap no longer looks like an upgrade.
- Gear Rank is now called Milestones.
- Milestones show only the stars a role can reach, instead of five for everyone: tanks have 3, damage dealers 2 and healers 1 for now.
- The Milestones line no longer disappears while another player's talent descriptions are still loading: it shows "loading", and holding Alt says why.
- Player tooltips show scores sooner:
  - Gear is checked for loaded items every 0.1 s instead of every 0.5 s.
  - Scores no longer wait for a second inspect when another class's talent descriptions haven't loaded. RealScore and GearScore show right away, and milestone stars follow on a later hover.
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
