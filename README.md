# RealScore

A World of Warcraft: Forever addon that rates a character's gear by the stats that matter for their class and spec, instead of by item level.

Item level can mislead: a lower-level item with the right stats for your spec is often better than a higher-level one with the wrong stats. RealScore weighs each stat for the spec and adds it up. It also shows **Milestones** (a star for each milestone reached, such as the hit cap or raid attunements) and, because traditional GearScore addons are popular, the classic **GearScore**, which can be turned off.

> Status: beta (0.1.0-beta.7). Weights and some targets are starting estimates that still need tuning in game.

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

- World of Warcraft: Forever, Interface 16001 (client 1.60.1). After a game patch the addon list may show "Incompatible" until `## Interface:` in `RealScore.toc` is updated.

## Installation

With the CurseForge app: search for RealScore under World of Warcraft, Forever. To try betas, set the addon's release type to Beta.

By hand:

1. Exit the game.
2. Download the zip from CurseForge or the GitHub releases page, and extract it into your WoW Forever installation's `Interface\AddOns` folder, so that `Interface\AddOns\RealScore\RealScore.toc` exists.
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
| `/rscore weight [1-3] <STAT> <value\|reset>` | Set your own weight, e.g. `/rscore weight HIT 1.6`; `/rscore weight reset` resets them all |
| `/rscore cap [1-3] <hit\|defense> <value\|reset>` | Change a milestone target |
| `/rscore toggle <sheet\|players\|inspect\|items\|share\|attune\|rank>` | Turn a display or feature on or off (`attune`: asking other players' Attune addon for their raid attunements) |
| `/rscore gs` | Show or hide the traditional GearScore |
| `/rscore options` | Open the settings page |
| `/rscore debug` | Debug messages in chat |
| `/rscore debug share` | Log score sharing in chat: each message sent and received, and why one was ignored |
| `/rscore shared` | The scores sent and received this session |
| `/rscore log [on\|off\|clear]` | Save the gear, talents and scores of every player you inspect, to help tune the weights. Off by default |
| `/rscore unknowns [on\|off\|clear]` | Save enchants, item stats and "Equip:" lines RealScore can't read. Off by default |
| `/rscore telemetry [on\|off]` | Collect debug data to help tune RealScore (both logs above), and how much is ready to share. Asked once at first login |
| `/rscore export` | Open the window with the collected debug data to copy and share, anonymized |
| `/rscore diag` | Raw hit, defense and talent values, for checking Milestones |
| `/rscore diag healer` | The healing readiness model's numbers next to the game's, for checking them |
| `/rscore version` | The addon version |

## Roadmap

Roughly in order. [docs/SCORING.md](docs/SCORING.md) has the details and the open questions behind each item.

**First release (0.1.0)**

- [ ] Tune the stat weights on real characters across classes and specs. The current ones are rough Classic-era estimates.
- [ ] Confirm the tank crit-immunity target in Forever. It is 440 defense for now: 300 base at level 60, plus 140.
- [ ] Confirm the stat keys for crit, defense, MP5, Expertise and ranged-only hit.
- [ ] Publish a beta on CurseForge, then the 0.1.0 release ([docs/RELEASING.md](docs/RELEASING.md)).

**Milestones**

- [x] Healers: healing readiness, healing over a boss fight against the best pre-raid gear (experimental).
- [ ] Healing readiness: confirm the model's spell and mana numbers in game, and add the crafted pre-raid items once their stats are in the logs.
- [ ] Casters: spell damage thresholds after the hit cap.
- [ ] Melee and tanks: the Expertise cap, once Forever's Expertise unit is known.
- [ ] Tanks: an effective-health threshold (stamina and armor).
- [ ] More raid attunements as WoW Forever adds raids that need one (only Onyxia's Lair so far).
- [ ] Feral Druids: separate cat (melee) and bear (tank) milestones. The tree counts as melee for now.
- [ ] Best-in-slot milestones: a star for gear within reach of the spec's pre-raid best-in-slot set (e.g. 90% of its RealScore), and another for its raid best-in-slot set.

**Scoring**

- [ ] Check the spec scales against reference gear (pre-raid and raid best-in-slot sets per spec), and confirm Forever's item budget for healing and spell damage.
- [x] Count enchants, read from the item's tooltip data.
- [ ] Enchants with no numbers in their text (Crusader, Fiery Weapon, ...): a table of their stats by enchant ID.
- [ ] Count item set bonuses.
- [x] Item tooltips: skip items your class can't use.
- [ ] Item tooltips: compare an off-hand when you wear a two-hander.
- [ ] Read talents in game languages other than English.

**Later**

- [ ] 1.0.0, once the weights are tuned and the planned milestones are in.
- [ ] Also publish to Wago Addons and WoWInterface.

## Development

### Setup

You need WoW Forever installed, git, and an editor. VS Code with a Lua language extension works well.

1. Clone the repository anywhere, e.g. `D:\Dev\Projects\WowAddon\RealScore`.
2. Link it into the game's AddOns folder instead of copying, so the game loads your working copy. The link must be named `RealScore`, like the TOC file. In PowerShell:

   ```powershell
   New-Item -ItemType Junction -Path "<WoW Forever folder>\Interface\AddOns\RealScore" -Target "D:\Dev\Projects\WowAddon\RealScore"
   ```

   Or from `cmd`: `mklink /J "<WoW Forever folder>\Interface\AddOns\RealScore" "D:\Dev\Projects\WowAddon\RealScore"`.
3. Optional: put the reference addon ForeverDungeonJournal in `docs/sample_addons/`. It is ignored by git, and is the best source for how this client's API behaves.

### Workflow

- After editing a `.lua` file, type `/reload` in game.
- After adding a file or changing `RealScore.toc`, restart the game: the TOC is only read at startup.
- Show Lua errors with `/console scriptErrors 1`, or use an error-catching addon such as BugSack.
- `/rscore debug` logs talent changes and inspects; `/rscore debug share` logs score sharing, and `/rscore shared` lists what was sent and received. In a guild your own messages come back to you, so "Heard our own message on GUILD" confirms sending works. `/rscore score items`, `/rscore item <link>` and `/rscore diag` show the raw numbers behind a score.

There is no automated test suite or Lua interpreter in the project; changes are tested in game. When a change touches scoring or inspecting, check:

- your own score, stars and the character sheet after `/reload`, a gear swap and a talent change;
- another player with `/rscore score target`, and their tooltip on mouseover;
- the game's inspect window still shows their gear;
- item tooltips for an item you could equip.

### Project layout

```
RealScore.toc        addon manifest: Interface version, load order, saved variables
Core.lua             namespace, events, internal messages, safe API helpers, settings defaults
Localization.lua     ns.L text table
Commands.lua         /realscore and /rscore
Data/                stat keys, weights, milestones (the numbers to tune)
Systems/             reading gear, talents and inspects; calculating scores; sharing
UI/                  character sheet, tooltips, settings page
docs/                developer documentation (not shipped in releases)
.pkgmeta             packager settings: changelog, files left out of the zip
.github/workflows/   release build
```

Documentation:

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): modules, data flow, internal messages, saved variables, inspecting and sharing
- [docs/SCORING.md](docs/SCORING.md): how RealScore, Milestones and GearScore are calculated, and open questions
- [docs/CLIENT-NOTES.md](docs/CLIENT-NOTES.md): WoW Forever API facts the code relies on
- [docs/RELEASING.md](docs/RELEASING.md): publishing to CurseForge

Tuning a weight or a target means editing `Data/Weights.lua` or `Data/Ranks.lua`. The in-game `/rscore weight` and `/rscore cap` commands are the quick way to try a value first.

## Releases

RealScore is published on CurseForge for WoW Forever. Pushing a version tag builds the zip with the [BigWigsMods packager](https://github.com/BigWigsMods/packager) in GitHub Actions and uploads it to CurseForge and GitHub Releases.

- Versions follow [semantic versioning](https://semver.org), and the git tag is the version: `v0.2.0` uploads as a release, `v0.2.0-beta.1` as a beta, `v0.2.0-alpha.1` as an alpha. The packager writes the tag into the TOC's `## Version: @project-version@`; a development copy shows `dev`.
- Changes are recorded in [CHANGELOG.md](CHANGELOG.md), which becomes the changelog on CurseForge.
- In short: update the changelog, push `main`, test a build from Actions → Release → Run workflow, then `git tag -a v0.2.0 -m "RealScore 0.2.0"` and `git push origin v0.2.0`.

[docs/RELEASING.md](docs/RELEASING.md) has the one-time setup (GitHub repository, CurseForge project, API token), the full checklist and what to do when a release goes wrong.

## License

RealScore is released under the [MIT License](LICENSE).
