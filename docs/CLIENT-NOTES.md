# WoW Forever client notes

Facts about the World of Warcraft: Forever client that RealScore depends on. Most were learned in game or from a working Forever addon (ForeverDungeonJournal), and several differ from what Classic Era documentation says. "Confirmed" means tested in game.

## The client

- **Interface number 16001** (WoW Forever 1.60.1). With a Classic Era number such as 11507 the addon list shows RealScore as "Incompatible". After a patch, check it with `/dump (select(4, GetBuildInfo()))` and update `## Interface:` in `RealScore.toc`. Confirmed.
- Forever runs a **modern client with retail-style APIs** (`C_Item`, `C_Traits`, `C_ClassTalents`, `TooltipDataProcessor`, the `Settings` panel API), not the Classic Era 1.15 API.

## Secret values

Some API results can be "secret": `issecretvalue(value)` is true and the addon must not compare or inspect them (doing so can raise an error). `UnitGUID` and `UnitName` can be secret.

- Check results with `ns.IsSecret` / `ns.Num`, and booleans with `ns.IsTrue` / `ns.IsFalse` instead of `== true`.
- Wrap API calls in `ns.Call` (pcall), since functions can be missing or fail.
- Register events through `ns:RegisterEventIfValid`; registering an event the client doesn't know raises an error.

## Specs and talents

- `C_SpecializationInfo` reports **one class-wide spec**, e.g. ID 1489 "Shaman". It says nothing about Elemental vs Enhancement. Confirmed.
- Talents are a **`C_Traits` tree, one per class**, with the three classic talent trees as its groups (`C_Traits.GetGroupDisplayInfoByTreeID`). The group order matches the game's talent window (confirmed for Shaman). RealScore's spec is the group with the most points spent.
- Your own talents: the config from `C_ClassTalents.GetActiveConfigID()` (follows dual spec).
- An inspected player's talents: config `Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID` (-1), after `INSPECT_READY`. Confirmed on a Protection Paladin.
- The old talent API (`GetTalentTabInfo`, `GetNumTalentTabs`, `GetTalentInfo`) **does not exist**.
- One talent change fires several events (`TRAIT_CONFIG_UPDATED`, `ACTIVE_COMBAT_CONFIG_CHANGED`, …), so RealScore combines them into one check.

## Items and stats

- `C_Item.GetItemStats(link)` works and returns locale-independent keys, including Classic "Equip:" stats such as `ITEM_MOD_SPELL_HEALING_DONE_SHORT`. It ignores enchants.
- **Enchants are in the tooltip data**: `C_TooltipInfo.GetInventoryItem("player", slot)` returns `lines`, and the enchant is the line with `type` 15 (`Enum.TooltipDataLineType.ItemEnchantmentPermanent`), `leftText` "Enchanted: Strength +5". Forever writes the stat before the number. Confirmed on a neck enchant. For another player, `GetInventoryItem("target", slot)` returns nothing once the inspect data is cleared; RealScore uses `C_TooltipInfo.GetHyperlink(link)` instead, since the item link carries the enchant ID (`item:<itemID>:<enchantID>:...`).
- **The enchant line often loads after the item**: in a December 2026 inspect log, 1142 of 1769 enchanted items had no enchant line on the first read, intermittently (the same enchant ID read fine on other items). `ns:ScanGear` counts these as `enchantsPending` and `ns:ScanGearWhenReady` waits for them.
- Item stat keys come with `_SHORT`, and hit and crit are one key each: `ITEM_MOD_HIT_RATING_SHORT`, `ITEM_MOD_CRIT_RATING_SHORT`, `ITEM_MOD_DEFENSE_SKILL_RATING_SHORT`, `ITEM_MOD_DODGE_RATING_SHORT` and so on. Enchant stats use the same keys.
- **Percent stats come back in tenths of a percent**: gloves with "+1.5% hit" return 15. Confirmed.
- Item data may not be cached yet: `C_Item.GetItemInfo` returns nothing until it is. Request it with `C_Item.RequestLoadItemDataByID` and try again.
- After an inspect, `GetInventoryItemLink(unit, slot)` can return nil for a while even though `GetInventoryItemID` already has the item. Those items count as "still loading", not empty. Confirmed (a geared Protection Paladin first scored 65).

## Hit

- **Hit is normalized**: one stat for melee, ranged and spells, on gear and from talents. A talent described for spells counts for melee hit on the character sheet. There is no separate spell hit. Confirmed.
- The exception is gear whose hit is "for ranged attacks only".
- Hit caps: **8% melee and ranged, 17% spells**. Confirmed.
- The character sheet's hit includes talents: 6.6% from gear + 2% from Tidal Focus showed as 8.6%. Confirmed.

## Inspecting

- `NotifyInspect(unit)` → `INSPECT_READY(guid)`. The inspect data is shared with the game's inspect window and other addons.
- The inspect window opens in its own `INSPECT_READY` handler, which runs after RealScore's. Calling `ClearInspectPlayer` in RealScore's handler left the window with empty gear slots. Confirmed and fixed (see [ARCHITECTURE.md](ARCHITECTURE.md#inspecting-other-players)).

## UI

- The character model is `CharacterModelScene` on newer clients, `CharacterModelFrame` on older ones.
- Tooltips: `TooltipDataProcessor.AddTooltipPostCall` with `Enum.TooltipDataType.Unit` / `.Item`; `OnTooltipSetUnit` / `OnTooltipSetItem` as a fallback.
- Settings: `Settings.RegisterCanvasLayoutCategory` + `Settings.RegisterAddOnCategory`, with `InterfaceOptions_AddCategory` as a fallback.
- **Don't open the game's menus** (`MenuUtil`, `UIDropDownMenu`, `EasyMenu`) from addon code. Opened by an addon, the menu system keeps frames tainted by it, and the next menu the game opens for itself (a unit's, with its secret name) fails with a secret-value error. Learned in ForeverDungeonJournal (see `Core/Journal.lua`, "ownmenu"). RealScore's settings dropdown is its own frame.
- Tooltips can be rebuilt with `GameTooltip:SetUnit(unit)`; RealScore does it after an inspect and when the details key changes (`MODIFIER_STATE_CHANGED`, key `LALT` / `RSHIFT` / `LCTRL` / ...). Confirmed.
- Addon messages: `C_ChatInfo.RegisterAddonMessagePrefix` / `C_ChatInfo.SendAddonMessage`, `CHAT_MSG_ADDON`.
- **Encoding**: `C_EncodingUtil.SerializeCBOR` and `C_EncodingUtil.CompressString(text, Enum.CompressionMethod.Deflate, Enum.CompressionLevel.Default)` should exist, since QuestieTrace's Forever build relies on them, but RealScore hasn't confirmed it in game yet. Which Deflate framing `CompressString` writes (raw, zlib) is also unconfirmed; `tools/inspect_log_to_sqlite.py` accepts raw, zlib and gzip. `C_EncodingUtil.EncodeBase64` is used if it exists; otherwise RealScore encodes base64 in Lua.
- A very long string (megabytes) in a single-line `EditBox` with `SetMaxLetters(0)` can be copied whole with Ctrl+A, Ctrl+C; a multi-line box stalls on it (from QuestieTrace).
- **Characters have a first name and a surname**: `UnitName(unit)` returns `"Lips", "Tinyheals"`, and the second result is the surname, not a realm (every "realm" in the inspect log is a different surname). Name keys, whisper targets and addon message senders use `"First Last"`, as the Attune addon does (`Attune_CharacterKey`); `"First-Last"` reads as a player on a realm named after the surname. Whispering `"First Last"` is unconfirmed in RealScore, but Attune relies on it.

## Reference addon

`docs/sample_addons/Attune` is the Attune addon for Forever (version 16001-51), whose messages RealScore reads for other players' raid attunements; `Attune.lua` (`CHAT_MSG_ADDON`, `Attune_SendRequestResults`, `Attune_SendPushInfo`) and `AttuneData.lua` (attunement and step IDs) are the useful parts.

`docs/sample_addons/ForeverDungeonJournal` is a popular, working Forever addon kept for reference (not part of this repository; the folder is in `.gitignore`). Useful files: `Systems/CharacterSnapshot.lua` (talents through `C_Traits`), `Systems/VersionCheck.lua` (addon messages), `Systems/OptionsPanel.lua` (settings page), `Systems/ItemCharges.lua` (tooltip post-calls).
