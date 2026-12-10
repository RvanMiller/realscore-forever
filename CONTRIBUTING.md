# Developing RealScore

How to work on RealScore. For what the addon does and how to use it, see the [README](README.md); for what's planned, the [roadmap](ROADMAP.md).

## Setup

You need WoW Forever installed, git, and an editor. VS Code with a Lua language extension works well.

1. Clone the repository anywhere, e.g. `D:\Dev\Projects\WowAddon\RealScore`.
2. Link it into the game's AddOns folder instead of copying, so the game loads your working copy. The link must be named `RealScore`, like the TOC file. In PowerShell:

   ```powershell
   New-Item -ItemType Junction -Path "<WoW Forever folder>\Interface\AddOns\RealScore" -Target "D:\Dev\Projects\WowAddon\RealScore"
   ```

   Or from `cmd`: `mklink /J "<WoW Forever folder>\Interface\AddOns\RealScore" "D:\Dev\Projects\WowAddon\RealScore"`.
3. Optional: keep a copy of ForeverDungeonJournal, a working Forever addon, to read alongside. It is the best source for how this client's API behaves; [docs/CLIENT-NOTES.md](docs/CLIENT-NOTES.md#reference-addons) lists its useful files.

## Workflow

- After editing a `.lua` file, type `/reload` in game.
- After adding a file or changing `RealScore.toc`, restart the game: the TOC is only read at startup.
- Show Lua errors with `/console scriptErrors 1`, or use an error-catching addon such as BugSack.
- `/rscore debug` logs talent changes and inspects; `/rscore debug share` logs score sharing, and `/rscore shared` lists what was sent and received. In a guild your own messages come back to you, so "Heard our own message on GUILD" confirms sending works. `/rscore score items`, `/rscore item <link>` and `/rscore diag` show the raw numbers behind a score.

There is no automated test suite or Lua interpreter in the project; changes are tested in game. When a change touches scoring or inspecting, check:

- your own score, stars and the character sheet after `/reload`, a gear swap and a talent change;
- another player with `/rscore score target`, and their tooltip on mouseover;
- the game's inspect window still shows their gear;
- item tooltips for an item you could equip.

Tuning a weight or a target means editing `Data/Weights.lua` or `Data/Ranks.lua`. The in-game `/rscore weight` and `/rscore cap` commands are the quick way to try a value first.

## Project layout

```
RealScore.toc        addon manifest: Interface version, load order, saved variables
Core.lua             namespace, events, internal messages, safe API helpers, settings defaults
Localization.lua     ns.L text table
Commands.lua         /realscore and /rscore
Data/                stat keys, weights, milestones (the numbers to tune)
Systems/             reading gear, talents and inspects; calculating scores; sharing
UI/                  character sheet, tooltips, settings page
docs/                developer documentation and README screenshots (not shipped in releases)
tools/               Python scripts for exported debug data and reference numbers (not shipped)
.pkgmeta             packager settings: changelog, files left out of the zip
.github/workflows/   release build
```

Documentation:

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): modules, data flow, internal messages, saved variables, inspecting and sharing
- [docs/SCORING.md](docs/SCORING.md): how RealScore, Milestones and GearScore are calculated, and open questions
- [docs/CLIENT-NOTES.md](docs/CLIENT-NOTES.md): WoW Forever API facts the code relies on
- [docs/RELEASING.md](docs/RELEASING.md): publishing to CurseForge

## README and the CurseForge description

`README.md` is written for players and is also the CurseForge project description: copy the whole file into the description box, in Markdown mode, whenever it changes. So that it renders the same in both places:

- Use absolute `https://github.com/RvanMiller/realscore-forever/...` URLs for links, and `https://raw.githubusercontent.com/RvanMiller/realscore-forever/main/...` for images. Relative links don't resolve on CurseForge.
- Put screenshots in `docs/images/` (left out of the release zip). They load on CurseForge only after they are pushed to `main`.
- No task-list checkboxes (`- [ ]`); CurseForge doesn't render them. Planned work goes in `ROADMAP.md`.
- Avoid `\|` inside table cells; write alternatives as `on/off` instead.

## Releases

RealScore is published on CurseForge for WoW Forever. Pushing a version tag builds the zip with the [BigWigsMods packager](https://github.com/BigWigsMods/packager) in GitHub Actions and uploads it to CurseForge and GitHub Releases.

- Versions follow [semantic versioning](https://semver.org), and the git tag is the version: `v1.1.0` uploads as a release, `v1.1.0-beta.1` as a beta, `v1.1.0-alpha.1` as an alpha. The packager writes the tag into the TOC's `## Version: @project-version@`; a development copy shows `dev`.
- Changes are recorded in [CHANGELOG.md](CHANGELOG.md), which becomes the changelog on CurseForge.
- In short: update the changelog, push `main`, test a build from Actions → Release → Run workflow, then `git tag -a v1.1.0 -m "RealScore 1.1.0"` and `git push origin v1.1.0`.

[docs/RELEASING.md](docs/RELEASING.md) has the one-time setup (GitHub repository, CurseForge project, API token), the full checklist and what to do when a release goes wrong.
