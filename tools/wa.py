#!/usr/bin/env python3
"""Read, write and convert WeakAuras export strings, offline.

    python3 tools/wa.py decode <key | file>          export string -> JSON
    python3 tools/wa.py encode <file.json>           JSON -> export string
    python3 tools/wa.py new --title "My Guide" --class MAGE
    python3 tools/wa.py from-apl <file.json> [--title T] [--class C]
    python3 tools/wa.py to-apl <key | file> [--into settings.json]
    python3 tools/wa.py sim <key | file> settings.json [--cli wowsim/wowsimcli]
    python3 tools/wa.py sim fonsas_dk settings.json --lua [--log fight.lua] [--pace ms|file]
    python3 tools/wa.py pace [NextActionGuide.lua] [--out pace.txt] [-v]

`new` prints a starter guide: a group holding one icon, driven by
tools/engine.lua and a priority list you edit in /wa (the icon's Actions, On
Init). `from-apl` fills that priority list from a wowsims rotation: an
.apl.json preset, or the settings JSON the sim exports (Import/Export, JSON).
`to-apl` goes the other way, reading a guide's icons in priority order into a
wowsims rotation; with --into it writes a sim settings file you can import.
`sim --lua` runs Fonsas' own frost Lua inside a patched sim (issue 0008);
`--pace` makes it press like a player, from the delays `pace` measures in
/naglog fights (issue 0007, phase 2b).

Both conversions are rough on purpose: enough to compare a guide with a sim,
not a replacement for playing it. Anything they cannot translate is listed on
stderr, and left out of the result.
"""
import argparse, json, os, pathlib, re, sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from add_guide import ADDON, CLASSES, decode, encode

ENGINE = pathlib.Path(__file__).resolve().parent / "engine.lua"


def read_string(src):
    """An export string from a guide key in auras/ or from a file."""
    p = ADDON / "auras" / f"{src}.lua"
    text = (p if p.exists() else pathlib.Path(src)).read_text(encoding="utf-8")
    m = re.search(r"!WA:2![^\]\s]+", text)
    assert m, f"{src}: no !WA:2! string"
    return m.group(0)


# --- the template -----------------------------------------------------------

TRIGGER = """function()
    local e = aura_env
    if GetTime() - (e.last or 0) > 0.1 then
        e.last = GetTime()
        e.spell, e.dim = e.pick()
        e.icon = e.spell and select(3, GetSpellInfo(e.spell))
        local r = WeakAuras.GetRegion(e.id)
        if r then r:SetDesaturated(e.dim == true) end
    end
    return e.spell ~= nil
end"""

# Moves a strict sequence on to its next step (engine.lua, e.cast).
CAST = """function(_, unit, spellName)
    if unit == "player" and aura_env.cast then aura_env.cast(spellName) end
    return false
end"""

EXAMPLE = """aura_env.priority = {
    -- { spellID, function() return <condition> end }, highest priority first.
    -- The helpers are the local functions above: active, remains, stacks,
    -- ready, cooldown, power, combo, health, ttd, targets, runes, ...
    -- { 47867, function() return not active("target", 47867, true) end },
    -- { 47838 },
}"""


def guide(title, cls, priority):
    """A group with one icon. WeakAuras fills in every field left out on import."""
    icon = f"{title} - next"
    pos = {"anchorFrameType": "SCREEN", "anchorPoint": "CENTER", "selfPoint": "CENTER",
           "xOffset": 0, "yOffset": 0, "internalVersion": 85, "tocversion": 30300,
           "information": {}, "conditions": [], "authorOptions": [], "config": {}}
    load = {"use_class": True, "class": {"single": cls, "multi": {}}} if cls else {"class": {"multi": {}}}
    return {
        "m": "d", "s": "5.21.9", "v": 2000,
        "d": {**pos, "id": title, "regionType": "group", "controlledChildren": [icon],
              "load": {"class": {"multi": {}}}, "triggers": {}},
        "c": [{**pos, "id": icon, "parent": title, "regionType": "icon", "iconSource": -1,
               "width": 64, "height": 64, "cooldown": False, "load": load,
               "triggers": {1: {"trigger": {"type": "custom", "custom_type": "status", "check": "update",
                                            "events": "", "unit": "player", "custom": TRIGGER,
                                            "customIcon": "function() return aura_env.icon end",
                                            "customName": "function() return aura_env.spell and GetSpellInfo(aura_env.spell) end"},
                                "untrigger": {}},
                            2: {"trigger": {"type": "custom", "custom_type": "event",
                                            "events": "UNIT_SPELLCAST_SUCCEEDED", "custom": CAST},
                                "untrigger": {}},
                            "activeTriggerMode": -10, "disjunctive": "any"},
               "actions": {"init": {"do_custom": True, "custom": ENGINE.read_text() + "\n" + priority},
                           "start": {}, "finish": {}}}],
    }


# --- wowsims rotation -> guide ----------------------------------------------

class Skip(Exception):
    pass


UNITS = {"Self": "player", "Player": "player", "CurrentTarget": "target", "Target": "target", "Pet": "pet"}
OPS = {"OpEq": "==", "OpNe": "~=", "OpLt": "<", "OpLe": "<=", "OpGt": ">", "OpGe": ">=",
       "OpAdd": "+", "OpSub": "-", "OpMul": "*", "OpDiv": "/"}
POWER = {"currentMana": 0, "currentRage": 1, "currentFocus": 2, "currentEnergy": 3, "currentRunicPower": 6}
RUNE = {"RuneBlood": 1, "RuneUnholy": 2, "RuneFrost": 3, "RuneDeath": 4}
SLOT = {"SlotLeftBlood": 1, "SlotRightBlood": 2, "SlotLeftUnholy": 3, "SlotRightUnholy": 4,
        "SlotLeftFrost": 5, "SlotRightFrost": 6}
EXECUTE = {"E20": 0.2, "E25": 0.25, "E35": 0.35}


def unit(ref, default):
    t = (ref or {}).get("type")
    if t and t not in UNITS:
        raise Skip(f"unit {t}")
    return f'"{UNITS[t] if t else default}"'


def spell(a):
    if "spellId" not in (a or {}):
        raise Skip("item or other action")  # potions, trinkets: not a spell to press
    return str(a["spellId"])


def const(s):
    s = str(s).strip()
    if s.lower() in ("true", "false"):
        return s.lower()
    m = re.fullmatch(r"(-?[\d.]+)\s*(ms|s|%)?", s)
    if not m:
        raise Skip(f"const {s!r}")
    n = float(m[1]) / {"ms": 1000, "%": 100}.get(m[2], 1)
    return f"{n:g}"


def val(v):
    """One wowsims APLValue as a Lua expression over engine.lua's helpers."""
    kv = [(k, x) for k, x in (v or {}).items() if k != "uuid"]
    if len(kv) != 1:
        raise Skip("empty value")
    (k, x), = kv
    x = x or {}
    aura_unit = lambda: unit(x.get("sourceUnit"), "player")
    dot_unit = lambda: unit(x.get("targetUnit"), "target")
    simple = {"currentTime": "elapsed()", "remainingTime": "ttd()", "numberTargets": "targets()",
              "currentTimePercent": "(elapsed() / (elapsed() + ttd()))",
              "remainingTimePercent": "(ttd() / (elapsed() + ttd()))",
              "currentComboPoints": "combo()", "gcdIsReady": "(gcd() == 0)", "gcdTimeToReady": "gcd()"}
    if k in simple:
        return simple[k]
    if k in POWER:
        return f"power({POWER[k]})"
    if k == "const":
        return const(x.get("val", "0"))
    if k in ("and", "or"):
        vals = [val(i) for i in x.get("vals") or []]
        return "(" + f" {k} ".join(vals) + ")" if vals else ("true" if k == "and" else "false")
    if k == "not":
        return f"(not {val(x['val'])})"
    if k in ("cmp", "math"):
        return f"({val(x['lhs'])} {OPS[x.get('op', 'OpEq')]} {val(x['rhs'])})"
    if k in ("min", "max"):
        return f"math.{k}(" + ", ".join(val(i) for i in x["vals"]) + ")"
    if k == "isExecutePhase":
        return f'(health("target") <= {EXECUTE.get(x.get("threshold"), 0.2)})'
    if k == "currentHealthPercent":
        return f"health({aura_unit()})"
    if k == "currentManaPercent":
        return f"mana({aura_unit()})"
    if k in ("spellIsReady", "spellTimeToReady", "spellCastTime", "spellCanCast", "spellIsChanneling"):
        fn = {"spellIsReady": "ready", "spellTimeToReady": "cooldown", "spellCastTime": "castTime",
              "spellCanCast": "usable", "spellIsChanneling": "channeling"}[k]
        return f"{fn}({spell(x.get('spellId'))})"
    if k in ("auraIsActive", "auraIsActiveWithReactionTime"):
        return f"active({aura_unit()}, {spell(x.get('auraId'))})"
    if k == "auraRemainingTime":
        return f"remains({aura_unit()}, {spell(x.get('auraId'))})"
    if k == "auraNumStacks":
        return f"stacks({aura_unit()}, {spell(x.get('auraId'))})"
    if k == "auraShouldRefresh":
        overlap = val(x["maxOverlap"]) if x.get("maxOverlap") else "0"
        return f"(remains({aura_unit()}, {spell(x.get('auraId'))}) <= {overlap})"
    if k == "dotIsActive":
        return f"active({dot_unit()}, {spell(x.get('spellId'))}, true)"
    if k == "dotRemainingTime":
        return f"remains({dot_unit()}, {spell(x.get('spellId'))}, true)"
    if k in ("currentRuneCount", "currentNonDeathRuneCount"):
        return f"runes({RUNE[x['runeType']]}, {'true' if k == 'currentRuneCount' else 'false'})"
    if k in ("runeCooldown", "nextRuneCooldown"):
        return f"runeWait({RUNE[x['runeType']]})"
    if k in ("currentRuneDeath", "currentRuneActive", "runeSlotCooldown"):
        fn = {"currentRuneDeath": "runeDeath", "currentRuneActive": "runeReady", "runeSlotCooldown": "runeCd"}[k]
        return f"{fn}({SLOT[x['runeSlot']]})"
    raise Skip(k)


def actions(a, cond, out, notes):
    """Flatten one APLAction into (spell, condition, source) lines."""
    a = dict(a)
    c = [val(a.pop("condition"))] if a.get("condition") else []
    c = cond + c
    kv = [(k, x) for k, x in a.items() if k != "uuid"]
    if len(kv) != 1:
        raise Skip("empty action")
    (k, x), = kv
    if k in ("castSpell", "channelSpell"):
        out.append((spell(x.get("spellId")), c, k))
    elif k == "multidot":
        sid = spell(x.get("spellId"))
        overlap = val(x["maxOverlap"]) if x.get("maxOverlap") else "0"
        out.append((sid, c + [f'(remains("target", {sid}, true) <= {overlap})'], k))
    elif k == "strictSequence":
        # engine.lua casts the list in order (see e.cast). Untranslatable steps
        # (waitUntil, items) are left out: the engine waits for each step anyway.
        ids = []
        for sub in x.get("actions") or []:
            sub_out = []
            try:
                actions(sub, [], sub_out, notes)
            except Skip as s:
                notes.append(f"{k} {x.get('name', '')}: skipped a {s}")
                continue
            for sid, sc, _ in sub_out:
                if sc:
                    notes.append(f"{k} {x.get('name', '')}: step {sid}'s own condition dropped")
                ids.append(sid)
        if not ids:
            raise Skip("empty strictSequence")
        out.append(("{ " + ", ".join(ids) + " }", c, k))
    elif k == "sequence":
        # ponytail: a non-strict sequence (resumable, reset by resetSequence)
        # becomes its first translatable step; no preset seen uses one yet.
        # Flattening every step let later ones jump the queue in game.
        steps = x.get("actions") or []
        for i, sub in enumerate(steps):
            try:
                actions(sub, c, out, notes)
            except Skip as s:
                notes.append(f"{k} {x.get('name', '')}: skipped a {s}")
                continue
            if steps[i + 1:]:
                notes.append(f"{k} {x.get('name', '')}: only its first step is suggested, "
                             f"{len(steps) - i - 1} later steps dropped")
            break
    elif k == "autocastOtherCooldowns":
        notes.append("autocastOtherCooldowns: other cooldowns are not suggested")
    else:
        raise Skip(k)


def from_apl(src):
    data = json.loads(pathlib.Path(src).read_text(encoding="utf-8"))
    apl = data if "priorityList" in data else (data.get("player") or {}).get("rotation") or {}
    cls = ((data.get("player") or {}).get("class") or "").removeprefix("Class").upper()
    lines, notes = [], []
    for i, item in enumerate(apl.get("priorityList") or [], 1):
        if item.get("hide"):
            continue
        out = []
        try:
            actions(item.get("action") or {}, [], out, notes)
        except Skip as s:
            notes.append(f"line {i}: skipped, {s} is not translated")
            continue
        for sid, c, kind in out:
            cond = " and ".join(c)
            lines.append(f"    {{ {sid}, function() return {cond} end }}," if cond else f"    {{ {sid} }},")
    if apl.get("prepullActions"):
        notes.append(f"{len(apl['prepullActions'])} prepull actions are not suggested")
    priority = "aura_env.priority = {\n" + "\n".join(lines) + "\n}"
    return priority, (cls if cls in CLASSES else None), notes


# --- guide -> wowsims rotation ----------------------------------------------

POWER_TYPES = {0: "currentManaPercent", 1: "currentRage", 2: "currentFocus", 3: "currentEnergy",
               4: "currentComboPoints", 6: "currentRunicPower"}
CMP = {"==": "OpEq", "~=": "OpNe", "!=": "OpNe", "<": "OpLt", "<=": "OpLe", ">": "OpGt", ">=": "OpGe"}


def items(trigs):
    if isinstance(trigs, list):
        return trigs
    return [v for k, v in sorted((k, v) for k, v in (trigs or {}).items() if isinstance(k, int))]


def num_id(x, names):
    """A spell ID from a trigger field, which may hold an ID or a name."""
    if isinstance(x, (int, float)) or (isinstance(x, str) and x.strip().isdigit()):
        return int(x)
    return names.get(str(x).strip().lower()) if x else None


def leaves(d, auras):
    """Every icon under group d, in group order. Older exports list the order
    in controlledChildren. Newer ones leave it out: then the export's own order
    is the group order, each child names its parent, and in a flat export no
    child names one, because they all belong to the top group."""
    by_id = {a["id"]: a for a in auras}
    top = d is auras[0]
    kids = [by_id[i] for i in d.get("controlledChildren") or [] if i in by_id] \
        or [a for a in auras[1:] if a.get("parent") == d["id"] or (top and not a.get("parent"))]
    for c in kids:
        if c.get("regionType") in ("group", "dynamicgroup"):
            yield from leaves(c, auras)
        else:
            yield c


def first(x):
    # ponytail: newer WeakAuras allow a list of comparisons; the first one stands for all
    return x[0] if isinstance(x, list) and x else x


def cmp(lhs, op, rhs):
    op, rhs = first(op), first(rhs)
    return {"cmp": {"op": CMP.get(op, "OpEq"), "lhs": lhs, "rhs": {"const": {"val": str(rhs)}}}}


def trigger_cond(t, names):
    """(spell this trigger names or None, APLValue or None, note or None)."""
    kind, ev = t.get("type"), t.get("event")
    if kind == "spell":
        sid = num_id(t.get("spellName"), names)
        if ev == "Cooldown Progress (Spell)":
            show = t.get("genericShowOn", "showOnCooldown")
            cond = {"spellIsReady": {"spellId": {"spellId": sid}}} if sid else None
            if show == "showOnCooldown" and cond:
                cond = {"not": {"val": cond}}
            return sid, (None if show == "showAlways" else cond), None
        return sid, None, None  # Action Usable, Spell Known: the sim checks those itself
    if kind == "aura2":
        ids = t.get("auraspellids") if t.get("useExactSpellId") else None
        sid = num_id((ids or t.get("auranames") or [None])[0], names)
        if not sid:
            return None, None, "aura by an unknown name"
        on_target = t.get("unit") == "target"
        ref = {"spellId": sid}
        if on_target and t.get("ownOnly"):
            active, left = {"dotIsActive": {"spellId": ref}}, {"dotRemainingTime": {"spellId": ref}}
        else:
            src = {"sourceUnit": {"type": "CurrentTarget"}} if on_target else {}
            active, left = {"auraIsActive": {"auraId": ref, **src}}, {"auraRemainingTime": {"auraId": ref, **src}}
        if t.get("matchesShowOn") == "showOnMissing":
            return sid, {"not": {"val": active}}, None
        if t.get("useRem") and first(t.get("rem")) not in (None, ""):
            return sid, {"and": {"vals": [active, cmp(left, t.get("remOperator", "<"), f"{first(t['rem'])}s")]}}, None
        return sid, active, None
    if kind == "unit" and ev == "Power" and t.get("use_power") and first(t.get("power")) not in (None, ""):
        name = POWER_TYPES.get(t.get("powertype", 0))
        if not name:
            return None, None, f"power type {t.get('powertype')}"
        rhs = f"{first(t['power'])}%" if name.endswith("Percent") else first(t["power"])
        return None, cmp({name: {}}, t.get("power_operator", ">="), rhs), None
    if kind == "unit" and ev == "Health" and t.get("unit") == "target" and t.get("use_percenthealth") \
            and first(t.get("percenthealth")) not in (None, ""):
        return None, cmp({"currentHealthPercent": {"sourceUnit": {"type": "CurrentTarget"}}},
                         t.get("percenthealth_operator", "<="), f"{first(t.get('percenthealth'))}%"), None
    return None, None, f"{kind}/{ev or ''}".rstrip("/")


def spell_names(auras, names):
    """Spell name -> ID, from spell triggers, where WeakAuras fills in the name
    for the ID. Aura triggers keep a name list and an ID list side by side, but
    only one is live and the other is often stale, so they are not paired."""
    for a in auras:
        for t in items(a.get("triggers")):
            tr = t.get("trigger") or {}
            if isinstance(tr.get("realSpellName"), str) and isinstance(tr.get("spellName"), (int, float)):
                names[tr["realSpellName"].lower()] = int(tr["spellName"])
    return names


def known_names():
    """Names every guide in auras/ resolves: an aura one guide names only by
    name, another usually pairs with its ID."""
    names = {}
    for p in sorted((ADDON / "auras").glob("*.lua")):
        d = decode(read_string(p.stem))
        spell_names([d["d"]] + (d.get("c") or []), names)
    return names


# Triggers a sim on a dummy can do without: the target is in range, the player
# is in combat and in form, and an item check does not pick the spell.
HARMLESS = ("unit/Range Check", "unit/Unit Characteristics", "unit/Conditions", "unit/Stance/Form/Aura", "item/")


def to_apl(data, names=None):
    auras = [data["d"]] + (data.get("c") or [])
    names = spell_names(auras, dict(names or {}))  # this guide's own pairs win
    icons = list(leaves(data["d"], auras)) if data.get("c") else [data["d"]]
    out, notes, dropped = [], [], {}
    for a in icons:
        conds, sid, mode, lost = [], None, (a.get("triggers") or {}), []
        mode = mode.get("disjunctive", "all") if isinstance(mode, dict) else "all"
        for t in items(a.get("triggers")):
            s, c, why = trigger_cond(t.get("trigger") or {}, names)
            sid = sid or s
            if c:
                conds.append(c)
            if why:
                dropped[why] = dropped.get(why, 0) + 1
                if not why.startswith(HARMLESS):
                    lost.append(why)
        if not sid:
            notes.append(f"{a['id']}: no spell found, left out")
            continue
        if mode == "custom":
            notes.append(f"{a['id']}: custom trigger logic, read as all triggers true")
        op = "or" if mode == "any" else "and"
        cond = conds[0] if len(conds) == 1 else {op: {"vals": conds}} if conds else None
        action = {"castSpell": {"spellId": {"spellId": sid}}}
        item = {"action": {"condition": cond, **action} if cond else action}
        # Dropping one of several required triggers widens the line, and a wide
        # line high in the list starves everything under it. Keep it visible in
        # the sim's editor, but switched off.
        if lost and mode != "any":
            item["hide"] = True
            notes.append(f"{a['id']}: switched off in the sim, lost {', '.join(sorted(set(lost)))}")
        out.append(item)
    for why, n in sorted(dropped.items(), key=lambda x: -x[1]):
        notes.append(f"{n} triggers not translated: {why}")
    return {"type": "TypeAPL", "priorityList": out}, notes


# --- wowsimcli ----------------------------------------------------------------

def sim_request(settings, rotation=None, iterations=None):
    """The sim's exported settings, as the RaidSimRequest wowsimcli takes."""
    s = settings
    player = dict(s["player"], **({"rotation": rotation} if rotation else {}))
    # ponytail: one player, no target dummies; add them if a guide's AoE matters
    return {
        "raid": {"parties": [{"players": [player], "buffs": s.get("partyBuffs", {})}],
                 "buffs": s.get("raidBuffs", {}), "debuffs": s.get("debuffs", {}),
                 "tanks": s.get("tanks", [])},
        "encounter": s.get("encounter", {}),
        "simOptions": {"iterations": iterations or s.get("settings", {}).get("iterations", 3000),
                       "randomSeed": 1},
    }


def run_sim(cli, request, env=None):
    """Average DPS of the first player, from one wowsimcli run."""
    import os, subprocess, tempfile
    with tempfile.TemporaryDirectory() as d:
        inp, out = pathlib.Path(d, "in.json"), pathlib.Path(d, "out.json")
        inp.write_text(json.dumps(request))
        r = subprocess.run([cli, "sim", "--infile", inp, "--outfile", out], capture_output=True,
                           env={**os.environ, **(env or {})})
        if r.returncode:
            sys.exit(f"wowsimcli failed:\n{r.stderr.decode(errors='replace')[-3000:]}")
        res = json.loads(out.read_text())
    if res.get("errorResult"):
        sys.exit(f"wowsimcli: {res['errorResult']}")
    return res["raidMetrics"]["parties"][0]["players"][0]["dps"]["avg"]


# --- Fonsas' own Lua in the sim (issue 0008) ----------------------------------
#
# The sim fork's sim/deathknight/dps/fonsas.go runs the frost manager behind the
# APL action customRotation. It reads the manager from the file below, named by
# FONSAS_LUA; FONSAS_LOG makes it write its first iteration as a /naglog;
# FONSAS_PACE (ms, or a file of them) delays each GCD press like a player.

# Writes "Rotation manager - frost" as /nagimport installs it (decoded, then
# NAG_ImportPatch.apply: tests/fonsas_harness.lua builds it that way), with what
# the harness answers for NAG_335_SpellID and the patches/classic.lua shims.
FONSAS_LUA = r"""
local H = dofile("tests/fonsas_harness.lua")
local m = H.manager()
local function long(s)
    local eq = ""
    while s:find("]" .. eq .. "]", 1, true) do eq = eq .. "=" end
    return "[" .. eq .. "[\n" .. s .. "]" .. eq .. "]"
end
local function sorted(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    return keys
end
local function value(v) return type(v) == "string" and ("%q"):format(v) or tostring(v) end
local out = { "-- tools/wa.py: Fonsas' frost manager for the sim, from auras/fonsas_dk.lua", "return {",
    "id = " .. value(m.id) .. ",", "config = {" }
for _, k in ipairs(sorted(m.config)) do out[#out + 1] = ("  [%q] = %s,"):format(k, value(m.config[k])) end
out[#out + 1] = "},"
out[#out + 1] = "init = " .. long(m.actions.init.custom) .. ","
out[#out + 1] = "triggers = {"
local i = 1
while m.triggers[i] do
    local t = m.triggers[i].trigger
    out[#out + 1] = ("{ events = %q, custom = %s },"):format(t.events or "", long(t.custom))
    i = i + 1
end
out[#out + 1] = "},"
out[#out + 1] = "spellIDs = {"
for _, k in ipairs(sorted(H.SPELL_ID)) do out[#out + 1] = ("  [%q] = %d,"):format(k, H.SPELL_ID[k]) end
out[#out + 1] = "},"
local f = assert(io.open(H.ROOT .. "/NextActionGuide/patches/classic.lua"))
out[#out + 1] = "shims = " .. long(f:read("a")) .. ","
f:close()
out[#out + 1] = "}"
assert(io.open(arg[1], "w")):write(table.concat(out, "\n"), "\n"):close()
"""


def fonsas_lua(path):
    """Write the frost manager file the sim's FONSAS_LUA names."""
    import subprocess
    r = subprocess.run(["lua", "-", str(path)], input=FONSAS_LUA, text=True, capture_output=True,
                       cwd=ADDON.parent)
    assert r.returncode == 0, r.stderr


# Off-GCD cooldowns that stay on the preset's lines until Fonsas' own signals
# drive them (issue 0007, phase 2): Unbreakable Armor, Blood Tap, Empower Rune
# Weapon, the racials, Hyperspeed gloves.
COOLDOWNS = {51271, 45529, 47568, 33697, 26297, 20594, 54758}
ERW = 47568
DISEASES = {"and": {"vals": [{"dotIsActive": {"spellId": {"spellId": 55095}}},
                             {"dotIsActive": {"spellId": {"spellId": 55078}}}]}}
NO_RUNE_READY = {"and": {"vals": [cmp({"currentRuneCount": {"runeType": t}}, "==", 0)
                                  for t in ("RuneBlood", "RuneFrost", "RuneUnholy")]}}


def fonsas_rotation(apl):
    """The preset's prepull and cooldown lines, then customRotation, where
    Fonsas presses everything on the GCD. A strict sequence keeps only its
    cooldown steps, held until both diseases are up, as the preset's disease
    lines outrank its sequences; Empower Rune Weapon, which comes after GCD
    steps in the preset's opener, also waits until no rune is ready."""
    def cast_id(a):
        return ((a.get("castSpell") or {}).get("spellId") or {})

    def both(conds):
        conds = [c for c in conds if c]
        return conds[0] if len(conds) == 1 else {"and": {"vals": conds}}

    lines = []
    for item in apl.get("priorityList") or []:
        a = item.get("action") or {}
        if item.get("hide"):
            continue
        sid = cast_id(a)
        if "autocastOtherCooldowns" in a or sid.get("spellId") in COOLDOWNS \
                or sid.get("otherId") == "OtherActionPotion" or "itemId" in sid:
            lines.append(item)
        elif "strictSequence" in a:
            steps = [s for s in a["strictSequence"].get("actions") or [] if cast_id(s).get("spellId") in COOLDOWNS]
            held = [a.get("condition"), DISEASES]
            if [s for s in steps if cast_id(s)["spellId"] != ERW]:
                lines.append({"action": {"condition": both(held), "strictSequence": {
                    "actions": [s for s in steps if cast_id(s)["spellId"] != ERW]}}})
            if any(cast_id(s)["spellId"] == ERW for s in steps):
                lines.append({"action": {"condition": both(held + [NO_RUNE_READY]),
                                         "castSpell": {"spellId": {"spellId": ERW}}}})
    lines.append({"action": {"customRotation": {}}})
    return {"type": "TypeAPL", "prepullActions": apl.get("prepullActions") or [], "priorityList": lines}


def sim_fonsas(cli, settings, iterations=None, log=None, pace=None):
    """Fonsas' DPS from its own Lua, and the seconds wowsimcli took. With
    `log`, a 1-iteration run also writes that fight as a /naglog. `pace` is
    FONSAS_PACE: a delay in ms, or a file of them (`wa.py pace --out`)."""
    import tempfile, time
    rotation = fonsas_rotation(settings["player"]["rotation"])
    with tempfile.TemporaryDirectory() as d:
        lua = pathlib.Path(d, "fonsas_frost.lua")
        fonsas_lua(lua)
        env = {"FONSAS_LUA": str(lua), "FONSAS_LOG": "", "FONSAS_PACE": ""}
        if pace:
            env["FONSAS_PACE"] = pace if re.fullmatch(r"[\d.]+", pace) else str(pathlib.Path(pace).resolve())
        start = time.time()
        dps = run_sim(cli, sim_request(settings, rotation, iterations), env)
        took = time.time() - start
        if log:
            run_sim(cli, sim_request(settings, rotation, 1), dict(env, FONSAS_LOG=str(pathlib.Path(log).resolve())))
    return dps, took


# --- human pace (issue 0007, phase 2b) ----------------------------------------
#
# How long after "could have pressed" the player pressed each GCD spell, read
# from /naglog fights: could = the latest of the GCD's end, the Fonsas icon with
# that spell's texture showing, and the runes the cast spent being back. The
# sim's FONSAS_PACE draws its delays from these.

# your client's WTF/Account/<ACCOUNT>/SavedVariables/NextActionGuide.lua
NAGLOG = os.environ.get("NAGLOG")
# The GCD after a strike is 1.5 s; after a spell (Pestilence, Howling Blast, Raise
# Dead, ...) spell haste shortens it, as wowsims has it: in the logs a spell is
# followed as soon as 1.2 s later, a strike never under 1.5 s (0.1 s rounding).
GCD = 1.5
STRIKES = {"Obliterate", "Frost Strike", "Blood Strike", "Plague Strike", "Death Strike", "Horn of Winter"}
GCD_SPELLS = STRIKES | {"Pestilence", "Howling Blast", "Icy Touch", "Raise Dead", "Blood Boil", "Death Coil",
                        "Death and Decay"}
RUNE_SPELLS = {"Obliterate", "Blood Strike", "Plague Strike", "Death Strike", "Pestilence", "Howling Blast",
               "Icy Touch", "Blood Boil", "Death and Decay", "Unbreakable Armor"}
OFF_GCD = {"Unbreakable Armor", "Blood Tap", "Empower Rune Weapon", "Blood Fury", "Hyperspeed Acceleration"}
HASTE_BUFFS = {"Hyperspeed Acceleration": 340 / 32.79}  # spell haste %, from rating
NAGLINE = re.compile(r"^(-?[\d.]+) (\w+) ?(.*?) \| rp (\d+) runes (\S+) \| tgt .*? \| me (.*)$")
PACE_OUTLIER = 1.0  # s: a longer delay is a fumble or a choice, not reaction


def naglog_fights(path):
    """The dummy fights of a /naglog SavedVariables file, as lists of
    (t, kind, rest, rp, runes, me) from the start line to the end line, and
    the spell haste % /nagprobe last read (0 without a probe)."""
    text = pathlib.Path(path).read_text(encoding="utf-8", errors="replace")
    fights, cur, haste = [], None, 0.0
    for raw in re.findall(r'^\s*"((?:[^"\\]|\\.)*)",', text, re.M):
        raw = re.sub(r"\\(.)", r"\1", raw)
        probe = re.match(r"probe haste shims = [-\d.]+, [-\d.]+, ([-\d.]+)", raw)
        haste = float(probe[1]) if probe else haste
        m = NAGLINE.match(raw)
        if not m:
            continue
        line = (float(m[1]), m[2], m[3], int(m[4]), m[5], m[6])
        if line[1] == "start":
            cur = [line] if "Training Dummy" in line[2] else None
            if cur:
                fights.append(cur)
        elif cur is not None:
            cur.append(line)
            if line[1] == "end":
                cur = None
    return fights, haste


def pace_fight(lines, haste=0.0):
    """One fight's GCD presses and cooldown presses. Each GCD press after the
    opener (everything up to the first Pestilence: the owner's macro) gets its
    delay from "could have pressed"; `why` names what bound it. `haste` is
    the spell haste % from rating, for the GCD after a spell."""
    # Runes: back 10 s after a spend, minus the time it sat ready (up to 2.5 s,
    # rune grace; none for a rune full since before the pull), unless a line
    # shows it back sooner (Blood Tap, ERW). ready[i] = when it came back.
    ready, spent, back = [None] * 6, [False] * 6, [0.0] * 6
    for i, c in enumerate(lines[0][4]):
        if c.islower():  # spent by the pull, just before combat started
            spent[i], back[i] = True, 9.95

    def spend(i, t):
        grace = 0 if ready[i] is None else min(2.5, max(0.0, t - ready[i]))
        spent[i], back[i] = True, t + 10 - grace

    icons, presses, cds, gcds = {}, [], [], []
    opener, prev = True, lines[0][4]
    for t, kind, rest, rp, runes, me in lines:
        used = {}  # rune -> when it had come back
        for i in range(6):
            up = runes[i].isupper()
            if spent[i] and back[i] <= t + 1e-6:
                if up:
                    spent[i], ready[i] = False, back[i]
                elif kind == "cast" and rest.rpartition(" ")[0] in RUNE_SPELLS:  # back, spent again
                    ready[i] = back[i]
                    used[i] = ready[i]
                    spend(i, t)
                else:  # later than modelled
                    back[i] = t + 0.05
            elif spent[i] and up:
                spent[i], ready[i] = False, t
            elif not spent[i] and not up:
                used[i] = ready[i]
                spend(i, t)
        # Fonsas' icons end in a number ("OB 5", "RD 2 3"); others are other guides'.
        # An icon hidden in the same 0.1 s as the cast still counts: a cooldown
        # icon (Raise Dead, UA) hides as its cooldown starts, a poll before the cast.
        if kind in ("show", "tex", "hide"):
            m = re.match(r'"(.*? \d)" ?(\S*)$', rest)
            if m:
                if kind == "hide":
                    if m[1] in icons:
                        icons[m[1]] = icons[m[1]][:2] + (t,)
                elif icons.get(m[1], ("", 0, None))[0] != m[2] or icons[m[1]][2] is not None:
                    icons[m[1]] = (m[2], t, None)
        if kind == "cast":
            name, _, tex = rest.rpartition(" ")
            shown = [since for icon_tex, since, hid in icons.values()
                     if icon_tex == tex and (hid is None or hid >= t - 0.01)]
            if name in GCD_SPELLS:
                h = 1 + haste / 100
                for buff, pct in HASTE_BUFFS.items():
                    h *= 1 + pct / 100 if buff + " " in me else 1
                gcds.append((t, name, rp, GCD if name in STRIKES else max(1.0, GCD / h)))
                if opener:
                    opener = name != "Pestilence"
                    presses.append({"t": t, "spell": name, "skip": "opener"})
                elif not shown:
                    presses.append({"t": t, "spell": name, "skip": "no Fonsas icon for it"})
                else:
                    # a spent rune's need is met by the earliest rune of its letter
                    # that was ready, it or one still ready after the cast
                    def met(i):
                        times = [used[i]] + [ready[r] for r in range(6) if r not in used and runes[r].isupper()
                                             and prev[r].isupper() and runes[r] == prev[i].upper()]
                        return min(-99 if x is None else x for x in times)
                    bounds = {"gcd": gcds[-2][0] + gcds[-2][3] if len(gcds) > 1 else -99, "icon": min(shown),
                              "runes": max([met(i) for i in used] or [-99])}
                    why = max(bounds, key=bounds.get)
                    presses.append({"t": t, "spell": name, "delay": round(t - bounds[why], 2), "why": why})
            elif name in OFF_GCD:
                cds.append({"t": t, "spell": name, "opener": opener,
                            "icon": round(t - min(shown), 2) if shown else None,
                            "gcd": round(t - gcds[-1][0], 2) if gcds else None})
        prev = runes
    for p in presses:
        if p.get("delay", 0) > PACE_OUTLIER:
            p["skip"] = f"outlier over {PACE_OUTLIER} s"
    return presses, cds, gcds


def fight_stats(lines, gcds):
    """Obliterates, mean gap between GCD casts and time at 125+ runic power,
    over the active part (pull to last GCD cast)."""
    last = gcds[-1][0] if gcds else 0
    capped = sum(min(b[0], last) - a[0] for a, b in zip(lines, lines[1:]) if a[3] >= 125 and a[0] < last)
    gap = (gcds[-1][0] - gcds[0][0]) / (len(gcds) - 1) if len(gcds) > 1 else 0
    return {"active": last, "gcd casts": len(gcds), "obliterates": sum(g[1] == "Obliterate" for g in gcds),
            "mean gap": gap, "rp 125+": capped}


def quantile(xs, q):
    xs = sorted(xs)
    k = (len(xs) - 1) * q
    lo = int(k)
    return xs[lo] + (xs[min(lo + 1, len(xs) - 1)] - xs[lo]) * (k - lo)


def pace(path, out=None, verbose=False):
    """Print the pace measured in a /naglog file; with `out`, write the kept
    delays (ms, one per line) for wa.py sim --pace."""
    import statistics
    fights, haste = naglog_fights(path)
    if not fights:
        sys.exit(f"{path}: no dummy fight")
    kept, skipped, cds = [], {}, []
    for n, lines in enumerate(fights, 1):
        presses, fcds, gcds = pace_fight(lines, haste)
        s = fight_stats(lines, gcds)
        d = [p["delay"] for p in presses if "skip" not in p]
        print(f"fight {n}: {s['active']:.1f} s to the last GCD cast, {s['gcd casts']} GCD casts, "
              f"{s['obliterates']} Obliterate, mean gap {s['mean gap']:.2f} s, rp 125+ for {s['rp 125+']:.1f} s; "
              f"pace n={len(d)} mean {statistics.mean(d) if d else 0:.2f} s")
        for p in presses:
            if "skip" in p:
                skipped.setdefault(p["skip"], []).append(f"f{n} {p['t']:.1f} {p['spell']}"
                                                         + (f" {p['delay']:+.1f}" if "delay" in p else ""))
            if verbose:
                print(f"  {p['t']:5.1f} {p['spell']:<14} " + (f"skip: {p['skip']}" if "skip" in p else "")
                      + (f" delay {p['delay']:+.2f} after {p['why']}" if "delay" in p else ""))
        kept += d
        cds += [dict(c, fight=n) for c in fcds]
    if not kept:
        sys.exit("no GCD press to measure")
    print(f"\nGCD presses kept: {len(kept)}; delay after could-have-pressed (s, logged at 0.1 s):")
    print(f"  mean {statistics.mean(kept):.3f}  stdev {statistics.stdev(kept) if len(kept) > 1 else 0:.3f}  "
          + "  ".join(f"p{int(q * 100)} {quantile(kept, q):.2f}" for q in (0.1, 0.25, 0.5, 0.75, 0.9))
          + f"  min {min(kept):.2f}  max {max(kept):.2f}")
    print(f"  mean with negatives (log rounding) as 0: {statistics.mean(max(0, x) for x in kept):.3f}")
    for why, which in skipped.items():
        print(f"excluded, {why}: {len(which)} ({', '.join(which)})")
    print("\ncooldown presses (s after its Fonsas icon showed / after the last GCD cast):")
    for c in cds:
        print(f"  f{c['fight']} {c['t']:5.1f} {c['spell']:<24} icon {c['icon'] if c['icon'] is not None else '-':>4}  "
              f"gcd {c['gcd'] if c['gcd'] is not None else '-':>4}" + ("  (opener)" if c["opener"] else ""))
    if out:
        pathlib.Path(out).write_text(f"# GCD press delays in ms, from {path} (tools/wa.py pace)\n"
                                     + "".join(f"{max(0, round(x * 1000))}\n" for x in kept))
        print(f"\n{len(kept)} delays written to {out} (negatives as 0)")


# --- command line -------------------------------------------------------------

def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("decode").add_argument("src")
    sub.add_parser("encode").add_argument("json")
    for name in ("new", "from-apl"):
        s = sub.add_parser(name)
        if name == "from-apl":
            s.add_argument("apl")
        s.add_argument("--title", required=name == "new")
        s.add_argument("--class", dest="cls", choices=CLASSES)
    s = sub.add_parser("to-apl")
    s.add_argument("src")
    s.add_argument("--into", help="a settings JSON exported from the sim; its rotation is replaced")
    s = sub.add_parser("sim")
    s.add_argument("src")
    s.add_argument("settings", help="a settings JSON exported from the sim")
    s.add_argument("--cli", default=str(pathlib.Path(__file__).resolve().parent.parent / "wowsim" / "wowsimcli"))
    s.add_argument("--iterations", type=int)
    s.add_argument("--lua", action="store_true", help="fonsas_dk only: run the guide's own frost Lua in the sim")
    s.add_argument("--log", help="with --lua: write one simmed fight here as a /naglog")
    s.add_argument("--pace", help="with --lua: the player's delay per GCD press, in ms or a file from `pace --out`")
    s = sub.add_parser("pace")
    s.add_argument("naglog", nargs="?", default=NAGLOG, help="a /naglog SavedVariables file (default: $NAGLOG)")
    s.add_argument("--out", help="write the kept delays here, for sim --pace")
    s.add_argument("-v", action="store_true", dest="verbose", help="every press")
    a = p.parse_args()

    if a.cmd == "decode":
        print(json.dumps(decode(read_string(a.src)), indent=1, ensure_ascii=False))
    elif a.cmd == "encode":
        print(encode(json.loads(pathlib.Path(a.json).read_text(encoding="utf-8"),
                                object_pairs_hook=lambda kv: {int(k) if k.isdigit() else k: v for k, v in kv})))
    elif a.cmd == "new":
        print(encode(guide(a.title, a.cls, EXAMPLE)))
    elif a.cmd == "from-apl":
        priority, cls, notes = from_apl(a.apl)
        title = a.title or pathlib.Path(a.apl).name.split(".")[0].replace("_", " ").title()
        print(encode(guide(title, a.cls or cls, priority)))
        for n in notes:
            print("note:", n, file=sys.stderr)
        print(f"{priority.count(chr(10)) - 1} priority lines", file=sys.stderr)
    elif a.cmd == "to-apl":
        apl, notes = to_apl(decode(read_string(a.src)), known_names())
        if a.into:
            settings = json.loads(pathlib.Path(a.into).read_text(encoding="utf-8"))
            settings.setdefault("player", {})["rotation"] = apl
            apl = settings
        print(json.dumps(apl, indent=1))
        for n in notes:
            print("note:", n, file=sys.stderr)
        print(f"{len(apl.get('priorityList', apl.get('player', {}).get('rotation', {}).get('priorityList', [])))} "
              "rotation lines", file=sys.stderr)
    elif a.cmd == "pace":
        if not a.naglog:
            sys.exit("pace: give a /naglog file or set NAGLOG")
        pace(a.naglog, a.out, a.verbose)
    elif a.cmd == "sim":
        settings = json.loads(pathlib.Path(a.settings).read_text(encoding="utf-8"))
        if not settings.get("player", {}).get("rotation", {}).get("priorityList"):
            # The web UI swaps "Auto" for the spec's default APL before simming; wowsimcli does not.
            sys.exit("the settings have no APL rotation: in the sim's Rotation tab pick a preset "
                     "(not Auto), then export again")
        own = run_sim(a.cli, sim_request(settings, iterations=a.iterations))
        if a.lua:
            if a.src != "fonsas_dk":
                sys.exit("--lua runs Fonsas' frost manager only: sim fonsas_dk settings.json --lua")
            theirs, took = sim_fonsas(a.cli, settings, a.iterations, a.log, a.pace)
            n = a.iterations or settings.get("settings", {}).get("iterations", 3000)
            print(f"sim's rotation   {own:8.0f} dps")
            print(f"Fonsas' own Lua  {theirs:8.0f} dps  ({theirs / own - 1:+.1%})  "
                  f"{took / n * 1000:.1f} ms per iteration")
            print("cooldowns (UA, BT, ERW, racials, gloves) on the preset's lines; "
                  + (f"human pace {a.pace}" + (" ms" if re.fullmatch(r"[\d.]+", a.pace) else "")
                     + " per GCD press" if a.pace else "no human pace"))
            if a.log:
                print(f"one fight as a /naglog: {a.log} (replay: lua tests/fonsas_harness.lua {a.log})")
            return
        apl, notes = to_apl(decode(read_string(a.src)), known_names())
        for n in notes:
            print("note:", n, file=sys.stderr)
        theirs = run_sim(a.cli, sim_request(settings, apl, a.iterations))
        print(f"sim's rotation   {own:8.0f} dps")
        print(f"guide's rotation {theirs:8.0f} dps  ({theirs / own - 1:+.1%})")


if __name__ == "__main__":
    main()
