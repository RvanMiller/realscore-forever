# RealScore Plan

Target client: **World of Warcraft: Forever** (Classic-based, level 60, 9 classes, dual spec).

## Phase 0: Project shell (done)
- `RealScore.toc`: addon manifest, SavedVariables `RealScoreDB`
- `Core.lua`: namespace, event dispatch, saved-variable defaults, safe API helpers (`ns.Call`, `ns.IsSecret`, `ns.Retry`)
- `Data/Weights.lua`: empty weight tables keyed by class and talent tree (1-3)
- `## Interface: 16001` (WoW Forever 1.60.1, taken from the ForeverDungeonJournal sample)

### Client API notes (learned from `docs/sample_addons/ForeverDungeonJournal`)
- WoW Forever runs on a modern client with retail-style APIs, not the Classic Era 1.15 API.
- **Specs:** `C_SpecializationInfo` reports only one class-wide spec (Shaman = ID 1489, tested in game). Talents are a `C_Traits` tree, one per class, with the three classic trees as its groups (`GetGroupDisplayInfoByTreeID`). RealScore's spec = the group with the most points spent (method from the sample's `CharacterSnapshot.lua`).
- The old talent API (`GetTalentTabInfo`, `GetNumTalentTabs`, `GetTalentInfo`) **does not exist**.
- `C_Item.GetItemStats` works and returns locale-independent keys, including Classic "Equip:" stats such as `ITEM_MOD_SPELL_HEALING_DONE_SHORT`.
- **Percent stats come back in tenths of a percent:** gloves with "+1.5% hit" return 15 (tested in game). Weights for % stats (hit, crit, ...) are therefore per 0.1%.
- Some values can be "secret" (`issecretvalue(v)`). Guard API results and wrap calls in `pcall`, as the sample does.

## Phase 1: Read the player's own gear and spec (done)
- `Systems/Gear.lua`: scans equipment slots 1-18 (skips shirt and tabard) and sums `C_Item.GetItemStats`. Items not cached yet are requested from the server and retried for up to ~5 s.
- `Systems/Spec.lua`: adds up talent points per tree from `C_Traits` and picks the tree with the most. Listens for talent and dual-spec changes (`TRAIT_CONFIG_UPDATED`, `ACTIVE_COMBAT_CONFIG_CHANGED`, ...), registering only events the client has.
- `Data/Stats.lua`: stat display order and localized labels
- `Commands.lua`: `/realscore stats`, `/realscore stats items`, `/realscore item <link>`
- Hook for later phases: `ns:OnPlayerChanged(reason)` is called when gear or spec changes ("gear" / "spec")
- **Tested in game (Shaman):** tree names, point counts and tree order are correct; gear and talent changes are detected (several talent events at once are combined into one check that reports only real changes).
- Known limits, handled in Phase 2: enchants are not included (`GetItemStats` ignores them), and the weapon DPS total adds main hand, off hand and ranged together.
- Gear stats are not character-sheet totals. The sheet also counts base stats, Agility→armor, talents (e.g. Shaman Toughness), buffs and enchants. RealScore rates gear, so it uses item stats only.

## Phase 2: Stat weights and RealScore formula (built, needs in-game testing)
- `Data/Stats.lua`: maps the game's stat keys to short RealScore names (STR, SP, HIT, ...). Hit, crit and haste are matched by pattern, because WoW Forever merged melee, ranged and spell hit/crit into one stat and the exact key isn't confirmed.
- `Data/Weights.lua`: starting weights for all 27 class/tree combinations, from rough Classic-era estimates. Units: the spec's main stat = 1.0 (Str/Agi, spell damage, or healing); percent stats per 0.1%.
- `Systems/Score.lua`: RealScore = Σ(stat × weight) over equipped items, rounded.
  - If an item reports one stat under several keys, it is counted once (the larger value).
  - Healers: an item's healing = max(healing, spell damage), since Forever's healing gear also carries spell damage.
  - Weapon DPS counts by slot (main hand, off hand, ranged); it is not summed across weapons.
  - Armor counts only for tanks (and very slightly for warriors). Character-sheet totals are not used.
- `/realscore score`: shows the score, each stat's amount × weight = points, stats the spec ignores, and any stat keys not recognized.
- **Decisions:**
  - Scores are comparable within a spec. Across specs they're only roughly comparable, because weights use per-spec units. Calibrate later with real characters (e.g. a per-spec scale factor).
  - Enchants are not counted yet (`GetItemStats` ignores them). Option for later: read the enchant ID from the item link and look it up in an enchant table.
  - Item set bonuses are not counted yet (would need set data).
- **To check in game:**
  - Do any "Unrecognized stats" show in `/realscore score`? Report them so they can be mapped.
  - Crit %, defense, MP5 and Expertise items in `/realscore item`, and what unit Expertise uses.
  - Do the scores look sensible across different characters and specs?

## Phase 3: Traditional Gear Score (built, needs in-game testing)
- `Systems/GearScore.lua`: the GearScoreLite formula, per item: `floor((ilvl - A) / B * slotModifier * 1.8618 * qualityScale)`
  - A, B by rarity, with a separate table for ilvl <= 120 (all of Classic)
  - Slot modifiers: 2H 2.0; head/chest/legs/1H/shield 1.0; shoulder/waist/feet/hands 0.75; neck/wrist/rings/cloak/trinkets 0.5625; ranged 0.3164
  - Grey/white items x0.005; legendary scored as epic x1.3
  - Hunters: melee weapons x0.3164, ranged x5.3224
  - Item level from `GetDetailedItemLevelInfo` when available
- Shown in `/realscore score` (and per item with `items`) when `showGearScore` is on (`/realscore gs` toggles it)
- Open question: WoW Forever item levels may differ from Classic's. If Forever rescaled them, the Gear Score range will differ from other Classic Gear Score addons.

## Phase 4: Display (built, needs in-game testing)
- `Systems/Player.lua`: keeps `ns.playerResult` (your score) up to date. It is recalculated 0.5 s after gear or talent changes, so several changes close together count once, and again 3 s after login.
- `UI/CharacterSheet.lua`: RealScore and GearScore at the bottom-left of the character model (moved from top-left, where it overlapped the head slot), with a breakdown of the top stats on hover. It anchors to `CharacterModelScene` / `CharacterModelFrame`.
- `UI/UnitTooltip.lua`: RealScore (with spec) and GearScore in player tooltips. Your own come from `ns.playerResult`; other players' from the session cache.
- `UI/ItemTooltip.lua`: the item's RealScore for your current spec and the difference vs what's equipped. Rings and trinkets compare with the weaker of the two; 2H compares with MH+OH; 1H with MH. Also the item's GearScore.
- Internal messages in `Core.lua` (`ns:On` / `ns:Fire`): LOGIN, PLAYER_CHANGED, PLAYER_SCORE_UPDATED, SETTINGS_CHANGED
- `/realscore toggle sheet|players|inspect|items` turns each display on or off
- Not handled yet: an off-hand item while wearing a 2H; items your class can't wear still get a score.

## Phase 5: Other players (built; sharing needs in-game testing)
- `Systems/Inspect.lua`: `NotifyInspect` → `INSPECT_READY` (4 s timeout, one inspect at a time, busy until `DoneInspecting`). Steps aside for anyone else's inspect: a hook on `NotifyInspect` spots calls by the inspect window or other addons, cancels ours and pauses automatic inspects for 10 s. `ClearInspectPlayer` only if the latest inspect was ours and the window is closed, one frame later (the window opens in its own `INSPECT_READY` handler, which runs after ours; clearing first left it with empty gear slots)
- Other players' talents come from the inspect trait config (`INSPECT_TRAIT_CONFIG_ID`, -1). Works in game (tested on a Protection Paladin).
- `/realscore score target [1-3] [items]`; `/realscore score 1-3` scores your own gear as another tree
- Session cache (`ns.scoreCache`), keyed by GUID, or by name if the GUID is secret. Players whose GUID and name are both secret can't be cached or shown in tooltips.
- Inspecting on mouseover: out of combat, inspect window closed, at most every 2 s, re-checked after 10 min. A result is discarded if the mouseover/target switched to another player while it was loading.
- `Systems/Share.lua`: RealScore users share their own score over the addon message channel (prefix `RealScore`), with group and guild:
  - Sent at login, when the score changes, and when the group grows. At most once per 15 s per channel; the latest score is sent when the wait ends.
  - Message `1:<CLASS>:<tree>:<RealScore or ->:<GearScore>`, parsed strictly; anything malformed is ignored
  - Stored by sender name (`Ambiguate(sender, "none")`, matched with `ns.UnitNameKey`)
  - Tooltips label it "shared". An inspected score takes its place, and a fresh shared score saves the mouseover inspect.
  - Unverified by nature: the other player's addon reports it
  - Setting `shareScores` (`/realscore toggle share`)

## Phase 6: Options and polish (built, needs in-game testing)
- `UI/Options.lua`: page under Options → AddOns → RealScore (`/realscore options`). It has checkboxes for every setting, the current spec with a count of your own weights, and a button to reset them.
- Weight overrides: saved in `RealScoreDB.weightOverrides[CLASS][tree][STAT]` and merged over the defaults.
  - `/realscore weights [1-3]` lists them, with your own values in green and the default shown next to each
  - `/realscore weight [1-3] <STAT> <value|reset>` and `/realscore weight [1-3] reset`
  - Changing weights rescores you and clears the cache of other players' scores
- Localization: `Localization.lua` (`ns.L["English text"]`, which falls back to English). UI text (tooltips, character sheet, settings) goes through it.
  - Stat names use the game's own translated strings where they exist; talent tree names come from the game for inspected and own talents
  - Chat command output stays English
  - No translations added yet: add a block per locale in `Localization.lua`
