"""Healer reference sets for the Healing readiness milestone.

Picks each healer class's best pre-raid and raid set from candidate item
lists, scored with the same fight model as the addon (Systems/Healing.lua),
and prints the totals as Lua for ns.HEALER_REFERENCES in Data/Healing.lua.
Also prints how the logged level-60 healers compare with the pre-raid set,
to choose the milestone's target.

Item stats come from the inspect database (the game's own WoW Forever
numbers), so build it first:

    python tools/inspect_log_to_sqlite.py <logs and exports> -o realscore_log.db
    python tools/healer_reference.py realscore_log.db

Candidates without stats in the database are listed as missing: once someone
with RealScore's log on inspects a player wearing one, it is counted. Raid
items still too rare for the logs have their stats below (RAID_EXTRA),
from datamined loot lists.

Keep CLASSES, TALENTS and the constants in step with Data/Healing.lua.
"""

import argparse
import sqlite3
import statistics

# ---- the fight model (mirror of Data/Healing.lua) ----------------------------
FIGHT_SECONDS = 300
MANA_PER_INT = 15
SPIRIT_REGEN_PER_SPIRIT = 0.625   # out-of-combat MP5 per Spirit
SPIRIT_REGEN_BASE = 31.25
EXTERNAL_MANA = 5700              # 2 Major Mana Potions + 1 Dark Rune

CLASSES = {
    # mana0: mana without gear, spirit0: Spirit without gear, spell: the heal cast all fight
    "PRIEST":  dict(mana0=2956, spirit0=130, heal=956, coefficient=0.857, cost=315, cast=2.5),
    "DRUID":   dict(mana0=2614, spirit0=120, heal=1100, coefficient=1.0, cost=360, cast=3.0),
    "SHAMAN":  dict(mana0=2535, spirit0=110, heal=602, coefficient=1.25, cost=260, cast=2.5),
    "PALADIN": dict(mana0=2582, spirit0=95, heal=365, coefficient=0.429, cost=140, cast=1.5),
}
TALENTS = {
    "PRIEST": {"Meditation": dict(regen=0.5 / 3), "Mental Strength": dict(mana=0.02),
               "Spiritual Guidance": dict(spirit_heal=0.05)},
    "DRUID": {"Reflection": dict(regen=0.5 / 3), "Living Spirit": dict(spirit=0.05)},
    "SHAMAN": {"Mindfulness": dict(regen=0.5 / 3)},
    "PALADIN": {"Reverence": dict(regen=0.3 / 2), "Divine Intellect": dict(intellect=0.02)},
}
# Talents assumed when another player's can't be read (and for choosing the sets):
# what every logged healer of the class had.
TYPICAL = {
    "PRIEST": {"Meditation": 3, "Mental Strength": 5, "Spiritual Guidance": 5},
    "DRUID": {"Reflection": 3, "Living Spirit": 3},
    "SHAMAN": {"Mindfulness": 3},
    "PALADIN": {"Reverence": 2, "Divine Intellect": 5},
}


def fight_healing(cls, talents, gear):
    k = CLASSES[cls]
    eff = dict(regen=0, mana=0, intellect=0, spirit=0, spirit_heal=0)
    for name, rank in talents.items():
        for key, per in TALENTS[cls].get(name, {}).items():
            eff[key] += per * rank
    spirit = (k["spirit0"] + gear["SPI"]) * (1 + eff["spirit"])
    pool = (k["mana0"] + MANA_PER_INT * gear["INT"] * (1 + eff["intellect"])) * (1 + eff["mana"])
    regen = gear["MP5"] + eff["regen"] * (SPIRIT_REGEN_PER_SPIRIT * spirit + SPIRIT_REGEN_BASE)
    mana = pool + regen * FIGHT_SECONDS / 5 + EXTERNAL_MANA
    power = gear["HEAL"] + eff["spirit_heal"] * spirit
    casts = min(FIGHT_SECONDS / k["cast"], mana / k["cost"])
    return casts * (k["heal"] + k["coefficient"] * power)


# ---- candidates ---------------------------------------------------------------
# Pre-raid: every item timesaver.gg, MythicSim or ConquestCapped recommend for
# the class (December 2026).
PRE_RAID = {
    "PRIEST": """Mooncloth Circlet|Animated Chain Necklace|Pauldrons of Conviction|Hide of the Wild|Truefaith Vestments|Nethergeld Cuffs|Mooncloth Gloves|Wisdom of the Timbermaw|Padre's Trousers|Swarmtender's Footpads|Fordring's Seal|Emerald Flame Ring|Royal Seal of Eldre'Thalas|Second Wind|Hammer of Revitalization|Tome of Divine Right|Torch of Light|Leggings of Conviction|Royal Seal of Alexis|Devout Crown|Devout Mantle|Devout Robe|Virtuous Bracers|Theramore Handwraps|Raider Handwraps|Virtuous Belt|Virtuous Sandals|Mindtap Talisman|Glowing Brightwood Staff|Wand of Eternal Light|Horizon Choker|Shroud of the Exile|Virtuous Wraps|Hands of the Exalted Herald|Virtuous Crown|Mooncloth Shoulders|Virtuous Robe|Virtuous Mitts|Penitent's Cinch|Virtuous Skirt|Band of Mending|Blessed Band of Light|Serenity Field|Gift of the Elven Magi|Penelope's Rose""",
    "DRUID": """Living Crown|Animated Chain Necklace|Grovekeeper Pauldrons|Hide of the Wild|Forest's Embrace|Bracers of Prosperity|Mender's Leather Gauntlets|Elderwild Waistcord|Elderwild Pants|Grovekeeper Boots|Fordring's Seal|Ring of Nature's Cycles|Royal Seal of Eldre'Thalas|Second Wind|Masterwork Crimson Hammer|Penelope's Rose|Wildheart Cowl|Wildheart Spaulders|Robes of the Exalted|Bleak Howler Armguards|Hands of the Exalted Herald|Caretaker's Cord|Leggings of Arcana|Wildheart Boots|Emerald Flame Ring|Mindtap Talisman|Glowing Brightwood Staff|Idol of Rejuvenation|Dragon's Eye|Feralheart Mantle|Amplifying Cloak|Embrace of the Wind Serpent|Feralheart Bindings|Feralheart Gauntlets|Devout Skirt|Feralheart Sandals|High Clerist's Seal|Serenity Field|Gift of the Elven Magi|Idol of Synthesis""",
    "SHAMAN": """Living Crown|Animated Chain Necklace|Eternity Pauldrons|Hide of the Wild|Red Dragonscale Breastplate|Loomguard Armbraces|Harmonious Gauntlets|Eyestalk Cord|Legplates of the Chromatic Defier|Spiritcaller Greaves|Fordring's Seal|Emerald Flame Ring|Second Wind|Cleansed Vilebranch Icon|Hammer of Revitalization|Evergreen Shield|Royal Seal of Alexis|Jewel of the Guard Captain|Tribal War Feathers|Tooth of Gnarr|Wildheart Spaulders|Robes of the Exalted|Padre's Trousers|Boots of the Full Moon|Serenity Field|Royal Seal of Eldre'Thalas|Glowing Brightwood Staff|Totem of Thunder|Masterwork Crimson Hammer""",
    "PALADIN": """Living Crown|Animated Chain Necklace|Dawnbringer Shoulders|Hide of the Wild|Breastplate of Salvation|Loomguard Armbraces|Harmonious Gauntlets|Eyestalk Cord|Martyr's Legplates|Broodwatcher's Treaders|Fordring's Seal|Emerald Flame Ring|Royal Seal of Eldre'Thalas|Sanctified Orb|Hammer of Revitalization|Evergreen Shield|Royal Seal of Alexis|Second Wind|Jewel of the Guard Captain|Tooth of Gnarr|Mantle of the Timbermaw|Soulforge Breastplate|Theramore Handwraps|Raider Handwraps|Belt of the Archmage|Padre's Trousers|Soulforge Treads|Band of Rumination|Mindtap Talisman|Burst of Knowledge|Hammer of the Grand Crusader|Libram of Economy|Lei of the Lifegiver|Penelope's Rose|Masterwork Crimson Hammer""",
}

# Raid items (Barrow Deeps, Hyjal Summit, Onyxia's Lair) from datamined loot
# lists (timesaver.gg, coachcarry.com, umbralmarket.com, wowforeverraid.com,
# December 10 2026); the database's own stats win when an item is in it.
# (name, item ID, slot, armor or weapon type, healing, Intellect, Spirit)
RAID_EXTRA = [
    ("Crystalheart Skullcap", 278914, "head", "mail", 55, 24, 23),
    ("Moonmist Mask", 278929, "head", "leather", 29, 19, 27),
    ("Auroral Epaulets", 278607, "shoulder", "leather", 26, 21, 0),
    ("Spritewing Mantle", 278263, "shoulder", "cloth", 24, 14, 0),
    ("Dawnbloom Bracers", 278545, "wrist", "plate", 18, 16, 0),
    ("Spiritbound Wristguards", 278257, "wrist", "mail", 29, 0, 18),
    ("Venomclasp Gauntlets", 278938, "hands", "plate", 31, 0, 0),
    ("Starcaller Cord", 279489, "waist", "mail", 18, 20, 0),
    ("Webwoven Sash", 278659, "waist", "cloth", 13, 0, 24),
    ("Cabochon-Stitched Leggings", 278663, "legs", "leather", 15, 24, 0),
    ("Wildweave Pants", 278389, "legs", "cloth", 26, 23, 0),
    ("Garb of Endless Gleam", 278662, "chest", "cloth", 29, 0, 18),
    ("The Tangleclaw", 278668, "mh", "fist", 94, 8, 0),
    ("Moonwoven Leggings", 278203, "legs", "cloth", 22, 15, 0),
    ("Dreamcaller's Visage", 278206, "head", "mail", 40, 13, 0),
    ("Moonwake Bands", 278210, "wrist", "cloth", 15, 10, 12),
    ("Votive Ring", 278519, "finger", "any", 33, 10, 11),
    ("Bandalar's Grasp", 278209, "mh", "fist", 94, 0, 10),
    ("Blightbark Hauberk", 278251, "chest", "mail", 27, 0, 21),
    ("Gloves of Unbound Thought", 279485, "hands", "leather", 12, 26, 0),
    ("Legguards of the Last Stand", 278267, "legs", "plate", 14, 21, 0),
    ("Pauldrons of Zin-Azshari", 278526, "shoulder", "plate", 18, 13, 0),
    ("Miststalker Leggings", 278414, "legs", "leather", 36, 26, 0),
    ("Robe of Unseen Whispers", 278420, "chest", "cloth", 40, 18, 19),
    ("Helm of the Murkwatch", 278417, "head", "mail", 23, 17, 12),
    ("Gloomhide Chestguard", 278422, "chest", "mail", 46, 15, 31),
    ("Patient Terror Pauldrons", 278425, "shoulder", "plate", 24, 14, 16),
    ("Girdle of the Drowned", 278424, "waist", "plate", 14, 13, 0),
    ("Wand of Forgotten Wails", 278226, "ranged", "wand", 13, 7, 0),
    ("Shroud of Bygone Thrones", 278514, "back", "any", 0, 11, 0),
    ("Cincture of Possession", 278428, "waist", "cloth", 7, 13, 0),
    ("Rothide Handguards", 278430, "hands", "leather", 37, 14, 0),
    ("Pauldrons of the Hollow God", 278431, "shoulder", "mail", 12, 21, 0),
    ("Specterskin Bracers", 278434, "wrist", "cloth", 26, 0, 13),
    ("Soulwake Gauntlets", 278438, "hands", "mail", 24, 0, 18),
    ("Sunken Spaulders", 278442, "shoulder", "leather", 24, 0, 21),
    ("Stagspeaker Sash", 279491, "waist", "cloth", 29, 12, 21),
    ("Phantomspeaker Mask", 278450, "head", "mail", 31, 23, 21),
    ("Robe of Veiled Stars", 278299, "chest", "cloth", 37, 13, 0),
    ("Phasewalkers", 278301, "feet", "mail", 28, 17, 0),
    ("Wand of Pale Light", 278305, "ranged", "wand", 22, 0, 0),
    ("Moonstep Slippers", 278306, "feet", "cloth", 31, 0, 0),
    ("Starfall Leggings", 278309, "legs", "mail", 40, 0, 22),
    ("Eventide Blade", 278221, "mh", "sword", 94, 0, 0),
    ("Crown of Vigilance", 278451, "head", "plate", 35, 27, 17),
    ("Gallowsbough", 278664, "2h", "staff", 176, 31, 21),
    ("Matron's Call", 278551, "mh", "mace", 176, 0, 10),
]
CAN_USE = {
    "PRIEST": {"cloth", "any", "wand", "staff", "mace", "dagger"},
    "DRUID": {"cloth", "leather", "any", "staff", "mace", "dagger", "fist"},
    "SHAMAN": {"cloth", "leather", "mail", "any", "staff", "mace", "dagger", "fist", "axe"},
    "PALADIN": {"cloth", "leather", "mail", "plate", "any", "mace", "sword", "axe"},
}

SLOTS = {
    "INVTYPE_HEAD": "head", "INVTYPE_NECK": "neck", "INVTYPE_SHOULDER": "shoulder", "INVTYPE_CLOAK": "back",
    "INVTYPE_CHEST": "chest", "INVTYPE_ROBE": "chest", "INVTYPE_WRIST": "wrist", "INVTYPE_HAND": "hands",
    "INVTYPE_WAIST": "waist", "INVTYPE_LEGS": "legs", "INVTYPE_FEET": "feet", "INVTYPE_FINGER": "finger",
    "INVTYPE_TRINKET": "trinket", "INVTYPE_2HWEAPON": "2h", "INVTYPE_WEAPONMAINHAND": "mh", "INVTYPE_WEAPON": "mh",
    "INVTYPE_HOLDABLE": "oh", "INVTYPE_SHIELD": "oh", "INVTYPE_RANGEDRIGHT": "ranged", "INVTYPE_RELIC": "ranged",
    "INVTYPE_RANGED": "ranged", "INVTYPE_THROWN": "ranged",
}
SET_SLOTS = ["head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet",
             "finger", "finger2", "trinket", "trinket2", "ranged"]


def healer_stats(stats):
    """RealScore's healer view of an item's raw stats: healing is the larger of
    healing and spell damage (Systems/Score.lua)."""
    s = {k.replace("ITEM_MOD_", "").replace("_SHORT", ""): v for k, v in stats.items()}
    return dict(HEAL=max(s.get("SPELL_HEALING_DONE", 0), s.get("SPELL_DAMAGE_DONE", 0), s.get("SPELL_POWER", 0)),
                INT=s.get("INTELLECT", 0), SPI=s.get("SPIRIT", 0),
                MP5=s.get("MANA_REGENERATION", 0) + s.get("POWER_REGEN0", 0))


def add(vectors):
    total = dict(HEAL=0, INT=0, SPI=0, MP5=0)
    for v in vectors:
        for k in total:
            total[k] += v[k]
    return total


class Items:
    def __init__(self, db):
        self.db = db

    def by_name(self, name):
        row = self.db.execute("SELECT item_string, item_id, equip_loc FROM items WHERE name=? LIMIT 1",
                              (name,)).fetchone()
        if not row:
            return None
        stats = dict(self.db.execute("SELECT stat, value FROM item_stats WHERE item_string=?", (row[0],)).fetchall())
        return dict(name=name, id=row[1], slot=SLOTS.get(row[2], row[2]), stats=healer_stats(stats))

    def pool(self, cls, raid):
        items, missing = [], []
        for name in PRE_RAID[cls].split("|"):
            item = self.by_name(name)
            if item:
                items.append(item)
            else:
                missing.append(name)
        if raid:
            for name, item_id, slot, kind, heal, intellect, spirit in RAID_EXTRA:
                if kind not in CAN_USE[cls] or (slot == "ranged" and cls != "PRIEST"):
                    continue
                item = self.by_name(name) or dict(name=name, id=item_id, slot=slot,
                                                  stats=dict(HEAL=heal, INT=intellect, SPI=spirit, MP5=0))
                item["raid"] = True
                items.append(item)
        return items, missing


def best_set(cls, talents, items):
    """The best set by coordinate ascent over the slots; a two-hander or main
    hand + off hand, whichever does better."""
    by_slot = {}
    for item in items:
        by_slot.setdefault(item["slot"], []).append(item)

    def options(slot):
        return by_slot.get(slot.rstrip("2"), [])

    def value(choice):
        return fight_healing(cls, talents, add(item["stats"] for item in choice.values()))

    best = None
    for weapons in (["2h"], ["mh", "oh"]):
        slots = [s for s in SET_SLOTS + weapons if options(s)]
        choice = {}
        for s in slots:
            taken = {item["name"] for item in choice.values()}
            free = [item for item in options(s) if item["name"] not in taken]
            if free:
                choice[s] = free[0]
        slots = [s for s in slots if s in choice]  # a lone ring or trinket fills one slot
        if "2h" in weapons and "2h" not in choice:
            continue
        for _ in range(10):
            changed = False
            for slot in slots:
                pair = {"finger": "finger2", "finger2": "finger", "trinket": "trinket2", "trinket2": "trinket"}.get(slot)
                current = value(choice)
                for item in options(slot):
                    if pair and pair in choice and choice[pair]["name"] == item["name"]:
                        continue  # rings and trinkets are unique-equipped
                    trial = dict(choice, **{slot: item})
                    trial_value = value(trial)
                    if trial_value > current + 1e-9:
                        choice, current, changed = trial, trial_value, True
            if not changed:
                break
        if not best or value(choice) > best[0]:
            best = (value(choice), choice)
    return best[1]


def logged_healers(db):
    rows = db.execute("""SELECT id, class, spec_name FROM latest_snapshots
                         WHERE role='healer' AND level=60 AND item_count>=15 AND real_score > 0.2 * gear_score
                         GROUP BY player_key""").fetchall()
    for snapshot_id, cls, spec in rows:
        talents = dict(db.execute("SELECT name, rank FROM snapshot_talents WHERE snapshot_id=?", (snapshot_id,)))
        vectors = []
        for (item_string,) in db.execute("SELECT item_string FROM snapshot_gear WHERE snapshot_id=? AND slot != 4",
                                         (snapshot_id,)):
            stats = dict(db.execute("SELECT stat, value FROM item_stats WHERE item_string=?", (item_string,)).fetchall())
            vectors.append(healer_stats(stats))
        yield cls, spec, talents, add(vectors)


def lua_set(cls, which, choice):
    total = add(item["stats"] for item in choice.values())
    order = ["head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet",
             "finger", "finger2", "trinket", "trinket2", "2h", "mh", "oh", "ranged"]
    names = ", ".join("%s %d" % (choice[s]["name"], choice[s]["id"]) for s in order if s in choice)
    return ("        %s = { HEAL = %d, INT = %d, SPI = %d, MP5 = %d },\n            -- %s"
            % (which, total["HEAL"], total["INT"], total["SPI"], total["MP5"], names))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("database", help="database from tools/inspect_log_to_sqlite.py")
    parser.add_argument("--players", action="store_true", help="also list each logged healer")
    args = parser.parse_args()
    db = sqlite3.connect(args.database)
    items = Items(db)

    lua = ["ns.HEALER_REFERENCES = {"]
    for cls in CLASSES:
        talents = TYPICAL[cls]
        pre_items, missing = items.pool(cls, raid=False)
        pre = best_set(cls, talents, pre_items)
        raid = best_set(cls, talents, items.pool(cls, raid=True)[0])
        pre_value = fight_healing(cls, talents, add(i["stats"] for i in pre.values()))
        raid_value = fight_healing(cls, talents, add(i["stats"] for i in raid.values()))
        print("%s: pre-raid %.0f healing, raid %.0f (+%.0f%%)" % (cls, pre_value, raid_value,
                                                              (raid_value / pre_value - 1) * 100))
        if missing:
            print("  no stats in the database yet: " + ", ".join(missing))
        gear = add(i["stats"] for i in pre.values())
        worth = {}
        for stat in gear:
            more = dict(gear, **{stat: gear[stat] + 10})
            worth[stat] = (fight_healing(cls, talents, more) - pre_value) / 10
        print("  a point of each is worth (healing = 1): " +
              ", ".join("%s %.2f" % (s, worth[s] / worth["HEAL"]) for s in worth))
        lua.append("    %s = {" % cls)
        lua.append(lua_set(cls, "preRaid", pre))
        lua.append(lua_set(cls, "raid", raid))
        lua.append("    },")
    lua.append("}")

    print("\nLogged level-60 healers, gear without enchants, percent of their class's pre-raid set"
          + (":" if args.players else " (--players lists them):"))
    percents = []
    for cls, spec, talents, gear in logged_healers(db):
        pre = best_set(cls, talents or TYPICAL[cls], items.pool(cls, raid=False)[0])
        reference = fight_healing(cls, talents or TYPICAL[cls], add(i["stats"] for i in pre.values()))
        percent = fight_healing(cls, talents or TYPICAL[cls], gear) / reference * 100
        percents.append(percent)
        if args.players:
            print("  %-8s %-12s %5.1f%%   healing %3d, Int %3d, Spirit %3d, MP5 %2d" % (
                cls, spec, percent, gear["HEAL"], gear["INT"], gear["SPI"], gear["MP5"]))
    percents.sort()
    n = len(percents)
    print("  %d players: 25th %.0f%%, median %.0f%%, 75th %.0f%%, 90th %.0f%%" % (
        n, percents[n // 4], statistics.median(percents), percents[3 * n // 4], percents[int(0.9 * (n - 1))]))
    for target in (80, 85, 90):
        print("  at %d%%: %d reach it" % (target, sum(p >= target for p in percents)))

    print("\n" + "\n".join(lua))


if __name__ == "__main__":
    main()
