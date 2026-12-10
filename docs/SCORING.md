# Scoring

RealScore shows three numbers for a character. This document explains how each is calculated, which values are confirmed in game, and what is still open.

| | Answers | Source |
|---|---|---|
| **RealScore** | How strong is this gear for this spec? | `Systems/Score.lua`, `Data/Weights.lua` |
| **Milestones** (a star each) | Has this character reached the milestones that matter for this role (hit cap, crit immunity, raid attunements, …)? | `Systems/Rank.lua`, `Data/Ranks.lua` |
| **GearScore** | The traditional item-level score other addons show | `Systems/GearScore.lua` |

## RealScore

RealScore = Σ (stat amount × weight) × spec scale over all equipped items, rounded.

- **Stats** come from `C_Item.GetItemStats` for each equipped item (slots 1–18, except the shirt). The game's keys are mapped to RealScore names in `Data/Stats.lua`; unknown keys are listed under "Unrecognized stats" in `/realscore score`.
- **Spec**: the talent tree with the most points (`Systems/Spec.lua`). With no points spent or two trees tied there is no spec and no RealScore; `/realscore score 1-3` scores as a chosen tree.
- **Weights**: `Data/Weights.lua`, one table per class and tree, with the user's own values (`/realscore weight`) on top.
  - Units: the spec's main stat = 1.0 (Strength/Agility for physical specs, spell damage for casters, healing for healers).
  - Percent stats (hit, crit, haste, dodge, parry, block) come back in tenths of a percent (1.5% hit = 15), so their weights are per 0.1%.
  - Stats a table leaves out count 0.
- **Item rules:**
  - A stat reported under several keys on one item (e.g. melee and spell hit) counts once, the larger value.
  - Hit is one stat in WoW Forever, for melee, ranged and spells. Hit "for ranged attacks only" is a separate stat, `RANGED_HIT`, which only Hunters weigh. If an item reports both, `RANGED_HIT` keeps only the extra, so nothing counts twice.
  - Healers: an item's healing is the larger of its healing and spell damage (Forever's healing gear also carries spell damage).
  - Weapon DPS counts by slot: `MH_DPS`, `OH_DPS`, `RANGED_DPS`.
- **Hit cap:** gear hit counts in full only up to the hit cap. The cap is the Hit cap milestone's target (8% physical, 17% casters, or your own from `/realscore cap`), and hit from talents fills it first: with 2% from talents, gear needs 6%. Hit past the cap keeps a share of its weight, by role (`ns.HIT_PAST_CAP` in `Data/Weights.lua`): melee, ranged and tanks 0, casters 0.25 (landing a key spell on something that resists more than a boss). Every point of the gear's hit loses the same share, so each item keeps its part. Healers have no hit cap.
  - Specs that also cast damage spells (`ns.HIT_SPELL_CAP_SPECS`) keep more of it up to the caster hit cap (the Hit cap milestone's default caster target, 17%), since hit is one stat in Forever and still helps their spells there; past the caster cap the role's share applies. Enhancement Shaman (shocks, Lightning Bolt) keeps 0.3, a guess to tune. Example: 14% hit from talents (Tidal Focus 5 ranks, Maelstrom Weapon 5 ranks, both confirmed) and 7% from gear: the first 3% of the gear's hit counts 0.3 of its weight, the other 4% nothing, so 13% of the gear's hit weight is kept overall.
- **Talents that convert stats** (`ns.TALENT_WEIGHTS` in `Data/Weights.lua`) raise a weight for whoever has learned them: the talent's share × the weight of the stat it gives is added to the stat it reads. Learned talents are found by their English name.
  - Mental Dexterity (Shaman, new in WoW Forever): attack power equal to 33 / 66 / 100% of Intellect. With 3 ranks an Enhancement Shaman's Intellect weight is 0.15 + 1 × 0.5 (AP) = 0.65. Confirmed (the talent is found by name in game).
  - `/realscore weights` and `/realscore score` show what talents added.
- **Enchants** count, for everyone (yourself and inspected players). `GetItemStats` leaves them out, so `Systems/Gear.lua` reads the enchant line from the item's tooltip data (`C_TooltipInfo.GetHyperlink`, line type `ItemEnchantmentPermanent`), e.g. "Enchanted: Strength +5", and turns the text into stats. Named enchants without numbers (Crusader, Fiery Weapon) and wording it doesn't know count nothing; `/realscore item` and `/realscore stats items` show what was read. Holding the details key shows a RealScore as items + enchants ("669 (631+38)"); the enchants' part is the score minus the same gear scored without enchants, so it includes their effect on the hit cap.
- **Not counted:** item set bonuses, base stats, other talents and buffs. RealScore rates gear, not character-sheet totals.
- **Comparing:** scores are meant to compare across specs as well as within one: equal scores mean equally well geared for their spec (see Spec scale below), not equal damage or healing. If one spec in good gear still scores far behind, that is more likely the game's class balance than RealScore.

The starting weights are rough Classic-era estimates and need tuning with real characters.

### Spec scale

Weights are written in each spec's own units (its main stat = 1.0), but equally good gear doesn't give every spec the same total: healing gear carries a lot of healing, every tank item comes with plate armor, and weapon DPS drives physical scores. So each spec's weights are multiplied by one scale factor (`ns.SpecScale` in `Systems/Score.lua`):

`spec scale = item budget of the main stat ÷ the main stat's weight`

- **Main stat:** the role's main stat (`ns.ROLE_MAIN_STATS` in `Data/Weights.lua`) the spec weights highest: Strength or Agility for melee, Agility for ranged, spell damage for casters, healing for healers, Stamina for tanks.
- **Item budget** (`ns.STAT_BUDGET` in `Data/Stats.lua`): Strength and Agility 1, spell damage 1.18, healing 0.83, Stamina 0.69. Since every spec weights its main stat 1.0, these are the role scales.
- **Fitted from inspect logs**, not from Classic's item costs (spell damage 0.86, healing 0.45), which miss what drives the scores. GearScore is item-level based, so at the population level it measures how good gear is the same way for every spec. The budgets make each role's median RealScore ÷ GearScore at level 60 match melee's (0.715):

  | Role | Players (level 60) | RealScore ÷ GearScore, scale 1 | Budget |
  |---|---|---|---|
  | Melee | 123 | 0.715 | STR/AGI 1 (anchor) |
  | Ranged | 41 | 0.677 | AGI 1 (left as is: Agility is also melee's main stat, and 5% is within noise) |
  | Caster | 101 | 0.604 | SP 1.18 |
  | Healer | 47 | 0.859 | HEAL 0.83 |
  | Tank | 39 | 1.032 | STA 0.69 |

  Data: the first shared export (December 2026), 779 players, of whom 351 were level 60 with at least 15 items (players wearing their other spec's gear, scoring under 0.2 × GearScore, left out). Mean and median agree within 0.01; levels 55–59 (52 players) point the same way. Tank armor stays at 0.05 per point: with about 6,000 armor and 6,000 health against a level 63 boss, a point of armor adds about 0.05 of a Stamina point's effective health, so it compares tank items correctly; the free armor's effect across roles is what the tank budget corrects.
- The result: equally good gear scores about the same for every role, at the level of melee scores.
- The user's own main-stat weight counts: setting healing to 2 scales the spec by 0.5, so the other weights become relatively smaller instead of the score doubling.
- Score breakdowns (`/realscore score`, the character sheet with Alt) show the weights already scaled, so amount × weight = points still adds up. `/realscore weights` shows the weights as written, and the scale.
- Talents that raise a weight (`ns.TALENT_WEIGHTS`) don't change the scale.

**Refitting.** Run `tools/inspect_log_to_sqlite.py` over the exports and compute, per role, the median `real_score / gear_score` of `latest_snapshots` at level 60; a role's new budget is its current budget × melee's median ÷ its median. Within a role specs still differ (at level 60, Rogues around 600 against Retribution Paladins around 450 in similar gear): that is the weights within the specs, the next thing to tune. A further check would be reference sets per spec (pre-raid and raid best in slot), which could also drive best-in-slot milestones (below).

### Item tooltips

An item's own RealScore for your current spec, and the difference against what you wear in that slot:

- hit is worth what it adds to the rest of your gear, so past your hit cap it counts less, and the difference is how much your RealScore would change;
- enchants are left out on both sides, so the items themselves are compared: a new unenchanted item isn't marked down for your current enchant;
- rings and trinkets compare with the weaker of your two;
- a two-hander compares with main hand + off hand;
- "(equipped)" when it is the item you wear, with its worth without its enchant.

Not handled yet: an off-hand while you wear a two-hander, and items your class can't use still get a score.

## Milestones

One star for each milestone reached. Only the milestones a role can reach are shown, so roles have different numbers of stars (tanks 3, damage dealers and healers 2 for now). They show whether the gear has reached the caps that matter (for healers, enough healing for a raid), and whether the character is attuned to the raids; RealScore itself also stops counting hit in full past the hit cap. The code calls it Gear Rank (`ns.GearRank`, `rank`).

- **Role** per class and tree, in `ns.SPEC_ROLES`: melee, ranged, caster, tank or healer. Feral Combat counts as melee for now, because cat and bear share the tree.
- **Milestones** in `ns.MILESTONES`. Each has a stat, a default target per role (roles without a target don't have that milestone), and how to add talents, base values and the game's own number.
- **Amounts are totals**, like the character sheet's:
  - Yourself: the game's own number (`GetHitModifier` / `GetSpellHitModifier`, the larger; `UnitDefense`), which includes talents, enchants and buffs. It's ignored if it comes out below what gear alone gives.
  - Other players: base + gear (with enchants) + talents. Their buffs can't be seen.
- **Talents** (`Systems/Talents.lua`): each learned talent's description is read for hit ("chance to hit … by 1%", "resist your … spells") and defense ("Defense skill by 2"), using `C_Traits.GetTraitDescription(entry, rank)` and falling back to the spell description × rank. Any talent hit counts as plain hit, because hit is normalized in Forever, except hit for specific abilities (sentences naming traps or Feign Death, as in Survival Tactics), which doesn't count. English descriptions only for now.
- **Targets** can be changed per spec with `/realscore cap [1-3] <hit|defense> <value|reset>`.
- Your own rank updates when gear or talents change, not when a buff comes or goes.

| Milestone | Roles | Default target | Status |
|---|---|---|---|
| Hit cap | melee, ranged, tank | 8% hit | Confirmed (WoW Forever cap) |
| Hit cap | caster | 17% hit | Confirmed (WoW Forever cap) |
| Crit immunity | tank | 440 defense (300 base at level 60 + 140) | Classic's number against level 63 bosses; unconfirmed in Forever |
| Healing readiness | healer | 85% of the class's pre-raid best-in-slot healing over a 5-minute fight | Experimental (below) |
| Raid attunements | all | Attuned to every raid in `ns.ATTUNEMENTS` (Onyxia's Lair for now) | Fixed target |

Confirmed example: an Enhancement Shaman with 6.6% hit from gear and 2 ranks of Tidal Focus (Restoration, 1% hit per rank) has 8.6% on the character sheet.

**Raid attunements** isn't a stat total: a star when the character is attuned to every raid in `ns.ATTUNEMENTS` (`Data/Ranks.lua`). An attunement is done when any of its quests is completed: for Onyxia's Lair, Drakefire Amulet (6502, Alliance) or Blood of the Black Dragon Champion (6602, Horde). Progress counts raids ("0 / 1 raids"), and the details name the raids still missing.

- Yourself: `C_QuestLog.IsQuestFlaggedCompleted`, checked again when you turn in an attunement quest.
- Other players: their quests can't be read through an inspect. Two sources:
  - RealScore users share theirs in the score message (`Systems/Share.lua`).
  - The Attune addon (`Systems/AttuneAddon.lua`): after scoring a player whose attunements are still unknown, RealScore whispers their Attune one silent survey per session, and Attune answers with every step it has recorded. Attune's guild pushes (sent when someone completes a step) are read too. An attunement counts as done when Attune reports any of its `attuneSteps`.
  - Where both say something, RealScore's share wins (it reads the quests themselves). Attunements that arrive after the inspect update the cached stars and the tooltip.
  - For anyone else the milestone is "unknown": it gives no star, but still counts toward the role's number of stars.
- Adding a raid: add an entry with a new `flag` (2, 4, 8, ...) to `ns.ATTUNEMENTS`, with its quest IDs and Attune's step keys for it (`AttuneData.lua` in Attune: the "Turn In" step of the final quest and the "End" step). Never change or reuse a flag: other RealScore versions read them. A version that doesn't know a raid yet sends it as unknown, not as missing.

### Healing readiness (experimental)

A star when a healer's gear lets them heal at least 85% as much over a 5-minute boss fight as their class's best pre-raid gear. It is new and may change with feedback: does it match who is ready to raid?

**The model** (`Data/Healing.lua`, `Systems/Healing.lua`):

```
mana    = (mana without gear + 15 x Intellect) + (MP5 + Spirit regen while casting) x 60 + 5,700 (consumables)
casts   = min(300 s / cast time, mana / spell cost)
healing = casts x (spell's heal + coefficient x healing power)
```

- **Spirit:** WoW Forever's out-of-combat regen is 0.625 x Spirit + 31.25 MP5. While casting, only a talent keeps part of it: Meditation (Priest) 50%, Reflection (Druid) 50%, Mindfulness (Shaman) 50%, Reverence (Paladin) 30%. Also counted: Mental Strength (+10% mana), Divine Intellect (+10% Intellect), Living Spirit (+15% Spirit), Spiritual Guidance (25% of Spirit as healing power).
- **The spell:** a mana-efficient rank of each class's main raid heal: Greater Heal rank 1, Healing Touch rank 7, Chain Heal rank 1 (three targets), Flash of Light rank 6. Over 5 minutes every healer runs out of mana before time, so the spell's cost and cast time cancel out of the percent; what matters is its base heal against its coefficient.
- **Consumables:** two Major Mana Potions and a Dark Rune (5,700 mana).
- What a point of each stat is worth at the pre-raid set, healing power = 1:

  | Class | Intellect | Spirit | MP5 |
  |---|---|---|---|
  | Priest | 1.50 | 1.96 | 5.46 |
  | Druid | 1.31 | 1.88 | 5.22 |
  | Shaman | 1.01 | 1.26 | 4.04 |
  | Paladin | 1.50 | 1.02 | 5.45 |

  These value mana more than RealScore's healer weights do: RealScore rates gear for a spec in general, this milestone asks whether the mana lasts a boss fight.

**Gear** counts the items' own stats, without enchants, the same as the reference sets. An item's healing is the larger of its healing and spell damage, as in RealScore.

**Talents** are the player's own, read by English name. When none can be read (or none are found, as in other languages), the class's usual ones are assumed (the tooltip says so): every logged healer had them.

**Reference sets** (`ns.HEALER_REFERENCES`), one per healer class (Discipline and Holy Priests share one), picked by `tools/healer_reference.py` from the inspect logs:

- **Pre-raid:** the best set from everything timesaver.gg, MythicSim and ConquestCapped recommend for the class (December 2026), scored with the same model. Recommended items with no stats in the logs yet are left out, mostly Forever's new crafted sets (Pauldrons of Conviction, Grovekeeper, Elderwild, Dawnbringer, ...). The tool lists them; rerun it as logs fill in, and the sets will get stronger.
- **Raid:** the same plus the Barrow Deeps, Hyjal Summit and Onyxia's Lair items known so far (datamined loot lists; Forever shows raid items only once someone loots them). Raid gear trades healing for Intellect and Spirit, so the raid sets are only 5-12% above the pre-raid sets for now. Shown in the details, not used for the star.
- **The target, 85%:** 28 of the 50 logged level-60 healers reach it (median 87%, December 2026).

**Shown:** progress as "87.3% / 85%"; with the details key, the healing over the fight, the pre-raid set's, and the percent of the raid set. `/realscore rank` details add the gear totals and the fight's mana. `/realscore diag healer` prints the model's numbers for your character next to the game's (mana, regen while casting, healing power, the spell's cost, cast time and description), to confirm the starting values.

**Refitting:** build the database (`tools/inspect_log_to_sqlite.py`), then `python tools/healer_reference.py realscore_log.db` prints the new `ns.HEALER_REFERENCES` and how the logged healers compare with the sets (`--players` lists them). Add items to its candidate lists as guides change.

### Ideas for the next milestones

- Casters: spell damage thresholds after the hit cap
- Melee and tanks: Expertise cap, once its unit is known
- Tanks: an effective-health threshold (stamina and armor)
- Everyone: best-in-slot milestones. A star when the gear's RealScore is within reach of the spec's pre-raid best-in-slot set (e.g. 90% of it), and another for its raid best-in-slot set. Needs a reference item list per spec, scored the same way, which also serves to check the spec scales.

## GearScore

The GearScoreLite formula, per item:

`floor((itemLevel - A) / B × slotModifier × 1.8618 × qualityScale)`, at least 0.

- A and B depend on rarity, with a separate table for item level ≤ 120 (all of Classic).
- Slot modifiers: two-hander 2.0; head, chest, legs, one-hander, shield, held in off hand 1.0; shoulder, waist, feet, hands 0.75; neck, wrist, finger, back, trinket 0.5625; ranged, thrown, relic 0.3164.
- Poor and common items × 0.005; legendary items scored as epic × 1.3.
- Hunters: melee weapons × 0.3164, ranged weapon × 5.3224.
- Item level from `GetDetailedItemLevelInfo` when available.

If WoW Forever rescaled item levels, its GearScore range will differ from other Classic GearScore addons.

## Open questions to check in game

- Stat keys for crit, defense, MP5 and Expertise (`/realscore item <link>`), and what unit Expertise uses.
- The key for hit "for ranged attacks only" (assumed `ITEM_MOD_HIT_RANGED_RATING(_SHORT)`).
- Whether defense on items is defense skill, and whether 440 total defense makes a tank crit-immune in Forever.
- What `GetHitModifier` returns in Forever: the full total or only the part not from gear (`/realscore diag`).
- Whether scores look sensible across characters and specs (weight calibration and spec scales).
- Whether the role scales fitted from the first export hold up with more players' exports, and for the specs with few players so far (Destruction Warlock, Fire Mage, Assassination Rogue).
- Whether Forever rescaled item levels (GearScore range).
- The Healing readiness model's starting values (`/realscore diag healer`): the spells' heal, base mana and base Spirit, and the Spirit regen formula and talents (from a player's forum post).
