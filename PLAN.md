# RealScore Plan

Target client: **World of Warcraft: Forever** (Classic-based, level 60, 9 classes, dual spec).

## Phase 0: Project shell (done)
- `RealScore.toc`: addon manifest, SavedVariables `RealScoreDB`
- `Core.lua`: namespace, event dispatch, saved-variable defaults, `/realscore` (`/rscore`) commands
- `Data/Weights.lua`: empty weight tables keyed by spec ID
- `## Interface: 16001` (WoW Forever 1.60.1, taken from the ForeverDungeonJournal sample)

### Client API notes (learned from `docs/sample_addons/ForeverDungeonJournal`)
- WoW Forever runs on a modern client with retail-style APIs, not the Classic Era 1.15 API.
- Specs come from `C_SpecializationInfo.GetSpecialization()` → `GetSpecializationInfo(index)` and use retail spec IDs (Druid has 4 specs: 102-105).
- The old talent API (`GetTalentTabInfo`, `GetNumTalentTabs`, `GetTalentInfo`) **does not exist**.
- `C_Item.GetItemStats` works and returns locale-independent keys, including Classic "Equip:" stats such as `ITEM_MOD_SPELL_HEALING_DONE_SHORT`.
- Some values can be "secret" (`issecretvalue(v)`). Guard API results and wrap calls in `pcall`, as the sample does.

## Phase 1: Read the player's own gear and spec
- Loop over equipment slots 1-19 (skip shirt and tabard), get links with `GetInventoryItemLink("player", slot)`
- Get each item's stats with `C_Item.GetItemStats` and sum them (it may return empty until the item data is cached)
- Detect the spec ID with `C_SpecializationInfo` (dual spec: re-score on `PLAYER_SPECIALIZATION_CHANGED` or the equivalent event)
- Debug command `/realscore stats` that prints the stat totals and the detected spec
- **Still to check:** whether hit %, crit %, defense and MP5 all come back from `GetItemStats` (healing and spell damage are confirmed by the sample). Fall back to scanning the tooltip only where they don't.

## Phase 2: Stat weights and RealScore formula
- Research weights for each spec (28 specs, keyed by spec ID) and fill in `Data/Weights.lua`
- Score = Σ(stat × weight), then scale to a readable number
- Decide how to count weapon DPS, armor, set bonuses and enchants

## Phase 3: Traditional Gear Score
- ilvl/rarity-based formula (adapt a known Classic Gear Score formula)
- Shown or hidden by the `showGearScore` setting

## Phase 4: Display
- Character sheet: RealScore (and Gear Score) on the paperdoll
- Tooltips: show a score when hovering over players (needs inspect data, see Phase 5)
- Item tooltips: show what the item is worth for your current spec, and whether it beats what you have equipped

## Phase 5: Other players (inspect)
- `NotifyInspect` → `INSPECT_READY`, then read their gear and spec (`GetInspectSpecialization(unit)`, still to check in this client)
- Cache results by player GUID, with a cooldown so inspect requests don't get throttled
- Optional: share scores between RealScore users over an addon message channel

## Phase 6: Options and polish
- Settings panel (Interface → AddOns) for the slash command toggles
- Let users override stat weights
- Localization of display strings
