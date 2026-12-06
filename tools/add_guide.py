#!/usr/bin/env python3
"""Add a guide from Wago or from a local export string, or refresh one.

    python3 tools/add_guide.py <wago id> --class DRUID --name "Feral" \\
        --built classic [--status "untested"] [--key wolfpumpold_feral]
    python3 tools/add_guide.py --file export.txt --author you --class DRUID \\
        --name "Feral" --built 335 --source <url>
    python3 tools/add_guide.py --catalog        # only rebuild CATALOG.md

Writes NextActionGuide/auras/<key>.lua holding:
  - the export string exactly as Wago serves it (or as the file holds it),
  - a fileID -> icon path table for every numeric icon in it, resolved through
    the community listfile (3.3.5a has no fileIDs and paints them red),
  - `checks`: what the scan below found that still needs a person, from the
    traps in PORTING.md.
Then lists the file in the .toc and rebuilds CATALOG.md from every guide file.

`--built classic` (exported from Wrath Classic) opts the guide into
patches/classic.lua; `--patch` names any other patch function.
"""
import argparse, csv, json, os, pathlib, re, ssl, struct, sys, time, urllib.error, urllib.request, zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
ADDON = ROOT / "NextActionGuide"
CACHE = ROOT / "tools" / ".cache"
LISTFILE = "https://github.com/wowdev/wow-listfile/releases/latest/download/community-listfile-withcapitals.csv"
CLASSES = ["DEATHKNIGHT", "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE",
           "SHAMAN", "WARLOCK", "WARRIOR"]


def get(url, binary=False):
    # Wago answers urllib's default User-Agent with a 403, and rate-limits bursts.
    for wait in (3, 10, 30, 60, 0):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "nag-add-guide"})
            with urllib.request.urlopen(req, timeout=120) as r:
                return r.read() if binary else json.load(r)
        except urllib.error.HTTPError as e:
            if e.code != 429 or not wait:
                raise
            time.sleep(wait)


PRINT = {c: i for i, c in enumerate("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789()")}


def decode(s):
    """A !WA:2! string to the table WeakAuras imports, offline. The same three
    steps as decode() in Import.lua: LibDeflate's print encoding, raw deflate,
    then LibSerialize. Pure sequences come back as lists, other tables as dicts."""
    six = [PRINT[c] for c in s[len("!WA:2!"):]]
    cut = len(six) - len(six) % 4
    buf = bytearray()
    for i in range(0, cut, 4):  # 4 chars -> 3 bytes, little-endian
        buf += (six[i] | six[i + 1] << 6 | six[i + 2] << 12 | six[i + 3] << 18).to_bytes(3, "little")
    tail = six[cut:]
    buf += sum(v << 6 * i for i, v in enumerate(tail)).to_bytes(len(tail) * 6 // 8, "little")
    raw = zlib.decompress(bytes(buf), -15)
    assert raw[0] == 1, "unknown LibSerialize version"
    pos, strs, tabs = 1, [], []

    def take(n):
        nonlocal pos
        pos += n
        return raw[pos - n:pos]

    def num(n):
        return int.from_bytes(take(n), "big")

    def string(n):
        v = take(n).decode("utf-8", "replace")
        if n > 2:
            strs.append(v)
        return v

    def table(n, t=None):
        if t is None:
            t = {}
            tabs.append(t)
        for _ in range(n):
            k = obj()  # key first: `t[obj()] = obj()` would read the value first
            t[k] = obj()
        return t

    def array(n):
        t = []
        tabs.append(t)
        t.extend(obj() for _ in range(n))
        return t

    def mixed(na, nm):
        t = {}
        tabs.append(t)
        for i in range(1, na + 1):
            t[i] = obj()
        return table(nm, t)

    w = (1, 2, 3)
    readers = ([lambda: None]
               + [f for n in (2, 3, 4, 7) for f in (lambda n=n: num(n), lambda n=n: -num(n))]
               + [lambda: struct.unpack(">d", take(8))[0],
                  lambda: float(take(num(1))), lambda: -float(take(num(1))),
                  lambda: True, lambda: False]
               + [lambda n=n: string(num(n)) for n in w]
               + [lambda n=n: table(num(n)) for n in w]
               + [lambda n=n: array(num(n)) for n in w]
               + [lambda n=n: mixed(num(n), num(n)) for n in w]
               + [lambda n=n: strs[num(n) - 1] for n in w]
               + [lambda n=n: tabs[num(n) - 1] for n in w])

    def obj():
        b = num(1)
        if b & 1:
            return b >> 1
        if b & 3 == 2:
            n = b >> 4
            return (string, table, array, lambda c: mixed(c % 4 + 1, c // 4 + 1))[b >> 2 & 3](n)
        if b & 7 == 4:
            packed = num(1) * 256 + b
            return -((packed - 12) >> 4) if b & 15 == 12 else (packed - 4) >> 4
        return readers[b >> 3]()

    data = obj()
    assert pos == len(raw), f"{len(raw) - pos} bytes left after the table"
    return data


def encode(data):
    """The inverse of decode(): a table to a !WA:2! string WeakAuras imports.
    Writes no string or table references; LibSerialize reads either form."""
    out = bytearray([1])  # LibSerialize version

    def sized(n, embed, base):  # embedded count if it fits in 4 bits, else 8/16/24-bit
        if n < 16:
            out.append(n << 4 | embed << 2 | 2)
        else:
            w = 1 if n < 1 << 8 else 2 if n < 1 << 16 else 3
            out.append((base + w - 1) << 3)
            out.extend(n.to_bytes(w, "big"))

    def obj(v):
        if v is None:
            out.append(0)
        elif v is True or v is False:
            out.append((12 if v else 13) << 3)
        elif isinstance(v, float) and not v.is_integer():
            out.append(9 << 3)
            out.extend(struct.pack(">d", v))
        elif isinstance(v, (int, float)):
            n = int(v)
            if 0 <= n < 128:
                out.append(n << 1 | 1)
            elif abs(n) < 4096:
                packed = abs(n) << 4 | (12 if n < 0 else 4)
                out.extend((packed & 0xFF, packed >> 8))
            else:
                w = next(w for w in (2, 3, 4, 7) if abs(n) < 1 << 8 * w)
                out.append({2: 1, 3: 3, 4: 5, 7: 7}[w] + (n < 0) << 3)
                out.extend(abs(n).to_bytes(w, "big"))
        elif isinstance(v, str):
            b = v.encode("utf-8")
            sized(len(b), 0, 14)
            out.extend(b)
        elif isinstance(v, list):
            sized(len(v), 2, 20)
            for x in v:
                obj(x)
        elif isinstance(v, dict):
            sized(len(v), 1, 17)
            for k, x in v.items():
                obj(k)
                obj(x)
        else:
            raise TypeError(f"cannot serialize {type(v).__name__}")

    obj(data)
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    raw = c.compress(bytes(out)) + c.flush()
    chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789()"
    s = []
    for i in range(0, len(raw), 3):  # 3 bytes -> 4 chars, little-endian; a short tail gets fewer
        chunk = raw[i:i + 3]
        x = int.from_bytes(chunk, "little")
        s += [chars[x >> 6 * j & 63] for j in range((len(chunk) * 8 + 5) // 6)]
    return "!WA:2!" + "".join(s)


def walk(o):
    if isinstance(o, dict):
        for k, v in o.items():
            yield k, v
            yield from walk(v)
    elif isinstance(o, list):
        for v in o:
            yield from walk(v)


def is_num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def icon_ids(auras):
    ids = set()
    for a in auras:
        if is_num(a.get("displayIcon")) and a["displayIcon"] > 1000:
            ids.add(int(a["displayIcon"]))
        for cond in a.get("conditions") or []:
            for ch in (cond.get("changes") or []) if isinstance(cond, dict) else []:
                if isinstance(ch, dict) and "icon" in str(ch.get("property", "")).lower() \
                        and is_num(ch.get("value")) and ch["value"] > 1000:
                    ids.add(int(ch["value"]))
    return ids


def resolve_icons(ids):
    if not ids:
        return {}
    path = CACHE / "listfile.csv"
    if not path.exists():
        print("downloading the community listfile once (~150 MB)...", file=sys.stderr)
        CACHE.mkdir(parents=True, exist_ok=True)
        path.write_bytes(get(LISTFILE, binary=True))
    found = {}
    with open(path, newline="", encoding="utf-8", errors="replace") as f:
        for row in csv.reader(f, delimiter=";"):
            if row and row[0].isdigit() and int(row[0]) in ids:
                m = re.match(r"interface/icons/(.+)\.blp$", row[1], re.I)
                if m:  # anything else is not an icon, and the shim's question mark is fine
                    found[int(row[0])] = "Interface\\Icons\\" + m.group(1)
    return found


def scan(auras, built, patched):
    """What a person still has to look at, after the shims and the classic patch."""
    code = "\n".join(v for k, v in walk(auras) if isinstance(v, str) and "function" in v and len(v) > 20)
    events = set()
    for k, v in walk(auras):
        if k == "events" and isinstance(v, str):
            events.update(e for e in re.split(r"[\s,]+", v) if e)
    out = []
    if "nameplate" in code:
        out.append("counts nameplates (needs awesome_wotlk)")
    gone = sorted(e for e in events if e.split(":")[0] in ("ENCOUNTER_START", "ENCOUNTER_END"))
    if gone:
        out.append("ENCOUNTER_START/END never fire here")
    missing = sorted({e.split(":")[0] for e in events} & {"UNIT_POWER_UPDATE", "UNIT_POWER_FREQUENT",
                                                         "PLAYER_EQUIPMENT_CHANGED"})
    if missing and not patched:
        out.append("events this client lacks: " + ", ".join(missing) + " (add --patch NAG_Classic.apply)")
    if "COMBAT_LOG_EVENT_UNFILTERED" in events or "CLEU" in events:
        out.append("bare CLEU event registers nothing")
    apis = sorted(set(re.findall(r"\b(C_(?!Timer\b|Map\b)[A-Z]\w+|IsInGroup|IsInRaid|GetNumGroupMembers|"
                                 r"ItemLocation|Enum\.\w+|GetSpecialization\w*)", code)))
    if apis:
        out.append("missing API: " + ", ".join(apis))
    if built == "classic" and re.search(r"\bUnit(Aura|Buff|Debuff)\s*\(", code):
        out.append("reads UnitAura by slot (rank shifts it)")
    if built == "classic" and re.search(r"select\(\s*[45]\s*,\s*Unit(Casting|Channel)Info", code):
        out.append("reads UnitCastingInfo times by slot (one slot later here)")
    if built == "classic" and re.search(r"select\(\s*4\s*,\s*GetSpellInfo|_\s*,\s*_\s*,\s*_\s*,\s*\w+\s*=\s*GetSpellInfo", code):
        out.append("reads GetSpellInfo cast time from slot 4 (slot 7 here)")
    if re.search(r'strsplit\(\s*"-"\s*,\s*UnitGUID', code):
        out.append("parses Classic GUIDs (hex here)")
    if len(code) > 20 * 1024:
        out.append(f"{len(code) // 1024} KB of Lua to read")
    return "; ".join(out)


def lua_str(s):
    return json.dumps(s, ensure_ascii=False)


def fields(path):
    text = path.read_text(encoding="utf-8")
    return {k: json.loads(v) for k, v in re.findall(r"^\s+(\w+) = (\"(?:[^\"\\]|\\.)*\"),?$", text, re.M)}


def lua_kb(path):
    """Custom Lua in a guide, in KB: the code a person has to read to trust it."""
    s = re.search(r"\[==\[(!WA:2!.*?)\]==\]", path.read_text(encoding="utf-8"), re.S).group(1)
    d = decode(s)
    return sum(len(v) for _, v in walk([d["d"]] + (d.get("c") or []))
               if isinstance(v, str) and "function" in v and len(v) > 20) / 1024


def catalog():
    guides = []
    for p in sorted((ADDON / "auras").glob("*.lua")):
        g = fields(p)
        g["lua"] = lua_kb(p)
        guides.append(g)
    # ponytail: "likely to work" is a heuristic (little Lua, nothing flagged), not a test result
    likely = [g for g in guides if g["lua"] < 2 and not g.get("checks") and g["status"].startswith("untested")]
    name = lambda cls: cls.title() if cls != "DEATHKNIGHT" else "Death Knight"
    lines = ["# Catalog", "",
             "Every guide the addon carries, generated by `tools/add_guide.py`. Import",
             "one in game with `/nagimport <key>`. **Status** is what a person has",
             "seen on a client; **Checks** is what the scan found that still needs one.",
             "**Lua** is how much custom code the guide carries: a guide with none uses",
             "only stock WeakAuras triggers, so it cannot hit this client's Lua API",
             "differences. It can still have a wrong spell ID or priority.", "",
             "## Start here", "",
             "Untested, but the most likely to work: under 2 KB of Lua and nothing",
             "flagged by the scan. If you play one of these, please test it.", ""]
    lines += [f"- **{name(c)}:** " + ", ".join(f"`{g['key']}` ({g['name']})" for g in likely if g["class"] == c)
              for c in CLASSES if any(g["class"] == c for g in likely)]
    lines.append("")
    for cls in CLASSES:
        mine = [g for g in guides if g.get("class") == cls]
        if not mine:
            continue
        lines += [f"## {name(cls)}", "",
                  "| Spec | Guide | Uploaded by | Built for | Lua | Status | Checks | Key |",
                  "|---|---|---|---|---|---|---|---|"]
        for g in sorted(mine, key=lambda g: (g["name"], g["key"])):
            url, _, ver = g["source"].partition(" ")
            title = g.get("title", g["name"]).replace("|", "/")
            lua = "none" if g["lua"] < 0.05 else f"{g['lua']:.0f} KB" if g["lua"] >= 1 else "<1 KB"
            lines.append(f"| {g['name']} | [{title}]({url}) {ver} | {g['author']} | {g['built']} | {lua} | "
                         f"{g['status']} | {g.get('checks') or '-'} | `{g['key']}` |")
        lines.append("")
    (ROOT / "CATALOG.md").write_text("\n".join(lines), encoding="utf-8")
    print(f"CATALOG.md: {len(guides)} guides", file=sys.stderr)


def slug(s):
    return re.sub(r"[^a-z0-9]+", "_", s.lower()).strip("_")


def add(a):
    if a.file:
        s = pathlib.Path(a.file).read_text(encoding="utf-8").strip()
        assert s.startswith("!WA:2!") and "]==]" not in s, f"{a.file}: not a !WA:2! string"
        data = decode(s)
        title, author, origin = data["d"]["id"].strip(), a.author, "as submitted"
        source, version = a.source, ""
    else:
        api = "https://data.wago.io"
        meta = get(f"{api}/lookup/wago?id={a.id}")
        code = get(api + meta["codeURL"])
        s = code["encoded"].strip()
        assert s.startswith("!WA:2!") and "]==]" not in s, f"{a.id}: not a !WA:2! string"
        data = json.loads(code["json"])
        title, author, origin = meta["name"].strip(), meta["user"]["name"], "from Wago"
        version = f"v{code['versionString']}"
        source = f"https://wago.io/{a.id} {version}"
    auras = [data["d"]] + (data.get("c") or [])
    key = a.key or slug(f"{author.split('#')[0]} {a.name}")
    built = "Wrath Classic" if a.built == "classic" else "3.3.5a"
    patch = a.patch or ("NAG_Classic.apply" if a.built == "classic" else None)
    ids = icon_ids(auras)
    icons = resolve_icons(ids)
    checks = a.checks if a.checks is not None else scan(auras, a.built, patch)
    if ids - icons.keys():
        checks = "; ".join(filter(None, [checks, f"{len(ids - icons.keys())} icons unresolved"]))

    lines = [f"-- {title}, by {author}. The string is verbatim {origin}.",
             "-- Generated by tools/add_guide.py; rerun it rather than editing by hand.",
             "NextActionGuide.add{",
             f"    key = {lua_str(key)},",
             f"    class = {lua_str(a.cls)},",
             f"    name = {lua_str(a.name)},",
             f"    title = {lua_str(title)},",
             f"    author = {lua_str(author)},",
             f"    source = {lua_str(source)},",
             f"    built = {lua_str(built)},",
             f"    status = {lua_str(a.status)},",
             f"    checks = {lua_str(checks)},"]
    if patch:
        lines.append(f"    patch = {patch},")
    if icons:
        lines.append("    icons = {")
        lines += [f'        [{i}] = {lua_str(p)},' for i, p in sorted(icons.items())]
        lines.append("    },")
    lines += [f"    string = [==[{s}]==],", "}", ""]
    out = ADDON / "auras" / f"{key}.lua"
    out.write_text("\n".join(lines), encoding="utf-8")

    toc = ADDON / "NextActionGuide.toc"
    entry = f"auras\\{key}.lua"
    if entry not in toc.read_text().splitlines():
        with open(toc, "a") as f:
            f.write(entry + "\n")
    print(f"{key}: {version or 'local'}, {len(auras)} auras, {len(icons)}/{len(ids)} icons"
          f"{' | ' + checks if checks else ''}", file=sys.stderr)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("id", nargs="?", help="Wago id")
    p.add_argument("--file", help="a !WA:2! export string on disk, instead of a Wago id")
    p.add_argument("--author", help="who made it (with --file; Wago supplies its own)")
    p.add_argument("--source", help="with --file: where the guide lives, e.g. your GitHub profile or forum post")
    p.add_argument("--class", dest="cls", choices=CLASSES)
    p.add_argument("--name")
    p.add_argument("--built", choices=["classic", "335"])
    p.add_argument("--status", default="untested")
    p.add_argument("--key")
    p.add_argument("--patch", help="Lua expression, e.g. NAG_ImportPatch.apply")
    p.add_argument("--checks", help="replace the scan, for a guide whose own patch handles it")
    p.add_argument("--catalog", action="store_true", help="only rebuild CATALOG.md")
    a = p.parse_args()
    if not a.catalog:
        if not ((a.id or (a.file and a.author and a.source)) and a.cls and a.name and a.built):
            p.error("a guide needs: (id | --file --author --source) --class --name --built")
        add(a)
    catalog()
