# Architecture

How RealScore is put together: what each file does, how data flows from the game to the screen, and the design decisions that aren't obvious from the code.

For the scoring formulas see [SCORING.md](SCORING.md). For the WoW Forever API facts the code relies on see [CLIENT-NOTES.md](CLIENT-NOTES.md).

## Load order and layers

Files load in the order `RealScore.toc` lists them. Every file gets the shared namespace table with `local _, ns = ...`; nothing is global except the saved variables (`RealScoreDB`, `RealScoreLog`, `RealScoreUnknowns`), the slash command, and the named frames `RealScoreConsentFrame` and `RealScoreExportFrame` (the export window's name is in `UISpecialFrames`, so Escape closes it).

| Layer | Files | Role |
|---|---|---|
| Core | `Core.lua`, `Localization.lua` | Namespace, event dispatch, internal messages, saved-variable defaults, safe API helpers, `ns.L` text table |
| Data | `Data/Stats.lua`, `Data/Weights.lua`, `Data/Ranks.lua`, `Data/Healing.lua`, `Data/Proficiency.lua` | Static tables: stat keys and labels, weights per class and tree, roles and milestones, armor and weapon types per class |
| Systems | `Systems/*.lua` | Reading the game (gear, talents, inspects) and calculating scores; no UI |
| UI | `UI/*.lua` | Character sheet, tooltips, settings page |
| Commands | `Commands.lua` | `/realscore` (`/rscore`) |

The Data files hold numbers that are expected to change with tuning; the Systems files shouldn't need to change when a weight or a target does.

## Modules

| File | Responsibility |
|---|---|
| `Core.lua` | `ns.Call` (pcall wrapper), `ns.IsSecret` / `ns.Num` / `ns.IsTrue` / `ns.IsFalse` (secret-value guards), `ns.Retry`, `ns:On` / `ns:Fire` (internal messages), `ns.AddTooltipPostCall`, `ns:RegisterEventIfValid`, `ns.DetailsKeyDown` (the details key), `ns:Print` / `ns:Debug`, saved-variable defaults |
| `Localization.lua` | `ns.L["English text"]`; missing keys fall back to the English text |
| `Data/Stats.lua` | Game stat keys → RealScore stat names (`STR`, `HIT`, `RANGED_HIT`, `SP`, …), display labels, which stats are percentages |
| `Data/Weights.lua` | `ns.TREE_NAMES` and `ns.Weights[CLASS][tree][STAT]` for all 27 class/tree combinations |
| `Data/Ranks.lua` | `ns.SPEC_ROLES[CLASS][tree]`, `ns.MILESTONES` (Milestones), `ns.ATTUNEMENTS` (raid attunement quests) |
| `Data/Healing.lua` | The Healing readiness milestone's model numbers (`ns.HEALER_MODEL`, `ns.HEALER_CLASSES`, `ns.HEALER_TALENTS`) and reference sets (`ns.HEALER_REFERENCES`) |
| `Data/Proficiency.lua` | `ns.CLASS_PROFICIENCIES[CLASS]`: the armor and weapon types each class can equip at any level; `ns.ClassCanEquip` |
| `Systems/Spec.lua` | Talent trees and points from `C_Traits`; the spec is the tree with the most points. `ns:ForEachTalent` walks learned talents. Detects talent and dual-spec changes |
| `Systems/Talents.lua` | Hit and defense from learned talents, read from their descriptions; learned talents by name (talent weights, healer model) |
| `Systems/Gear.lua` | Scans equipped items (slots 1–18 except shirt) and their stats, plus each item's enchant read from its tooltip data; waits for items that aren't cached yet |
| `Systems/Inspect.lua` | One inspect at a time, timeouts, and stepping aside for the game's inspect window and other addons |
| `Systems/Score.lua` | Item stats → RealScore stats, weights (defaults + user overrides), RealScore, the other-players cache, `ns:GetUnitScore` |
| `Systems/Rank.lua` | Milestones (`ns.GearRank` in the code): milestone targets (defaults + user overrides), totals, stars; milestone lines for tooltips |
| `Systems/Healing.lua` | The Healing readiness milestone: healing over a 5-minute fight from gear and talents, against the class's reference sets |
| `Systems/Attunements.lua` | Your own raid attunements from completed quests; other players' (shared, from Attune, and proven by worn quest rewards, merged); encoding them for shared scores; turn-ins of attunement quests |
| `Systems/AttuneAddon.lua` | Other players' raid attunements from the Attune addon: silent surveys, survey answers and guild pushes |
| `Systems/GearScore.lua` | Traditional GearScore (item level based) |
| `Systems/Player.lua` | Keeps `ns.playerResult` (your own score) up to date |
| `Systems/Share.lua` | Sends and receives scores between RealScore users |
| `Systems/Log.lua` | The inspect log (opt-in): saves inspected players' gear, talents and scores to `RealScoreLog` for tuning |
| `Systems/Unknowns.lua` | The unknowns log (opt-in): saves enchants, stat keys and "Equip:" lines RealScore can't read to `RealScoreUnknowns` |
| `Systems/Telemetry.lua` | Sharing debug data (opt-in): consent, the anonymized export payload and its encoding |
| `UI/Telemetry.lua` | The consent dialog, the export window and the reminder to share |
| `UI/CharacterSheet.lua` | Score, stars and GearScore at the bottom-left of the character model, breakdown on hover |
| `UI/UnitTooltip.lua` | Scores in player tooltips; inspects on mouseover |
| `UI/ItemTooltip.lua` | An item's RealScore for your spec and the difference against what you wear; nothing for items your class can never equip |
| `UI/Options.lua` | Settings page (Options → AddOns → RealScore) |

## Data flow

Everything about a character goes through one function, `ns:GetUnitScore(unit, treeOverride, callback)` in `Systems/Score.lua`:

```
another player:  ns:InspectUnit ──► INSPECT_READY ─┐
yourself:        (no inspect) ─────────────────────┤
                                                   ▼
                     ns:ScanGearWhenReady   gear and item stats
                     ns:GetUnitSpec         talent trees → spec
                     ns:GetTalentBonuses    hit/defense from talents (waits for descriptions)
                     ns:DoneInspecting      (others only: release the inspect)
                                                   ▼
                     ns.GetWeights + ns.ScoreGear  → RealScore
                     ns.ScanGearScore              → GearScore
                     ns.GearRank                   → Milestones (stars; attunements:
                                                     yours from quests, others' if shared)
                                                   ▼
          callback({ unit, spec, scan, weights, score, gearScore, rank, talents })
```

Anything that needs the inspect data (gear links, the inspect talent config) must be read before `ns:DoneInspecting()`.

Who calls it:

- `Systems/Player.lua` scores you shortly after login and after gear or talent changes, stores the result in `ns.playerResult`, and fires `PLAYER_SCORE_UPDATED`.
- `UI/UnitTooltip.lua` scores other players on mouseover; results go into `ns.scoreCache`.
- `Commands.lua` (`score`, `rank`) prints a result.

The displays read `ns.playerResult`, `ns.scoreCache` and `ns.sharedScores`; they never scan gear themselves (except the item tooltip, which scores the single item it shows).

## Internal messages

Modules talk through `ns:On(name, fn)` / `ns:Fire(name, ...)` instead of calling each other's UI. Listeners run under `pcall`, so one broken listener can't stop the others.

| Message | Fired when | Main listeners |
|---|---|---|
| `LOGIN` | `PLAYER_LOGIN` (saved variables are ready) | Player, Share, Options |
| `PLAYER_CHANGED` (reason) | Your gear (`"gear"`), talents (`"spec"`) or attunements (`"attunement"`) changed | Player |
| `PLAYER_SCORE_UPDATED` (result) | `ns.playerResult` was recalculated | CharacterSheet, Share, Options |
| `SETTINGS_CHANGED` | A setting, weight or target changed | CharacterSheet, Share, Options |
| `DETAILS_KEY_CHANGED` | The details key (`detailsModifier`) was pressed or released | CharacterSheet, UnitTooltip (rebuild a tooltip that is up) |
| `OTHER_ATTUNEMENTS` (name key) | Another player's raid attunements arrived or changed (shared or from Attune) | UnitTooltip |
| `OTHER_SCORED` (key, result, talentList) | Another player was scored from a complete inspect, while the inspect log is on | Log |

Game events are handled by defining `ns:EVENT_NAME(...)`; `Core.lua`'s event frame dispatches to it. Register events that might not exist on this client with `ns:RegisterEventIfValid`.

## Saved variables

`RealScoreDB` (account-wide):

| Key | Meaning |
|---|---|
| `showCharacterScore`, `showUnitTooltip`, `tooltipInspect`, `showItemTooltip`, `showGearRank`, `showGearScore`, `shareScores`, `attuneSurvey`, `debug` | Settings (defaults in `Core.lua`) |
| `detailsModifier` | Key held for tooltip details: `"ALT"` (default), `"SHIFT"` or `"CTRL"` |
| `weightOverrides[CLASS][tree][STAT]` | Your own stat weights, merged over `Data/Weights.lua` |
| `milestoneTargets[CLASS][tree][id]` | Your own milestone targets, merged over `Data/Ranks.lua` |
| `logInspects` | Whether the inspect log is on (`/realscore log on`) |
| `logUnknowns` | Whether the unknowns log is on (`/realscore unknowns on`) |
| `telemetryConsent` | The answer to the consent dialog: `nil` (not asked yet), `true` or `false` |
| `telemetryId` | A random ID for this installation, sent in exports as `reporter` |
| `telemetryReminded` | When the last reminder to share was shown, or the export window last opened (Unix time) |

New settings need a default in `Core.lua`; missing keys are filled in at `ADDON_LOADED`.

## Inspecting other players

Inspect data (`NotifyInspect` → `INSPECT_READY`) is shared by the game's inspect window and every addon, so `Systems/Inspect.lua` is careful with it:

- One RealScore inspect at a time, busy from the request until `ns:DoneInspecting()`. The server gets 4 s to answer.
- A hook on `NotifyInspect` spots inspects started by the inspect window or other addons. RealScore then cancels its own, throws away a result it was still reading, and leaves automatic inspects alone for 10 s.
- `ClearInspectPlayer` only runs if the latest inspect was RealScore's and the inspect window is closed, and only one frame later. The window opens in its own `INSPECT_READY` handler, which runs after RealScore's; clearing first left it with empty gear slots.
- Mouseover inspects (`UI/UnitTooltip.lua`): out of combat, at most one every 2 s, and a player is checked again after 10 minutes. An inspect that has to wait (throttled, busy, in combat) is retried every 0.25 s while that player's tooltip stays up. The inspect reads gear through a token that keeps pointing at the player after the mouse moves on (group member, target, focus or nameplate, else `mouseover`); a result is discarded only if that token now points at someone else.
- Gear is re-scanned every 0.1 s (up to 5 s) until every item has loaded. For other players, talent descriptions get up to 1.5 s more to load. If some still haven't, the result is cached without stars (RealScore and GearScore don't depend on talents) and the player is inspected again on a hover 5 s or more later; a second incomplete result is kept with its stars.
- Results are cached for the session by GUID, or by name if the GUID is a secret value. Players whose GUID and name are both secret can't be cached. The cache keeps the Milestones result (rank) too, for the milestone details shown while the details key is held. Shared scores carry only the star count, so they have no details.

## Inspect log

An opt-in log for tuning weights and milestones from real players' gear (`/realscore log on|off|clear`, `/realscore log` for status). Addons can't write files or databases, so it is a saved variable of its own, `RealScoreLog`, that the game writes to `WTF/Account/<account>/SavedVariables/RealScore.lua` at logout or `/reload` (not after a crash).

- While `logInspects` is on, `ns:GetUnitScore` also reads every learned talent (`ns:GetLearnedTalents`) before releasing the inspect, and fires `OTHER_SCORED` for results that go into the score cache (another player, all items loaded, no tree override). Your own character isn't logged.
- Each snapshot holds who (GUID, name, realm, level, class, race, guild), where (zone), the spec, tree points and talents, the gear by slot as item strings with each item's RealScore, and what RealScore made of it: RealScore, GearScore, spec scale, stat amounts and points, the hit cap, talent hit and defense, talent weight changes, milestones and stars. It also notes the addon version and whether your own weights or targets were in use.
- Items are stored once in `RealScoreLog.items` by item string (enchant and random suffix included), with the raw `GetItemStats` result and the enchant (its text and the stats read from it), so snapshots can be rescored offline with other weights.
- Seeing a player again with the same gear and talents replaces their latest snapshot (keeping when it was first seen, counting `seen`); a change adds a new one. The log stops at 3000 snapshots (`MAX_SNAPSHOTS`) to keep the file a manageable size.
- Turning it on empties the session's score cache, so players seen earlier are inspected again on hover.
- `tools/inspect_log_to_sqlite.py` (not packaged) rebuilds an SQLite database from one or more saved variables files: `python tools/inspect_log_to_sqlite.py <RealScore.lua> -o realscore_log.db`. Its docstring lists the tables. `tools/healer_reference.py` picks the healer reference sets from that database (docs/SCORING.md).

## Unknowns log

An opt-in log of what RealScore can't read yet, to fix many gaps at once (`/realscore unknowns on|off|clear`, `/realscore unknowns` for a summary in chat). It is the saved variable `RealScoreUnknowns`, in the same file as the inspect log.

- While `logUnknowns` is on, `ns.CheckItemForUnknowns(link)` checks each item once per session: every item in a gear scan (yours and inspected players') and every piece of gear whose tooltip you see, also other classes' gear and with item scores hidden.
- It saves three lists, each kept to 1000 entries: `enchants` (enchant text not understood, by enchant ID), `stats` (`GetItemStats` keys that `ns.StatName` doesn't map) and `equip` (each kind of "Equip:" line, numbers as `#`, with the stat keys that item reported, to find effects `GetItemStats` leaves out).
- Each entry keeps the first item it was seen on (item string and name), how many items it was seen on, and when it was first and last seen.

## Sharing debug data

Players can share the two logs with the author, the way QuestieTrace does it for Questie (a copy is in `docs/sample_addons/QuestieTrace`, not in the repository). Addons can't use the network or write files, so the player copies an export string and pastes it somewhere by hand.

- **Consent.** A few seconds after the first login, `UI/Telemetry.lua` asks once, in its own dialog (not a `StaticPopup`, which can spread taint). Yes turns on both logs; no turns them off. The answer is `telemetryConsent`; the settings page checkbox and `/realscore telemetry on|off` change it. The logs' own commands still work on their own, for development.
- **Export.** `/realscore export` (also the settings page button and the reminder's chat link) opens a window that builds the export string in a coroutine over several frames. The string is `!RealScore:1!` + base64(Deflate(CBOR(payload))) + `!End:RealScore:1!`, made with the game's `C_EncodingUtil` and a base64 encoder in Lua (no libraries). The text box is single-line on purpose: a multi-line box stalls on very long text. If the client lacks `C_EncodingUtil`, the window asks for the saved variables file instead.
- **Anonymized.** The payload holds every snapshot and unknowns entry in the logs. Snapshots carry only the fields in `EXPORTED_FIELDS`, plus an anonymous player ID from `RealScoreLog.playerIds` (player key → random ID, never exported) in place of the key, GUID, name, surname and guild. A new snapshot field is only shared once it is added to that list. The payload also has `reporter` (`telemetryId`), the addon version, client build and locale.
- **"I sent this".** Only this button removes what the string held from the logs (snapshots replaced since, by seeing that player again, stay and go into the next export), so closing the window loses nothing. A snapshot can therefore arrive twice; the tool keeps the copy with the latest `lastSeen`.
- **Reminder.** With consent given, at least 25 snapshots to share and no reminder or export for a day, entering a resting area prints a chat line with a `realscore:export` link that opens the window.
- **Receiving.** `ns.REPORT_URL` is the address shown in the window; while it is empty the window asks players to send the text to the author. `tools/inspect_log_to_sqlite.py` reads files of export strings (any number per file, line breaks allowed) along with saved variables files, into the same database; their `player_key` is `<reporter>:<player ID>`. `--dump` prints them as JSON.

## Sharing scores

`Systems/Share.lua` sends your own score to other RealScore users over the hidden addon message channel (prefix `RealScore`), to your guild and your group (party, raid or instance):

- At login, when your score changes, and when someone joins your group. At most one message per channel every 15 s; a delayed message carries the latest score.
- Message: `2:<CLASS>:<tree 0-3>:<RealScore or ->:<GearScore>:<stars or ->:<attunements or ->`. The stars and attunements fields were added later and may be missing. Attunements are `<attuned flags>/<known flags>` (`ns.EncodeAttunements`, flags from `ns.ATTUNEMENTS`): `1/1` is attuned to Onyxia's Lair, `0/1` not attuned.
- An inspect can't see attunements, so `ns:GetUnitScore` takes an inspected player's from their shared score, if any, for the Raid attunements milestone.

## Attunements from the Attune addon

`Systems/AttuneAddon.lua` reads the Attune addon's messages (prefix `Attune_Channel`; a copy of Attune is in `docs/sample_addons/Attune`, not in the repository), for players who use Attune but not RealScore:

- After `ns:GetUnitScore` scores another player whose attunements are unknown, `ns.RequestAttuneSurvey` whispers them `SILENTSURVEY`, once per player per session, out of combat, same faction only, while `attuneSurvey` is on. Their Attune answers by itself with `<name>|TOON|...`, one `<name>|DONE|<attune>-<step>` per recorded step, and `<name>|OVER`. Nothing shows in their chat; their Attune's Logs tab notes the request.
- Answers are only accepted from players RealScore surveyed. A survey answer is complete: an attunement it doesn't report is not done. Guild pushes (`<name>|SILENTDONE|<step>`, when someone completes a step) only mark that attunement done.
- `ns.GetKnownAttunements(nameKey)` merges the shared score's attunements with Attune's (the share wins where both say something). An item only the attunement quest gives (`proofItems` in `ns.ATTUNEMENTS`, such as the Drakefire Amulet), seen on the player when they are scored (`ns.NoteAttunementGear`), marks that attunement done whatever the others say: Attune doesn't always record a quest finished before it was installed. When either changes, `ns.OtherAttunementsChanged` updates that player's cached rank (`ns.UpdateRankAttunements`, found by the cache entry's `nameKey`) and fires `OTHER_ATTUNEMENTS`, which rebuilds their tooltip if it is up.
- Addon messages go through `ns:OnAddonMessage(prefix, fn)` in `Core.lua`, which registers the prefix and dispatches `CHAT_MSG_ADDON` by prefix. Anything malformed is ignored, and so is any other protocol number: protocol 1 (0.1.0-beta.2 and earlier) sent RealScores without the spec scale.
- Stored by sender name (`Ambiguate(sender, "none")`) in `ns.sharedScores`.
- A shared score is whatever the other player's addon reports, so tooltips label it "shared", and a score from an inspect always takes its place.

Changing the message format: keep old messages readable, or bump the protocol number so older versions ignore the new ones.

## Localization

UI text (tooltips, character sheet, settings) goes through `ns.L`. Stat names use the game's own translated strings where they exist, and talent tree names come from the game. Chat command output stays English. To add a language, add a block for its locale in `Localization.lua`.
