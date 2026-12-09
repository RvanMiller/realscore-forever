"""Turn RealScore's inspect log into an SQLite database.

The log is written by the addon (/realscore log on) to the saved variables
file, which the game saves at logout or /reload:

    <WoW folder>/WTF/Account/<ACCOUNT>/SavedVariables/RealScore.lua

Players who share debug data (/realscore export, Systems/Telemetry.lua) send
export strings instead: "!RealScore:1!<base64>!End:RealScore:1!". Save them
in text files, any number per file, and pass those files too. Their players
are anonymous: player_key is "<reporter>:<player>" and the name, GUID, realm
and guild columns are empty.

Usage:
    python tools/inspect_log_to_sqlite.py <RealScore.lua or exports.txt> [more files...] [-o realscore_log.db]
    python tools/inspect_log_to_sqlite.py --dump exports.txt    print exports as JSON

The database is rebuilt from scratch on every run: the files are the source
of truth. Several files (other accounts, other players' exports) are merged.
A snapshot sent twice (its player was seen again after an export) is kept
once, with the latest numbers.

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
    unknowns                the unknowns log (/realscore unknowns on): enchants and
                            stat keys RealScore can't read, "Equip:" lines
View:
    latest_snapshots        each player's most recent snapshot
"""

import argparse
import base64
import datetime
import json
import re
import sqlite3
import struct
import sys
import zlib
from pathlib import Path

SCHEMA = 1
UNKNOWNS_SCHEMA = 1
EXPORT_VERSION = 1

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


# ----------------------------------------------------------------------
# Export strings: "!RealScore:<v>!" + base64(deflate(CBOR)) + "!End:RealScore:<v>!"
# (Systems/Telemetry.lua). CBOR is decoded here, to need nothing outside the
# standard library.
# ----------------------------------------------------------------------

_EXPORT = re.compile(r"!RealScore:(\d+)!(.*?)!End:RealScore:\1!", re.DOTALL)


def _cbor_decode(data):
    pos = 0

    def argument(info):
        nonlocal pos
        if info < 24:
            return info
        if info == 31:
            return None  # indefinite length
        size = {24: 1, 25: 2, 26: 4, 27: 8}.get(info)
        if size is None:
            raise ValueError(f"bad CBOR length at byte {pos}")
        value = int.from_bytes(data[pos:pos + size], "big")
        pos += size
        return value

    def until_break(read):
        nonlocal pos
        out = []
        while data[pos] != 0xFF:
            out.append(read())
        pos += 1
        return out

    def item():
        nonlocal pos
        major, info = data[pos] >> 5, data[pos] & 31
        pos += 1
        if major == 0:
            return argument(info)
        if major == 1:
            return -1 - argument(info)
        if major in (2, 3):  # Lua strings, as bytes or text: read both as UTF-8
            n = argument(info)
            if n is None:
                return "".join(until_break(item))
            raw = data[pos:pos + n]
            pos += n
            return raw.decode("utf-8", errors="replace")
        if major == 4:
            n = argument(info)
            return until_break(item) if n is None else [item() for _ in range(n)]
        if major == 5:
            n = argument(info)
            if n is None:
                pairs = until_break(lambda: (item(), item()))
            else:
                pairs = [(item(), item()) for _ in range(n)]
            return dict(pairs)
        if major == 6:  # tag: keep the value
            argument(info)
            return item()
        if info in (25, 26, 27):
            size, fmt = {25: (2, ">e"), 26: (4, ">f"), 27: (8, ">d")}[info]
            value = struct.unpack(fmt, data[pos:pos + size])[0]
            pos += size
            return value
        return {20: False, 21: True}.get(info)  # null, undefined and other simple values: None

    value = item()
    if pos != len(data):
        raise ValueError(f"{len(data) - pos} bytes left over after the CBOR value")
    return value


def decode_export(body):
    """One export string's payload (the part between its markers)."""
    text = re.sub(r"\s+", "", body).replace("-", "+").replace("_", "/")
    compressed = base64.b64decode(text + "=" * (-len(text) % 4))
    for wbits in (-15, 47):  # raw Deflate, else zlib or gzip
        try:
            return _cbor_decode(zlib.decompress(compressed, wbits))
        except zlib.error:
            continue
    raise ValueError("not Deflate, zlib or gzip data")


def read_exports(text):
    """Payloads of the export strings in a text, and problems found, in order."""
    payloads, problems = [], []
    for match in _EXPORT.finditer(text):
        if int(match.group(1)) != EXPORT_VERSION:
            problems.append(f"export version {match.group(1)} is not {EXPORT_VERSION}; update this script")
            continue
        try:
            payloads.append(decode_export(match.group(2)))
        except (ValueError, IndexError, struct.error) as err:
            problems.append(f"an export couldn't be decoded ({err}); was it copied whole?")
    starts = len(re.findall(r"!RealScore:\d+!", text))
    if starts > len(payloads) + len(problems):
        problems.append(f"{starts - len(payloads) - len(problems)} export(s) without their end marker: cut off?")
    return payloads, problems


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
CREATE TABLE unknowns (
    source_file TEXT, kind TEXT, key TEXT, text TEXT, enchant_id INTEGER, value REAL, stat_keys TEXT,
    items INTEGER, first_item TEXT, first_item_name TEXT, first_seen TEXT, last_seen TEXT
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


def insert_snapshot(db, source, s, items, player_key):
    points = as_list(s.get("treePoints"))
    points += [None] * (3 - len(points))
    hit = s.get("hitCap") or {}
    gear = as_list(s.get("gear"))
    levels = [items.get(g.get("item"), {}).get("itemLevel") for g in gear]
    levels = [lv for lv in levels if lv]
    row = (source, player_key, s.get("guid"), s.get("name"), s.get("realm"), s.get("level"), s.get("class"),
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


def insert_unknowns(db, source, kind, entries):
    for e in entries:
        db.execute("INSERT INTO unknowns VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                   (source, kind, str(e.get("key")), e.get("text"), _int(e.get("enchantID")), e.get("value"),
                    e.get("keys"), e.get("items"), e.get("item"), e.get("name"),
                    iso(e.get("first")), iso(e.get("last"))))


class Collector:
    """Everything read from the input files, merged."""

    def __init__(self):
        self.items = {}
        self.snapshots = {}  # (player_key, first seen) or a unique key -> (source, snapshot, player_key)
        self.unknowns = []   # (source, kind, entries)

    def add_log(self, source, items, snapshots, player_key):
        self.items.update(items)
        for s in snapshots:
            key = player_key(s)
            # The same snapshot in two exports (seen again after the first): keep the later one.
            dedupe = (key, s.get("time")) if key is not None else (source, len(self.snapshots))
            kept = self.snapshots.get(dedupe)
            if kept is None or (s.get("lastSeen") or 0) >= (kept[1].get("lastSeen") or 0):
                self.snapshots[dedupe] = (source, s, key)

    def write(self, db):
        insert_items(db, self.items)
        for source, s, key in sorted(self.snapshots.values(), key=lambda v: (v[1].get("time") or 0)):
            insert_snapshot(db, source, s, self.items, key)
        for source, kind, entries in self.unknowns:
            insert_unknowns(db, source, kind, entries)


def read_saved_variables_file(path, text, collector):
    saved = _Parser(text).parse_file()
    log = saved.get("RealScoreLog")
    if not log:
        print(f"{path}: no inspect log (turn it on in game with /realscore log on, then /reload)")
    elif log.get("schema") != SCHEMA:
        print(f"{path}: log schema {log.get('schema')} is not {SCHEMA}; update this script", file=sys.stderr)
    else:
        items, snapshots = log.get("items") or {}, as_list(log.get("snapshots"))
        collector.add_log(str(path), items, snapshots, lambda s: s.get("key"))
        print(f"{path}: {len(snapshots)} snapshots, {len(items)} items")

    unknowns = saved.get("RealScoreUnknowns")
    if unknowns and unknowns.get("schema") == UNKNOWNS_SCHEMA:
        for kind in ("enchants", "stats", "equip"):
            entries = [dict(entry, key=key) for key, entry in (unknowns.get(kind) or {}).items()]
            collector.unknowns.append((str(path), kind, entries))


def read_export_file(path, text, collector):
    payloads, problems = read_exports(text)
    for problem in problems:
        print(f"{path}: {problem}", file=sys.stderr)
    for n, p in enumerate(payloads, 1):
        source = f"{path}#{n}"
        reporter = p.get("reporter") or "?"
        if p.get("logSchema") != SCHEMA:
            print(f"{source}: log schema {p.get('logSchema')} is not {SCHEMA}; update this script", file=sys.stderr)
        else:
            items, snapshots = p.get("items") or {}, as_list(p.get("snapshots"))
            collector.add_log(source, items, snapshots, lambda s: f"{reporter}:{s.get('player')}")
            print(f"{source}: {len(snapshots)} snapshots, {len(items)} items "
                  f"(RealScore {p.get('addon')}, reporter {reporter}, {iso(p.get('generatedAt'))})")
        if p.get("unknownsSchema") == UNKNOWNS_SCHEMA:
            for kind in ("enchants", "stats", "equip"):
                collector.unknowns.append((source, kind, as_list((p.get("unknowns") or {}).get(kind))))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("files", nargs="+", type=Path,
                        help="SavedVariables/RealScore.lua file(s), or text files of export strings")
    parser.add_argument("-o", "--output", type=Path, default=Path("realscore_log.db"),
                        help="SQLite file to (re)create (default: realscore_log.db)")
    parser.add_argument("--dump", action="store_true",
                        help="print the export strings in the files as JSON instead of writing a database")
    args = parser.parse_args(argv)

    if args.dump:
        for path in args.files:
            payloads, problems = read_exports(path.read_text(encoding="utf-8", errors="replace"))
            for problem in problems:
                print(f"{path}: {problem}", file=sys.stderr)
            for payload in payloads:
                print(json.dumps(payload, indent=1, ensure_ascii=False, default=str))
        return

    collector = Collector()
    for path in args.files:
        # One character per byte, so raw UTF-8 and escapes like \195\169 decode alike.
        text = path.read_text(encoding="latin-1")
        if _EXPORT.search(text) or "!RealScore:" in text:
            read_export_file(path, text, collector)
        else:
            read_saved_variables_file(path, text, collector)

    if args.output.exists():
        args.output.unlink()
    db = sqlite3.connect(args.output)
    db.executescript(DDL)
    collector.write(db)
    db.commit()
    db.close()
    print(f"Wrote {len(collector.snapshots)} snapshots to {args.output}")


if __name__ == "__main__":
    main()
