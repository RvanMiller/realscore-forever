# RealScore

A World of Warcraft: Forever addon that rates a character's gear by the stats that matter for their class and spec, instead of by item level.

Item level can mislead: a lower-level item with the right stats for your spec is often better than a higher-level one with the wrong stats. RealScore weighs each stat for the spec and adds it up. It also shows **Milestones** (a star for each milestone reached, such as the hit cap or raid attunements) and, because traditional GearScore addons are popular, the classic **GearScore**, which can be turned off.

## Screenshots

| Your character sheet | Hover for the breakdown |
|---|---|
| ![RealScore, Milestones and GearScore at the bottom-left of the character sheet](https://raw.githubusercontent.com/RvanMiller/realscore-forever/main/docs/images/char-sheet.png) | ![The character sheet tooltip: each stat's share of the RealScore, and the milestones reached](https://raw.githubusercontent.com/RvanMiller/realscore-forever/main/docs/images/char-sheet-tooltip.png) |

| Other players' tooltips | Hold Alt for milestone details |
|---|---|
| ![A player tooltip with RealScore, Milestones and GearScore](https://raw.githubusercontent.com/RvanMiller/realscore-forever/main/docs/images/player-tooltip.png) | ![A player tooltip with Alt held: each milestone's progress](https://raw.githubusercontent.com/RvanMiller/realscore-forever/main/docs/images/player-tooltip-details.jpg) |

## Features

- **RealScore** for your own gear, from per-spec stat weights for all 9 classes and their 27 talent trees, enchants included. Your spec is the talent tree with the most points.
- **Milestones**: one star for each milestone reached. Only milestones your role can reach are shown, so roles have different numbers of stars. So far: hit cap (8% melee and ranged, 17% spells) for damage dealers and tanks, crit immunity (defense) for tanks, healing readiness for healers (experimental: enough healing power, Intellect, Spirit and MP5 to heal through a 5-minute boss fight, compared with the best pre-raid gear), and raid attunements (Onyxia's Lair for now) for everyone. Other players' attunements are only known when they use RealScore or the Attune addon, or wear the Drakefire Amulet.
- **Traditional GearScore** (GearScoreLite formula).
- **Character sheet**: score, stars and GearScore at the bottom-left of the character model; hover for a breakdown.
- **Player tooltips**: other players' scores, from inspecting them on mouseover or from what their RealScore shares.
- **Item tooltips**: an item's RealScore for your spec, and how much it gains or loses against what you wear.
- **Score sharing** between RealScore users in your group and guild.
- **More details on a key**: hold Alt (or Shift or Ctrl, chosen on the settings page) over a player or your character sheet scores to see each milestone and exactly how its amount adds up.
- **Your own weights and targets** per spec, saved between sessions.
- **Help tune RealScore** (opt-in): when you first log in, RealScore asks whether it may collect debug data (the gear, talents and scores of players you inspect, and item stats and enchants it can't read yet). It stays on your computer: nothing is sent unless you export it yourself with `/rscore export` and paste it, and exports never include player names, guilds or GUIDs.
- A settings page under Options → AddOns → RealScore.

## Requirements

- World of Warcraft: Forever, Interface 16001 (client 1.60.1). After a game patch the addon list may show "Incompatible" until RealScore is updated for it.

## Installation

With the CurseForge app: search for RealScore under World of Warcraft, Forever. To get new features early, set the addon's release type to Beta.

By hand:

1. Exit the game.
2. Download the zip from CurseForge or the [GitHub releases page](https://github.com/RvanMiller/realscore-forever/releases), and extract it into your WoW Forever installation's `Interface\AddOns` folder, so that `Interface\AddOns\RealScore\RealScore.toc` exists.
3. Start the game, and check that RealScore is enabled in the AddOns list on the character select screen.

Settings are saved account-wide in `WTF\Account\<account>\SavedVariables\RealScore.lua`.

## Usage

Open your character sheet to see your scores, and hover over other players to see theirs. Hold Alt while hovering for milestone details and exact amounts. Commands work with `/realscore` or the shorter `/rscore`:

| Command | Does |
|---|---|
| `/rscore score [target] [1-3] [items]` | Your RealScore (or your target's) with every stat's contribution. `1-3` scores as that talent tree; `items` lists each item |
| `/rscore rank [target] [1-3]` | Milestone stars, each milestone's progress and how it adds up |
| `/rscore stats [items]` | Your spec and the summed stats of your gear |
| `/rscore item <item link>` | The raw stats the game reports for an item |
| `/rscore weights [1-3]` | The stat weights for your spec (or a tree) |
| `/rscore weight [1-3] <STAT> <value>` | Set your own weight, e.g. `/rscore weight HIT 1.6`. `reset` as the value resets one; `/rscore weight reset` resets them all |
| `/rscore cap [1-3] <hit/defense> <value>` | Change a milestone target; `reset` as the value restores the default |
| `/rscore toggle <option>` | Turn a display or feature on or off: `sheet`, `players`, `inspect`, `items`, `share`, `attune` (asking other players' Attune addon for their raid attunements) or `rank` |
| `/rscore gs` | Show or hide the traditional GearScore |
| `/rscore options` | Open the settings page |
| `/rscore telemetry [on/off]` | Collect debug data to help tune RealScore, and see how much is ready to share. Asked once at first login |
| `/rscore export` | Open the window with the collected debug data to copy and share, anonymized |
| `/rscore log [on/off/clear]` | Save the gear, talents and scores of every player you inspect. Part of the debug data; off by default |
| `/rscore unknowns [on/off/clear]` | Save enchants, item stats and "Equip:" lines RealScore can't read. Part of the debug data; off by default |
| `/rscore diag` | Raw hit, defense and talent values, for checking Milestones |
| `/rscore diag healer` | The healing readiness model's numbers next to the game's, for checking them |
| `/rscore debug` | Debug messages in chat |
| `/rscore debug share` | Log score sharing in chat: each message sent and received, and why one was ignored |
| `/rscore shared` | The scores sent and received this session |
| `/rscore version` | The addon version |

## Feedback and roadmap

Found a score that looks wrong, or a bug? Open an issue on [GitHub](https://github.com/RvanMiller/realscore-forever/issues) or leave a comment on CurseForge. For a score question, the output of `/rscore score target items` and `/rscore rank target` helps a lot.

What's planned next is in the [roadmap](https://github.com/RvanMiller/realscore-forever/blob/main/ROADMAP.md), and how the scores are calculated is in [SCORING.md](https://github.com/RvanMiller/realscore-forever/blob/main/docs/SCORING.md). The source code and developer guide are on [GitHub](https://github.com/RvanMiller/realscore-forever).

## License

RealScore is released under the [MIT License](https://github.com/RvanMiller/realscore-forever/blob/main/LICENSE).
