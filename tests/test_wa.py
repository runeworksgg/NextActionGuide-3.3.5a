# Pins tools/wa.py and tools/engine.lua. Run from the repo root:
#   python3 tests/test_wa.py
#
# 1. A wowsims rotation becomes a guide whose engine, run under plain Lua with
#    a mocked 3.3.5a API, suggests the right spell as the auras change.
# 2. Every guide in auras/ reads into a rotation that the other direction can
#    read back, so the two halves stay in step.
import json, pathlib, subprocess, sys, tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "tools"))
import wa
from add_guide import ADDON, decode

# Curse of Doom when it is missing, Life Tap when its buff is about to drop,
# else Shadow Bolt. The potion line must be skipped, not break the list.
APL = {"type": "TypeAPL", "priorityList": [
    {"action": {"castSpell": {"spellId": {"otherId": "OtherActionPotion"}}}},
    {"action": {"condition": {"not": {"val": {"dotIsActive": {"spellId": {"spellId": 47867}}}}},
                "castSpell": {"spellId": {"spellId": 47867}}}},
    {"action": {"condition": {"cmp": {"op": "OpLt",
                                      "lhs": {"auraRemainingTime": {"auraId": {"spellId": 63321}}},
                                      "rhs": {"const": {"val": "3s"}}}},
                "castSpell": {"spellId": {"spellId": 57946}}}},
    {"action": {"castSpell": {"spellId": {"spellId": 47809}}}},
]}

MOCK = r"""
local SPELLS = { [47867] = "Curse of Doom", [57946] = "Life Tap", [63321] = "Life Tap", [47809] = "Shadow Bolt" }
local KNOWN = { ["Curse of Doom"] = true, ["Life Tap"] = true, ["Shadow Bolt"] = true }
AURAS = { player = { HELPFUL = {}, HARMFUL = {} }, target = { HELPFUL = {}, HARMFUL = {} } }
function GetTime() return 100 end
function GetSpellInfo(id) local n = SPELLS[id] or (KNOWN[id] and id) return n, nil, "icon", 0, nil, 0, 0 end
function GetSpellCooldown(n) if KNOWN[n] then return 0, 0 end end
function IsUsableSpell(n) return KNOWN[n] == true end
function UnitAura(unit, i, filter)
    local a = AURAS[unit][filter][i]
    if a then return a[1], "Rank 1", "icon", 1, nil, 30, a[2], a[3] end
end
function UnitAffectingCombat() return true end
function UnitCanAttack() return true end
function UnitIsDead() return false end
function UnitGUID() return "boss" end
function UnitHealth() return 100 end
function UnitHealthMax() return 100 end
function UnitExists() return false end
-- WeakAuras blocks these in custom code: reading one gives a function that
-- warns and returns nothing (AuraEnvironment.lua, blockedFunctions).
pcall, xpcall = function() end, function() end
aura_env = {}
"""

CHECKS = r"""
local function pick(want, why)
    local got = aura_env.pick()
    assert(got == want, why .. ": wanted " .. want .. ", got " .. tostring(got))
end
pick(47867, "no curse on the target")
AURAS.target.HARMFUL = { { "Curse of Doom", 160, "party1" } }
pick(47867, "someone else's curse is not ours")
AURAS.target.HARMFUL = { { "Curse of Doom", 160, "player" } }
AURAS.player.HELPFUL = { { "Life Tap", 110, "player" } }
pick(47809, "curse up, Life Tap buff has 10s")
AURAS.player.HELPFUL = { { "Life Tap", 101, "player" } }
pick(57946, "Life Tap buff has 1s")
AURAS.player.HELPFUL = { { "Life Tap", 103.5, "player" } }
pick(57946, "3.5s left reads as 2.5s: a second's reaction time")
print("ok: engine")
"""

with tempfile.TemporaryDirectory() as tmp:
    src = pathlib.Path(tmp) / "test.apl.json"
    src.write_text(json.dumps(APL))
    priority, _, notes = wa.from_apl(src)
assert any("item or other action" in n for n in notes), notes
data = decode(wa.encode(wa.guide("Test", "WARLOCK", priority)))
assert data["c"][0]["load"]["class"]["single"] == "WARLOCK"
init = data["c"][0]["actions"]["init"]["custom"]
r = subprocess.run(["lua", "-"], input=MOCK + init + CHECKS, capture_output=True, text=True)
assert r.returncode == 0, r.stderr
print(r.stdout.strip())

names = wa.known_names()
total = 0
for p in sorted((ADDON / "auras").glob("*.lua")):
    apl, _ = wa.to_apl(decode(wa.read_string(p.stem)), names)
    for item in apl["priorityList"]:
        wa.actions(item["action"], [], [], [])  # raises if from-apl cannot read it
    total += len(apl["priorityList"])
assert total > 1000, f"only {total} rotation lines from every guide"
print(f"ok: {total} rotation lines read back from every guide")

# sim: the exported settings become one player's RaidSimRequest, rotation swapped.
settings = {"player": {"name": "P", "rotation": {"type": "TypeAPL", "priorityList": [1]}},
            "raidBuffs": {"bloodlust": True}, "encounter": {"duration": 180}}
req = wa.sim_request(settings, {"type": "TypeAPL", "priorityList": [2]}, 10)
assert req["raid"]["parties"][0]["players"][0]["rotation"]["priorityList"] == [2]
assert req["raid"]["buffs"] == {"bloodlust": True} and req["encounter"] == {"duration": 180}
assert req["simOptions"]["iterations"] == 10
assert settings["player"]["rotation"]["priorityList"] == [1], "settings must not change"
assert wa.sim_request(settings)["raid"]["parties"][0]["players"][0]["rotation"]["priorityList"] == [1]
print("ok: sim request")

# A strict sequence: Pestilence then Unbreakable Armor, held until each is cast.
# Stoneform (another race's racial) is left out when it starts; waitUntil is dropped.
SEQ = {"type": "TypeAPL", "priorityList": [
    {"action": {"strictSequence": {"actions": [
        {"castSpell": {"spellId": {"spellId": 50842}}}, {"waitUntil": {}},
        {"castSpell": {"spellId": {"spellId": 20594}}}, {"castSpell": {"spellId": {"spellId": 51271}}}]}}},
    {"action": {"castSpell": {"spellId": {"spellId": 51425}}}},
]}

DK = r"""
local SPELLS = { [50842] = "Pestilence", [51271] = "Unbreakable Armor", [20594] = "Stoneform", [51425] = "Obliterate" }
KNOWN = { Pestilence = true, ["Unbreakable Armor"] = true, Obliterate = true }
USABLE = { Pestilence = true, ["Unbreakable Armor"] = true, Obliterate = true }
CD, GCD, T = {}, false, 100
function GetTime() return T end
function GetSpellInfo(id) return SPELLS[id] or (KNOWN[id] and id), nil, "icon", 0, nil, 0, 0 end
function GetSpellCooldown(n)
    if not KNOWN[n] then return end
    if CD[n] then return T, CD[n] end
    if GCD then return T, 1.5 end
    return 0, 0
end
function IsUsableSpell(n) return USABLE[n] == true end
function UnitAura() end
function UnitAffectingCombat() return true end
function UnitCanAttack() return true end
function UnitIsDead() return false end
pcall, xpcall = function() end, function() end
aura_env = {}
"""

DK_CHECKS = r"""
local e = aura_env
local function pick(want, wantDim, why)
    local got, dim = e.pick()
    assert(got == want and (dim == true) == wantDim,
        why .. ": wanted " .. tostring(want) .. (wantDim and " dimmed" or "") ..
        ", got " .. tostring(got) .. (dim and " dimmed" or ""))
end
CD["Unbreakable Armor"] = 60
pick(51425, false, "a step on cooldown: the sequence doesn't start")
CD["Unbreakable Armor"] = nil
pick(50842, false, "sequence starts with Pestilence")
e.cast("Obliterate")
pick(50842, false, "another spell doesn't move it on")
e.cast("Pestilence"); GCD = true; USABLE["Unbreakable Armor"] = false
pick(51271, true, "UA next, not usable yet during the GCD: dimmed")
USABLE["Unbreakable Armor"] = true
pick(51271, false, "UA usable")
e.cast("Unbreakable Armor"); GCD = false
pick(50842, false, "done: the list starts over")
e.cast("Pestilence"); USABLE["Unbreakable Armor"] = false
USABLE.Pestilence = false
pick(51425, false, "UA not usable once the GCD is over: the sequence ends")
USABLE.Obliterate = false
pick(51425, true, "nothing usable: the first line that holds, dimmed")
CD.Obliterate = 60
pick(nil, false, "a line on cooldown is not what you're waiting for")
CD.Obliterate = nil
KNOWN.Obliterate = nil
pick(nil, false, "nothing known: nothing shown")
print("ok: strict sequence and dimmed wait")
"""

with tempfile.TemporaryDirectory() as tmp:
    src = pathlib.Path(tmp) / "seq.apl.json"
    src.write_text(json.dumps(SEQ))
    priority, _, notes = wa.from_apl(src)
assert "{ { 50842, 20594, 51271 } }," in priority, priority
assert any("waitUntil" in n for n in notes), notes
data = decode(wa.encode(wa.guide("Test", "DEATHKNIGHT", priority)))
icon = data["c"][0]
assert icon["triggers"][2]["trigger"]["events"] == "UNIT_SPELLCAST_SUCCEEDED"
r = subprocess.run(["lua", "-"], input=DK + icon["actions"]["init"]["custom"] + DK_CHECKS,
                   capture_output=True, text=True)
assert r.returncode == 0, r.stderr
print(r.stdout.strip())

# Fonsas' own Lua in the sim (issue 0008): the preset keeps its cooldowns, held
# where its sequences put them, and customRotation presses everything else.
C = {"cmp": {"op": "OpLe", "lhs": {"currentTime": {}}, "rhs": {"const": {"val": "19s"}}}}
PRESET = {"type": "TypeAPL", "prepullActions": [{"action": {"castSpell": {"spellId": {"spellId": 57623}}},
                                                 "doAtValue": {"const": {"val": "-2.5s"}}}],
          "priorityList": [
    {"action": {"autocastOtherCooldowns": {}}},
    {"action": {"castSpell": {"spellId": {"spellId": 51425}}}},
    {"action": {"condition": C, "strictSequence": {"actions": [
        {"castSpell": {"spellId": {"spellId": 45529}}}, {"castSpell": {"spellId": {"spellId": 51271}}},
        {"castSpell": {"spellId": {"spellId": 51425}}}, {"castSpell": {"spellId": {"spellId": 47568}}}]}}},
    {"action": {"castSpell": {"spellId": {"spellId": 33697}}}},
    {"hide": True, "action": {"castSpell": {"spellId": {"spellId": 51271}}}},
]}
rot = wa.fonsas_rotation(PRESET)
lines = rot["priorityList"]
assert rot["prepullActions"] == PRESET["prepullActions"]
assert lines[0] == PRESET["priorityList"][0] and lines[-1] == {"action": {"customRotation": {}}}, lines
seq = lines[1]["action"]
assert [s["castSpell"]["spellId"]["spellId"] for s in seq["strictSequence"]["actions"]] == [45529, 51271]
assert seq["condition"] == {"and": {"vals": [C, wa.DISEASES]}}
assert lines[2]["action"] == {"condition": {"and": {"vals": [C, wa.DISEASES, wa.NO_RUNE_READY]}},
                              "castSpell": {"spellId": {"spellId": 47568}}}
assert lines[3] == PRESET["priorityList"][3] and len(lines) == 5, lines

with tempfile.TemporaryDirectory() as tmp:
    out = pathlib.Path(tmp) / "fonsas_frost.lua"
    wa.fonsas_lua(out)
    r = subprocess.run(["lua", "-e", f"""
local m = dofile({str(out)!r})
assert(#m.triggers == 9 and m.config.reaction == 50, "manager")
assert(m.triggers[3].custom:find("NAG_335_SpellID", 1, true), "trigger 3 patch")
assert(m.init:find("NAG_335_GlyphSocketInfo(i)", 1, true), "glyph patch")
assert(m.shims:find("function NAG_335_GlyphSocketInfo", 1, true), "shims")
assert(m.spellIDs.Obliterate == 51425, "spell IDs")
"""], capture_output=True, text=True)
assert r.returncode == 0, r.stderr
print("ok: Fonsas in the sim: rotation and manager file")

# Human pace (issue 0007, phase 2b): `wa.py pace` on a hand-made /naglog fight.
# Pestilence ends the opener; its GCD is 1.2 s at 25% spell haste. Then one press
# bound by each of the GCD (Frost Strike 6.2, 13.4), the runes (Obliterate 11.8:
# rune 3 back at 11.5, 10 s after its spend at 1.5) and the icon (Frost Strike
# 15.6), a cast with no icon, and a 2.5 s fumble.
FIGHT = [
    ("0.0 start Boss Training Dummy", 15, "BBUUfF"), ('0.1 show "PS2 3" spell_deathknight_empowerruneblade', 15, "BBUUfF"),
    ("1.5 cast Plague Strike spell_deathknight_empowerruneblade", 25, "BBuUfF"),
    ('1.5 show "OB 5" spell_deathknight_classicon', 25, "BBuUfF"),
    ("3.0 cast Obliterate spell_deathknight_classicon", 40, "BBuuff"),
    ('3.1 show "PES 4" spell_shadow_plaguecloud', 40, "BBuuff"),
    ("4.5 cast Pestilence spell_shadow_plaguecloud", 50, "bBuuff"),
    ('4.6 show "FS 5" spell_deathknight_empowerruneblade2', 50, "bBuuff"),
    ("6.2 cast Frost Strike spell_deathknight_empowerruneblade2", 18, "bBuuff"),
    ('6.3 hide "FS 5"', 18, "bBuuff"), ('8.0 show "OB 5" spell_deathknight_classicon', 30, "bBuuff"),
    ("11.8 cast Obliterate spell_deathknight_classicon", 125, "bBuuff"),
    ('11.9 hide "OB 5"', 125, "bBuuff"), ('11.9 show "FS 5" spell_deathknight_empowerruneblade2', 125, "bBuuff"),
    ("13.4 cast Frost Strike spell_deathknight_empowerruneblade2", 93, "bBuUfF"),
    ('14.0 hide "FS 5"', 93, "bBuUfF"), ('15.5 show "FS 5" spell_deathknight_empowerruneblade2', 93, "BBuUfF"),
    ("15.6 cast Frost Strike spell_deathknight_empowerruneblade2", 61, "BBuUfF"),
    ("17.5 cast Blood Strike spell_deathknight_deathstrike", 71, "bBuUfF"),
    ('19.0 show "BS2 5" spell_deathknight_deathstrike', 71, "bBuUfF"),
    ('20.0 show "ERW2 3" inv_sword_62', 71, "bBuUfF"),
    ("20.5 cast Empower Rune Weapon inv_sword_62", 96, "BBUUFF"),
    ("21.5 cast Blood Strike spell_deathknight_deathstrike", 106, "BbUUFF"),
    ("23.0 end", 106, "BbUUFF"),
]
with tempfile.TemporaryDirectory() as tmp:
    log = pathlib.Path(tmp) / "NextActionGuide.lua"
    lines = [json.dumps(f"{w} | rp {rp} runes {r} | tgt  | me ") for w, rp, r in FIGHT]
    lines.insert(0, json.dumps("probe haste shims = 13, 13, 25"))
    log.write_text("NextActionGuideLog = {\n\t[\"lines\"] = {\n"
                   + "".join(f"\t\t{l}, -- [{i + 1}]\n" for i, l in enumerate(lines)) + "\t},\n}\n")
    fights, haste = wa.naglog_fights(log)
    assert len(fights) == 1 and haste == 25, (len(fights), haste)
    presses, cds, gcds = wa.pace_fight(fights[0], haste)
    kept = [(p["t"], p["delay"], p["why"]) for p in presses if "skip" not in p]
    assert kept == [(6.2, 0.5, "gcd"), (11.8, 0.3, "runes"), (13.4, 0.1, "gcd"), (15.6, 0.1, "icon")], kept
    skips = [(p["t"], p["skip"]) for p in presses if "skip" in p]
    assert skips == [(1.5, "opener"), (3.0, "opener"), (4.5, "opener"), (17.5, "no Fonsas icon for it"),
                     (21.5, "outlier over 1.0 s")], skips
    assert [(c["spell"], c["icon"], c["gcd"]) for c in cds] == [("Empower Rune Weapon", 0.5, 3.0)], cds
    stats = wa.fight_stats(fights[0], gcds)
    assert (stats["gcd casts"], stats["obliterates"], stats["mean gap"]) == (9, 2, 2.5), stats
    assert abs(stats["rp 125+"] - 1.6) < 1e-9, stats
    out = pathlib.Path(tmp) / "pace.txt"
    import contextlib, io
    with contextlib.redirect_stdout(io.StringIO()):
        wa.pace(log, out)
    assert out.read_text().splitlines()[1:] == ["500", "300", "100", "100"], out.read_text()
print("ok: human pace measured on a hand-made /naglog")
