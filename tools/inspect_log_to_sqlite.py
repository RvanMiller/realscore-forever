"""Turn RealScore's inspect log into an SQLite database.

The log is written by the addon (/realscore log on) to the saved variables
file, which the game saves at logout or /reload:

    <WoW folder>/WTF/Account/<ACCOUNT>/SavedVariables/RealScore.lua

Usage:
    python tools/inspect_log_to_sqlite.py <RealScore.lua> [more files...] [-o realscore_log.db]

The database is rebuilt from scratch on every run: the saved variables file
is the source of truth. Several files (other accounts) are merged.

Tables:
    items                   one row per item string (item + enchant + suffix)
    item_stats              the raw stats the game reports for each item (no enchant)
    item_enchant_stats      the stats RealScore read from each item's enchant
    snapshots               one row per player gear/talent state
    snapshot_gear           the items a snapshot wore, and each item's RealScore
    snapshot_talents        learned talents
    snapshot_stats          RealScore stat amounts and points
    snapshot_milestones     milestone amount / target / reached
    snapshot_talent_weights what talents added to weights
    snapshot_unmapped       game stat keys RealScore didn't recognize
View:
    latest_snapshots        each player's most recent snapshot
"""

import argparse
import datetime
import re
import sqlite3
import sys
from pathlib import Path

SCHEMA = 1

# ----------------------------------------------------------------------
# A reader for the Lua that WoW writes for saved variables: assignments of
# tables, strings, numbers and booleans, with "-- [n]" comments after array
# entries.
# ----------------------------------------------------------------------

_TOKEN = re.compile(r"""
    (?P<space>\s+|--[^\n]*)
  | (?P<string>"(?:[^"\\]|\\.|\\\n)*")
  | (?P<number>-?(?:\d+\.?\d*(?:[eE][+-]?\d+)?|\.\d+(?:[eE][+-]?\d+)?|0[xX][0-9a-fA-F]+)|-?inf\b|-?nan\b)
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<punct>[{}\[\]=,;])
""", re.VERBOSE | re.DOTALL)

_ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "a": "\a", "b": "\b", "f": "\f", "v": "\v",
            "\\": "\\", '"': '"', "'": "'", "\n": "\n"}


def _unescape(body):
    out, i = [], 0
    while i < len(body):
        c = body[i]
        if c != "\\":
            out.append(c)
            i += 1
            continue
        nxt = body[i + 1]
        if nxt.isdigit():
            digits = re.match(r"\d{1,3}", body[i + 1:]).group()
            out.append(chr(int(digits)))
            i += 1 + len(digits)
        else:
            out.append(_ESCAPES.get(nxt, nxt))
            i += 2
    # The file was read one character per byte; strings are UTF-8.
    return "".join(out).encode("latin-1").decode("utf-8", errors="replace")


def _tokens(text):
    pos = 0
    while pos < len(text):
        m = _TOKEN.match(text, pos)
        if not m:
            raise ValueError(f"Unexpected character at offset {pos}: {text[pos:pos + 30]!r}")
        pos = m.end()
        kind = m.lastgroup
        if kind != "space":
            yield kind, m.group()
    yield "eof", None


class _Parser:
    def __init__(self, text):
        self.tokens = _tokens(text)
        self.advance()

    def advance(self):
        self.kind, self.value = next(self.tokens)

    def expect(self, value):
        if self.value != value:
            raise ValueError(f"Expected {value!r}, got {self.value!r}")
        self.advance()

    def parse_file(self):
        result = {}
        while self.kind != "eof":
            name = self.value
            self.advance()
            self.expect("=")
            result[name] = self.parse_value()
        return result

    def parse_value(self):
        kind, value = self.kind, self.value
        if value == "{":
            return self.parse_table()
        self.advance()
        if kind == "string":
            return _unescape(value[1:-1])
        if kind == "number":
            if value.lower().startswith(("0x", "-0x")):
                return int(value, 16)
            number = float(value)
            return int(number) if number.is_integer() and re.fullmatch(r"-?\d+", value) else number
        if kind == "name" and value in ("true", "false", "nil"):
            return {"true": True, "false": False, "nil": None}[value]
        raise ValueError(f"Unexpected value {value!r}")

    def parse_table(self):
        self.expect("{")
        table, index = {}, 1
        while self.value != "}":
            if self.value == "[":
                self.advance()
                key = self.parse_value()
                self.expect("]")
                self.expect("=")
                table[key] = self.parse_value()
            elif self.kind == "name" and self.value not in ("true", "false", "nil"):
                key = self.value
                self.advance()
                self.expect("=")
                table[key] = self.parse_value()
            else:
                table[index] = self.parse_value()
                index += 1
            if self.value in (",", ";"):
                self.advance()
        self.advance()
        return table


def read_saved_variables(path):
    # One character per byte, so raw UTF-8 and escapes like \195\169 decode alike.
    return _Parser(Path(path).read_text(encoding="latin-1")).parse_file()


def as_list(value):
    """A Lua array (a dict with keys 1..n) as a list, in order."""
    if not value:
        return []
    if isinstance(value, list):
        return value
    return [value[k] for k in sorted(k for k in value if isinstance(k, int))]


def iso(timestamp):
    if timestamp is None:
        return None
    return datetime.datetime.fromtimestamp(timestamp).isoformat(sep=" ", timespec="seconds")


# ----------------------------------------------------------------------
# Database
# ----------------------------------------------------------------------

DDL = """
CREATE TABLE items (
    item_string TEXT PRIMARY KEY, item_id INTEGER, enchant_id INTEGER, suffix_id INTEGER,
    name TEXT, item_level REAL, quality INTEGER, equip_loc TEXT, enchant_text TEXT
);
CREATE TABLE item_stats (
    item_string TEXT REFERENCES items, stat TEXT, value REAL, PRIMARY KEY (item_string, stat)
);
CREATE TABLE item_enchant_stats (
    item_string TEXT REFERENCES items, stat TEXT, value REAL, PRIMARY KEY (item_string, stat)
);
CREATE TABLE snapshots (
    id INTEGER PRIMARY KEY, source_file TEXT, player_key TEXT, guid TEXT, name TEXT, realm TEXT,
    level INTEGER, class TEXT, race TEXT, sex INTEGER, guild TEXT, zone TEXT, instance_type TEXT,
    first_seen TEXT, last_seen TEXT, seen INTEGER, addon_version TEXT,
    tree INTEGER, spec_name TEXT, tree1_points INTEGER, tree2_points INTEGER, tree3_points INTEGER,
    real_score INTEGER, gear_score INTEGER, scale REAL, custom_weights INTEGER, custom_targets INTEGER,
    role TEXT, stars INTEGER, max_stars INTEGER, incomplete INTEGER, talents_unread INTEGER,
    hit_cap_target REAL, hit_from_talents REAL, hit_from_gear REAL, hit_past_cap REAL,
    talent_hit REAL, talent_def REAL, item_count INTEGER, avg_item_level REAL
);
CREATE TABLE snapshot_gear (
    snapshot_id INTEGER REFERENCES snapshots, slot INTEGER, item_string TEXT REFERENCES items,
    item_score REAL, PRIMARY KEY (snapshot_id, slot)
);
CREATE TABLE snapshot_talents (
    snapshot_id INTEGER REFERENCES snapshots, name TEXT, rank INTEGER, tree INTEGER, entry_id INTEGER
);
CREATE TABLE snapshot_stats (
    snapshot_id INTEGER REFERENCES snapshots, stat TEXT, amount REAL, points REAL,
    PRIMARY KEY (snapshot_id, stat)
);
CREATE TABLE snapshot_milestones (
    snapshot_id INTEGER REFERENCES snapshots, milestone TEXT, amount REAL, target REAL, done INTEGER,
    PRIMARY KEY (snapshot_id, milestone)
);
CREATE TABLE snapshot_talent_weights (
    snapshot_id INTEGER REFERENCES snapshots, talent TEXT, rank INTEGER, stat TEXT, added_weight REAL
);
CREATE TABLE snapshot_unmapped (
    snapshot_id INTEGER REFERENCES snapshots, stat_key TEXT
);
CREATE INDEX snapshots_player ON snapshots (player_key, last_seen);
CREATE INDEX snapshots_spec ON snapshots (class, tree);
CREATE INDEX gear_item ON snapshot_gear (item_string);
CREATE VIEW latest_snapshots AS
    SELECT s.* FROM snapshots s
    WHERE s.id = (SELECT s2.id FROM snapshots s2 WHERE s2.player_key = s.player_key
                  ORDER BY s2.last_seen DESC, s2.id DESC LIMIT 1);
"""


def _int(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def _bool(value):
    return None if value is None else int(bool(value))


def insert_items(db, items):
    for item_string, item in items.items():
        fields = item_string.split(":")
        enchant = item.get("enchant") or {}
        db.execute(
            "INSERT OR IGNORE INTO items VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (item_string, _int(fields[1]) if len(fields) > 1 else None,
             _int(fields[2]) if len(fields) > 2 else None,
             _int(fields[7]) if len(fields) > 7 else None,
             item.get("name"), item.get("itemLevel"), item.get("quality"), item.get("equipLoc"),
             enchant.get("text")))
        for stat, value in (item.get("stats") or {}).items():
            db.execute("INSERT OR IGNORE INTO item_stats VALUES (?, ?, ?)", (item_string, stat, value))
        stats = enchant.get("stats")
        for stat, value in (stats.items() if isinstance(stats, dict) else ()):
            db.execute("INSERT OR IGNORE INTO item_enchant_stats VALUES (?, ?, ?)", (item_string, stat, value))


def insert_snapshot(db, source, s, items):
    points = as_list(s.get("treePoints"))
    points += [None] * (3 - len(points))
    hit = s.get("hitCap") or {}
    gear = as_list(s.get("gear"))
    levels = [items.get(g.get("item"), {}).get("itemLevel") for g in gear]
    levels = [lv for lv in levels if lv]
    row = (source, s.get("key"), s.get("guid"), s.get("name"), s.get("realm"), s.get("level"), s.get("class"),
         s.get("race"), s.get("sex"), s.get("guild"), s.get("zone"), s.get("instanceType"),
         iso(s.get("time")), iso(s.get("lastSeen")), s.get("seen"), s.get("addon"),
         s.get("tree"), s.get("specName"), points[0], points[1], points[2],
         s.get("realScore"), s.get("gearScore"), s.get("scale"),
         _bool(s.get("customWeights")), _bool(s.get("customTargets")),
         s.get("role"), s.get("stars"), s.get("maxStars"), _bool(s.get("incomplete")), _bool(s.get("talentsUnread")),
         hit.get("target"), hit.get("talents"), hit.get("gear"), hit.get("pastCap"),
         s.get("talentHit"), s.get("talentDef"), len(gear),
         round(sum(levels) / len(levels), 1) if levels else None)
    sid = db.execute("INSERT INTO snapshots VALUES (NULL" + ", ?" * len(row) + ")", row).lastrowid

    for g in gear:
        db.execute("INSERT OR REPLACE INTO snapshot_gear VALUES (?, ?, ?, ?)",
                   (sid, g.get("slot"), g.get("item"), g.get("score")))
    for t in as_list(s.get("talents")):
        db.execute("INSERT INTO snapshot_talents VALUES (?, ?, ?, ?, ?)",
                   (sid, t.get("name"), t.get("rank"), t.get("tree"), t.get("entryID")))
    amounts, stat_points = s.get("amounts") or {}, s.get("statPoints") or {}
    for stat in sorted(set(amounts) | set(stat_points)):
        db.execute("INSERT INTO snapshot_stats VALUES (?, ?, ?, ?)",
                   (sid, stat, amounts.get(stat), stat_points.get(stat)))
    for milestone, m in (s.get("milestones") or {}).items():
        db.execute("INSERT INTO snapshot_milestones VALUES (?, ?, ?, ?, ?)",
                   (sid, milestone, m.get("amount"), m.get("target"), _bool(m.get("done"))))
    for w in as_list(s.get("talentWeights")):
        db.execute("INSERT INTO snapshot_talent_weights VALUES (?, ?, ?, ?, ?)",
                   (sid, w.get("name"), w.get("rank"), w.get("stat"), w.get("add")))
    for key in as_list(s.get("unmapped")):
        db.execute("INSERT INTO snapshot_unmapped VALUES (?, ?)", (sid, key))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("files", nargs="+", type=Path, help="SavedVariables/RealScore.lua file(s)")
    parser.add_argument("-o", "--output", type=Path, default=Path("realscore_log.db"),
                        help="SQLite file to (re)create (default: realscore_log.db)")
    args = parser.parse_args(argv)

    if args.output.exists():
        args.output.unlink()
    db = sqlite3.connect(args.output)
    db.executescript(DDL)

    total = 0
    for path in args.files:
        log = read_saved_variables(path).get("RealScoreLog")
        if not log:
            print(f"{path}: no inspect log (turn it on in game with /realscore log on, then /reload)")
            continue
        if log.get("schema") != SCHEMA:
            print(f"{path}: log schema {log.get('schema')} is not {SCHEMA}; update this script", file=sys.stderr)
            continue
        items = log.get("items") or {}
        insert_items(db, items)
        snapshots = as_list(log.get("snapshots"))
        for snapshot in snapshots:
            insert_snapshot(db, str(path), snapshot, items)
        total += len(snapshots)
        print(f"{path}: {len(snapshots)} snapshots, {len(items)} items")

    db.commit()
    db.close()
    print(f"Wrote {total} snapshots to {args.output}")


if __name__ == "__main__":
    main()
