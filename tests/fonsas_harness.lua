-- Fonsas' frost brain outside WoW (issue 0007, phase 0).
--
-- Loads "Rotation manager - frost" from auras/fonsas_dk.lua exactly as
-- /nagimport hands it to WeakAuras (decoded, then patches/fonsas.lua), runs its
-- init and triggers in a WeakAuras-like sandbox over a fake 3.3.5a client, and
-- reads its decision: the last `fonsas_action` it scanned, i.e. which icon the
-- game would show.
--
--   lua tests/fonsas_harness.lua [NextActionGuide.lua] [--hit N] [--exp N]
--       [--phase S] [--reaction MS] [-v]
--
-- replays every Boss Training Dummy fight in a /naglog SavedVariables file
-- (default: the owner's share) and prints how often its decision matched the
-- icon shown in game. dofile'd, it returns the harness for tests/test_fonsas.lua.
--
-- ponytail: one file, no WA engine. Only the manager runs; the ~100 icons that
-- listen to its ScanEvents are reduced to "the last fonsas_action wins".

local H = {}
local ROOT = (debug.getinfo(1, "S").source:match("^@(.*)[/\\]") or ".") .. "/.."
H.ROOT = ROOT

-- your client's WTF/Account/<ACCOUNT>/SavedVariables/NextActionGuide.lua, or pass it as an argument
H.LOG = os.getenv("NAGLOG") or ""

-- The owner's character from /nagprobe (2026-11-21). Fonsas reads talent
-- (3,5) in init, (3,2) and (3,25) in trigger 5, glyph slot 4 for Frost Strike
-- and the T9 set via IsEquippedItem; the rest is here so a mock can't drift.
H.TALENTS = "1:1:1:2 1:1:2:3 1:1:3:0 1:2:1:5 1:2:2:0 1:2:3:0 1:3:1:0 1:3:2:5 1:3:3:0 1:4:1:0 1:4:3:0 1:4:4:0 1:5:1:0 1:5:3:0 1:5:4:0 1:6:2:0 1:6:3:0 1:7:1:0 1:7:2:0 1:7:3:0 1:8:1:0 1:8:2:0 1:8:3:0 1:9:1:0 1:9:2:0 1:9:3:0 1:10:2:0 1:11:2:0 2:1:1:3 2:1:2:2 2:1:3:0 2:2:2:0 2:2:3:5 2:2:4:3 2:3:1:5 2:3:2:0 2:3:3:3 2:4:2:5 2:4:3:2 2:4:4:2 2:5:2:0 2:5:3:3 2:5:4:0 2:6:1:1 2:6:2:2 2:6:3:3 2:7:1:0 2:7:2:0 2:7:3:0 2:8:1:3 2:8:2:3 2:8:3:1 2:9:1:0 2:9:2:1 2:9:3:3 2:10:2:5 2:11:2:1 3:1:1:0 3:1:2:0 3:1:3:0 3:2:1:0 3:2:2:0 3:2:3:0 3:2:4:0 3:3:1:0 3:3:2:0 3:3:3:0 3:4:2:0 3:4:3:0 3:4:4:0 3:5:1:0 3:5:2:0 3:5:3:0 3:6:1:0 3:6:2:0 3:6:3:0 3:6:4:0 3:7:1:0 3:7:2:0 3:7:3:0 3:7:4:0 3:8:2:0 3:8:3:0 3:9:1:0 3:9:2:0 3:9:3:0 3:10:2:0 3:11:2:0"
H.GLYPHS = "1:58647 2:59309 2:58640 1:58671 2:60200 1:63334"
H.GEAR = "41386 44664 40557 40403 40550 40733 40552 40278 40556 40591 40074 40075 42987 40256 48663 40189 40207"

-- --- the patched aura ---------------------------------------------------------

-- add_guide.decode is the offline twin of Import.lua's decode; this prints its
-- table as a Lua literal so the patch runs on the same shape it gets in game.
local PY = [[
import sys
sys.path.insert(0, "tools")
from add_guide import decode
from wa import read_string
def esc(s):
    return "".join(c if 32 <= ord(c) < 127 and c not in "\\\"" else "".join("\\%03d" % b for b in c.encode()) for c in s)
def lua(o):
    if o is None: return "nil"
    if o is True: return "true"
    if o is False: return "false"
    if isinstance(o, (int, float)): return repr(o)
    if isinstance(o, str): return "\"" + esc(o) + "\""
    if isinstance(o, list): return "{" + ",".join(lua(v) for v in o) + "}"
    return "{" + ",".join("[" + lua(k) + "]=" + lua(v) for k, v in o.items()) + "}"
sys.stdout.write("return {" + ",".join("[" + lua(k) + "]=" + lua(decode(read_string(k))) for k in sys.argv[1:]) + "}")
]]

-- guide key -> decoded export, for every key given, in one python run
function H.decode(...)
    local py = os.tmpname()
    assert(io.open(py, "w")):write(PY):close()
    local keys = {}
    for i, k in ipairs({ ... }) do keys[i] = ("%q"):format(k) end
    local p = io.popen(("cd %q && python3 %q %s"):format(ROOT, py, table.concat(keys, " ")))
    local src = p:read("a")
    p:close()
    os.remove(py)
    return assert(load(src, "=decode", "t", {}))()
end

local manager
function H.manager()
    if manager then return manager end
    local data = H.decode("fonsas_dk").fonsas_dk
    dofile(ROOT .. "/NextActionGuide/patches/fonsas.lua")
    data = NAG_ImportPatch.apply(data)
    for _, a in ipairs(data.c) do
        if a.id == "Rotation manager - frost" then manager = a end
    end
    return assert(manager, "no frost rotation manager in the export")
end

-- --- the fake client -----------------------------------------------------------

local Sim = {}
Sim.__index = Sim

-- Spellbook IDs at 80, what NAG_335_SpellID answers for a cast (Shims.lua).
H.SPELL_ID = {
    ["Obliterate"] = 51425, ["Frost Strike"] = 55268, ["Howling Blast"] = 51411,
    ["Icy Touch"] = 49909, ["Plague Strike"] = 49921, ["Blood Strike"] = 49930,
    ["Pestilence"] = 50842, ["Horn of Winter"] = 57623, ["Raise Dead"] = 46584,
    ["Unbreakable Armor"] = 51271, ["Blood Tap"] = 45529, ["Empower Rune Weapon"] = 47568,
    ["Army of the Dead"] = 42650, ["Death and Decay"] = 49938, ["Blood Fury"] = 33697,
}
-- Own cooldowns of the spells Fonsas asks GetSpellCooldown about.
local COOLDOWN = { [51271] = 60, [45529] = 60, [47568] = 300, [46584] = 180, [57623] = 20, [57330] = 20 }
-- 57330 is HoW rank 1, which init asks about; the book casts rank 2.
local ALIAS = { [57330] = 57623 }
local OFF_GCD = { [51271] = true, [45529] = true, [47568] = true, [33697] = true }
local AURA_ID = { ["Frost Fever"] = 55095, ["Blood Plague"] = 55078, ["Killing Machine"] = 51124,
    ["Freezing Fog"] = 59052, ["Unbreakable Armor"] = 51271, ["Blood Tap"] = 45529,
    ["Horn of Winter"] = 57623 }

function H.new(o)
    o = o or {}
    local s = setmetatable({
        t = o.t or 1000, rp = 0, combat = false,
        hit = o.hit or 8, exp = o.exp or 26,   -- unknown: see the issue's phase 0 report
        runes = {}, tgt = {}, me = {}, cds = {}, gcd = { 0, 0 },
        shown = nil, signals = {}, changes = {},
        calls = {}, events = {}, missing = {}, gcdDuration = 1.5,
    }, Sim)
    for i = 1, 6 do s.runes[i] = { type = ({ 1, 1, 2, 2, 3, 3 })[i], free = true, start = 0, dur = 0 } end
    s:load(o.manager or H.manager(), o)
    return s
end

local function split(str, pat)
    local out = {}
    for x in (str or ""):gmatch(pat) do out[#out + 1] = x end
    return out
end

-- The 3.3.5a API surface, as the backport's sandbox sees it through _G.
function Sim:api(o)
    local s = self
    local talents, glyphs, gear = {}, {}, {}
    for _, e in ipairs(split(o.talents or H.TALENTS, "%S+")) do
        local tab, tier, col, rank = e:match("(%d+):(%d+):(%d+):(%d+)")
        tab = tonumber(tab)
        talents[tab] = talents[tab] or {}
        table.insert(talents[tab], { tonumber(tier), tonumber(col), tonumber(rank) })
    end
    for i, e in ipairs(split(o.glyphs or H.GLYPHS, "%S+")) do
        local kind, spell = e:match("(%d+):(%d+)")
        glyphs[i] = { tonumber(kind), tonumber(spell) }
    end
    for _, id in ipairs(split(o.gear or H.GEAR, "%d+")) do gear[tonumber(id)] = true end

    local function aura(list, i)
        local n = 0
        for _, a in ipairs(list) do
            if a.exp == 0 or a.exp > s.t then
                n = n + 1
                if n == i then
                    -- 3.3.5a: rank in slot 2, spellId in slot 11
                    return a.name, "", "icon", 1, nil, a.dur or 0, a.exp, "player",
                        nil, nil, AURA_ID[a.name] or 0
                end
            end
        end
    end
    local W = {
        GetTime = function() return s.t end,
        UnitPower = function() return s.rp end,
        UnitAffectingCombat = function() return s.combat end,
        UnitCanAttack = function(_, unit) return unit == "target" end,
        UnitExists = function(unit) return unit == "target" end,
        UnitGUID = function(unit) return unit == "target" and "0xF1300079AA001344" or nil end,
        -- a dummy at full health: never sampled, so time-to-die stays 8888
        UnitHealth = function() return 100000008 end,
        UnitHealthMax = function() return 100000008 end,
        UnitAura = function(unit, i, filter)
            if unit == "target" and filter:find("HARMFUL") then return aura(s.tgt, i) end
            if unit == "player" and filter:find("HELPFUL") then return aura(s.me, i) end
        end,
        GetRuneType = function(i) return s.runes[i] and s.runes[i].type end,
        GetRuneCooldown = function(i)
            local r = s.runes[i]
            if r then return r.start, r.dur, r.free end
        end,
        GetSpellCooldown = function(id)
            local cd = s.cds[ALIAS[id] or id]
            local gcdLeft = s.gcd[1] + s.gcd[2] - s.t
            if id == 61304 then
                if gcdLeft > 0 then return s.gcd[1], s.gcd[2], 1 end
                return 0, 0, 1
            end
            if cd and cd[1] + cd[2] > s.t and cd[1] + cd[2] - s.t >= gcdLeft then return cd[1], cd[2], 1 end
            if gcdLeft > 0 and not OFF_GCD[id] then return s.gcd[1], s.gcd[2], 1 end
            return 0, 0, 1
        end,
        GetTalentInfo = function(tab, i)
            local e = talents[tab] and talents[tab][i]
            if e then return "talent " .. tab .. "/" .. i, "icon", e[1], e[2], e[3], 5 end
        end,
        -- 3.3.5a: enabled, glyphType, glyphSpellID, rune texture. Fonsas
        -- compares slot 4 with Rune-12's FileDataID (Glyph of Frost Strike,
        -- 58647); patches/classic.lua converts. ponytail: other glyphs get
        -- Rune-1, which no guide asks for.
        GetGlyphSocketInfo = function(i)
            local g = glyphs[i]
            if g then return true, g[1], g[2], "Interface\\Spellbook\\UI-Glyph-Rune-"
                .. (g[2] == 58647 and 12 or 1) end
        end,
        IsEquippedItem = function(id) return gear[id] == true end,
        GetCombatRatingBonus = function() return s.hit end,
        GetHitModifier = function() return 0 end,     -- Shims.lua: 3.3.5a lacks it
        GetExpertise = function() return s.exp end,
        CR_HIT_MELEE = 6,
        -- Shims.lua: the trigger-3 patch asks this for the spell ID of a cast
        NAG_335_SpellID = function(name) return H.SPELL_ID[name] or 0 end,
        NAG_335_Talent = function() return nil, nil, nil, nil, 0, 0 end,
    }
    local api = {}
    for name, f in pairs(W) do
        if type(f) == "function" then
            api[name] = function(...)
                s.calls[name] = (s.calls[name] or 0) + 1
                return f(...)
            end
        else
            api[name] = f
        end
    end
    local function wa(name, f)
        return function(...)
            s.calls["WeakAuras." .. name] = (s.calls["WeakAuras." .. name] or 0) + 1
            return f(...)
        end
    end
    api.WeakAuras = {
        ScanEvents = wa("ScanEvents", function(event, ...) s:scan(event, ...) end),
        WatchGCD = wa("WatchGCD", function() end),
        CalculatedGcdDuration = wa("CalculatedGcdDuration", function() return s.gcdDuration end),
        CheckRange = wa("CheckRange", function() return false end),
        IsClassicEra = wa("IsClassicEra", function() return true end),   -- Shims.lua
    }
    -- The shims patches/classic.lua defines, resolving against this client.
    local shims = setmetatable({}, { __index = function(_, k) return api[k] or _G[k] end })
    assert(loadfile(ROOT .. "/NextActionGuide/patches/classic.lua", "t", shims))()
    api.NAG_335_GlyphSocketInfo = shims.NAG_335_GlyphSocketInfo
    -- What WA's sandbox would hand over from _G: the Lua library, nothing else.
    return setmetatable(api, { __index = function(_, k)
        local v = _G[k]
        if v == nil or (type(v) ~= "table" and type(v) ~= "function") then
            s.missing[k] = (s.missing[k] or 0) + 1
            return nil
        end
        return v
    end })
end

-- WA compiles init as a chunk and each custom trigger as "return " .. code,
-- both under one environment whose aura_env is the aura's own.
function Sim:load(m, o)
    local env = setmetatable({}, { __index = self:api(o) })
    self.aura_env = { id = m.id, config = {}, region = {} }
    for k, v in pairs(m.config or {}) do self.aura_env.config[k] = v end
    for k, v in pairs(o.config or {}) do self.aura_env.config[k] = v end
    env.aura_env = self.aura_env
    self.env = env
    self.triggers = {}
    for i = 1, 9 do
        local t = m.triggers[i].trigger
        local fn = assert(load("return " .. t.custom, "=trigger " .. i, "t", env))()
        local listen = {}
        for _, e in ipairs(split(t.events, "[^,%s]+")) do
            local name, unit = e:match("^([%w_]+):?(%w*)$")
            listen[name] = unit ~= "" and unit or true
        end
        self.triggers[i] = { fn = fn, listen = listen }
    end
    assert(load(m.actions.init.custom, "=init", "t", env))()
end

function Sim:fire(event, ...)
    self.events[event] = (self.events[event] or 0) + 1
    for _, trig in ipairs(self.triggers) do
        local unit = trig.listen[event]
        if unit and (unit == true or unit == ...) then trig.fn(event, ...) end
    end
end

function Sim:scan(event, ...)
    self.signals[event] = table.pack(...)
    if event == "fonsas_action" then
        local action = ...
        if action ~= self.shown then
            self.changes[#self.changes + 1] = { t = self.t, action = action }
        end
        self.shown = action
    end
    self:fire(event, ...)
end

-- The throttler is a separate aura: a 0.2 s ticker scanning WA_FONSAS_THROTTLER.
function Sim:tick()
    self:scan("WA_FONSAS_THROTTLER")
    if self.onTick then self.onTick(self) end
end

function Sim:advance(to, period, phase)
    period, phase = period or 0.2, phase or 0
    self.nextTick = self.nextTick or (self.t + phase)
    while self.nextTick <= to + 1e-9 do
        self.t = self.nextTick
        self:tick()
        self.nextTick = self.nextTick + period
    end
    self.t = to
end

-- RUNE_POWER_UPDATE is (rune, usable). `when` is what GetRuneCooldown
-- promises at the moment of the spend; Fonsas reads it only then.
function Sim:spend(i, when)
    local r = self.runes[i]
    r.free, r.dur = false, 10
    r.start = (when or self.t + 10) - 10
    self:fire("RUNE_POWER_UPDATE", i, false)
end

function Sim:refresh(i)
    local r = self.runes[i]
    r.free, r.start, r.dur = true, 0, 0
    self:fire("RUNE_POWER_UPDATE", i, true)
end

function Sim:cast(name)
    local id = H.SPELL_ID[name]
    if id and not OFF_GCD[id] then self.gcd = { self.t, self.gcdDuration } end
    if id and COOLDOWN[id] then self.cds[id] = { self.t, COOLDOWN[id] } end
    -- 3.3.5a payload: (unit, spellName, rank, lineID)
    self:fire("UNIT_SPELLCAST_SUCCEEDED", "player", name, "", 0)
end

-- tgt/me as {name = seconds left}; HoW is long, so /naglog never logs it.
function Sim:auras(tgt, me)
    self.tgt, self.me = {}, {}
    for name, left in pairs(tgt or {}) do
        self.tgt[#self.tgt + 1] = { name = name, exp = self.t + left, dur = 15 }
    end
    for name, left in pairs(me or {}) do
        self.me[#self.me + 1] = { name = name, exp = left == 0 and 0 or self.t + left, dur = 30 }
    end
end

H.Sim = Sim

-- --- the /naglog trace ---------------------------------------------------------

local LETTER = { B = 1, U = 2, F = 3, D = 4 }

-- Which icon of the export means which nextAction (trigger 4's ScanEvents).
H.ICON = { ["OB 5"] = "OB", ["FS 5"] = "FS", ["HB 5"] = "HB", ["PES 4"] = "PES",
    ["BS2 5"] = "BS", ["PS2 3"] = "PS", ["IT2 5"] = "IT", ["HOW 5"] = "HOW",
    ["RD 6"] = "RD" }

local function auraList(s)
    local out = {}
    for _, e in ipairs(split(s, "[^,]+")) do
        local name, left = e:match("^%s*(.-)%s+(%-?[%d.]+)%s*$")
        if name then out[name] = tonumber(left) end
    end
    return out
end

function H.parseLine(l)
    local t, what, rp, runes, tgt, me =
        l:match("^(%-?[%d.]+) (.-) | rp (%d+) runes (%S+) | tgt (.-) | me (.*)$")
    if not t then return nil end
    local e = { t = tonumber(t), what = what, rp = tonumber(rp), runes = runes,
        tgt = auraList(tgt), me = auraList(me), raw = l }
    e.kind, e.rest = what:match("^(%a+)%s*(.*)$")
    if e.kind == "cast" then e.spell = e.rest:match("^(.-) %S+$") end
    if e.kind == "show" or e.kind == "hide" or e.kind == "tex" then e.icon = e.rest:match('^"(.-)"') end
    return e
end

-- Every fight against the dummy, plus the probes logged after it.
function H.parseLog(path)
    local env = {}
    assert(loadfile(path, "t", env))()
    local fights, cur = {}, nil
    for _, l in ipairs(env.NextActionGuideLog.lines) do
        local e = H.parseLine(l)
        if e and e.kind == "start" and e.rest:find("Training Dummy") then
            cur = { lines = { e }, probes = {} }
            fights[#fights + 1] = cur
        elseif e and cur and not cur.done then
            cur.lines[#cur.lines + 1] = e
            if e.kind == "end" then cur.done = true end
        elseif not e and cur then
            local k, v = l:match("^probe (.-) = (.*)$")
            if k then cur.probes[k] = v end
        end
    end
    return fights
end

-- Pass 1: when each rune was spent and came back. /naglog has only ready or
-- not per line, so a spend is pinned to the line where a rune goes lower case
-- (a cast line: UNIT_SPELLCAST_SUCCEEDED) and a return is assumed 10 s later
-- unless a line says otherwise. Returns timed rune events and how far the
-- 10 s model had to bend.
function H.runeEvents(fight)
    local ev, free, readyAt, spentEv = {}, {}, {}, {}
    local notes = { early = {}, late = 0, respend = 0 }
    local first = fight.lines[1]
    for i = 1, 6 do
        free[i] = true
        if first.runes:sub(i, i):match("%l") then
            -- spent by the pull (Icy Touch), just before combat started
            local e = { t = -0.05, rune = i, free = false, when = 9.95 }
            ev[#ev + 1], spentEv[i], free[i], readyAt[i] = e, e, false, 9.95
        end
    end
    local casts = {}
    for _, l in ipairs(fight.lines) do
        if l.kind == "cast" then casts[#casts + 1] = l end
    end
    local function castNear(t, names)
        for _, c in ipairs(casts) do
            if c.t <= t + 1e-6 and c.t >= t - 0.25 and names[c.spell] then return c end
        end
    end
    local function ready(i, t, reason)
        ev[#ev + 1] = { t = t, rune = i, free = true, reason = reason }
        free[i] = true
        -- what GetRuneCooldown said at the spend: the real return, unless a
        -- spell cut the recharge short
        if spentEv[i] and reason ~= "BT/ERW" then spentEv[i].when = t end
    end
    local function spend(i, t)
        local e = { t = t, rune = i, free = false, when = t + 10 }
        ev[#ev + 1], spentEv[i], free[i], readyAt[i] = e, e, false, t + 10
    end
    for _, l in ipairs(fight.lines) do
        for i = 1, 6 do
            local up = l.runes:sub(i, i):match("%u") ~= nil
            if not free[i] and readyAt[i] <= l.t + 1e-6 then
                if up then
                    ready(i, readyAt[i], "natural")
                elseif l.kind == "cast" then
                    ready(i, readyAt[i], "natural")
                    spend(i, l.t)
                    notes.respend = notes.respend + 1
                else
                    -- still down after 10 s: came back later than modelled
                    readyAt[i] = l.t + 0.05
                    notes.late = notes.late + 1
                end
            elseif not free[i] and up then
                local cause = castNear(l.t, { ["Blood Tap"] = true, ["Empower Rune Weapon"] = true })
                local why = cause and "BT/ERW" or "early"
                if not cause then notes.early[#notes.early + 1] = ("rune %d at %.1f, %.1f s early"):format(i, l.t, readyAt[i] - l.t) end
                ready(i, l.t, why)
            elseif free[i] and not up then
                spend(i, l.t)
            end
        end
    end
    for i = 1, 6 do
        if not free[i] and readyAt[i] < fight.lines[#fight.lines].t then ready(i, readyAt[i], "natural") end
    end
    return ev, notes
end

-- Pass 2: replay one fight through a fresh manager. Returns the game's and the
-- harness' decision timelines and the per-line comparison.
function H.replay(fight, o)
    o = o or {}
    local T0 = 1000
    local s = H.new({ t = T0 - 30, hit = o.hit, exp = o.exp, talents = fight.probes.talents,
        glyphs = fight.probes.glyphs, config = o.config })
    s.onTick = o.onTick
    local first = fight.lines[1]
    local HOW_LEFT = 300   -- glyphed HoW from before the pull, never logged (> 30 s)
    s.rp = first.rp
    s:auras({}, { ["Horn of Winter"] = HOW_LEFT })
    s:fire("PLAYER_TARGET_CHANGED")
    s:advance(T0 - 0.05, o.period, o.phase)

    local runeEv, notes = H.runeEvents(fight)
    local q = {}
    for n, e in ipairs(runeEv) do q[#q + 1] = { t = e.t, order = 2, rune = e, k = n } end
    for k, l in ipairs(fight.lines) do
        q[#q + 1] = { t = l.t, order = 1, line = l, k = k }
        if l.kind == "cast" then q[#q + 1] = { t = l.t, order = 3, cast = l.spell, k = k } end
    end
    -- the pull: Icy Touch landed and started combat
    q[#q + 1] = { t = -0.05, order = 3, cast = "Icy Touch", k = 0 }
    q[#q + 1] = { t = -0.05, order = 1, line = first, k = 0, pre = true }
    table.sort(q, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        if a.order ~= b.order then return a.order < b.order end
        return a.k < b.k
    end)

    local game, shownAt, rows = {}, {}, {}
    local endT = fight.lines[#fight.lines].t
    local function gameNow()
        local best, bestT = "none", -1
        for icon, at in pairs(shownAt) do
            if at > bestT then best, bestT = H.ICON[icon], at end
        end
        return best
    end
    local seq = 0
    for _, e in ipairs(q) do
        -- a tick at the very instant of a line sees that line: the poll that
        -- logged it ran up to 0.05 s after the change
        s:advance(T0 + e.t - 1e-6, o.period, o.phase)
        s.t = T0 + e.t
        if e.line then
            local l = e.line
            s.rp = l.rp
            s.combat = not e.pre and l.kind ~= "end"
            local me = {}
            for k, v in pairs(l.me) do me[k] = v end
            me["Horn of Winter"] = HOW_LEFT + T0 - s.t
            s:auras(l.tgt, me)
            for i = 1, 6 do s.runes[i].type = LETTER[l.runes:sub(i, i):upper()] end
            if not e.pre then
                seq = seq + 1
                if l.icon and H.ICON[l.icon] then
                    if l.kind == "hide" then shownAt[l.icon] = nil else shownAt[l.icon] = seq end
                end
                rows[#rows + 1] = { t = l.t, line = l, game = gameNow(), k = e.k }
            end
        elseif e.rune then
            if e.rune.free then s:refresh(e.rune.rune) else s:spend(e.rune.rune, T0 + e.rune.when) end
        elseif e.cast then
            s:cast(e.cast)
        end
        if e.line and not e.pre then rows[#rows].harness = s.shown end
    end
    -- Lines logged at one instant are one poll: a hide and the show that
    -- replaces it are a single icon change, judged after the last of them.
    local byT = {}
    for _, r in ipairs(rows) do byT[r.t] = r end
    game = {}
    for _, r in ipairs(rows) do
        r.game, r.harness = byT[r.t].game, byT[r.t].harness
        if #game == 0 or game[#game].action ~= r.game then game[#game + 1] = { t = r.t, action = r.game } end
    end

    local mine = {}
    for _, c in ipairs(s.changes) do mine[#mine + 1] = { t = c.t - T0, action = c.action } end
    return { rows = rows, game = game, harness = mine, notes = notes, sim = s, endT = endT }
end

local function at(timeline, t)
    local a = "none"
    for _, c in ipairs(timeline) do
        if c.t <= t + 1e-9 then a = c.action else break end
    end
    return a
end

-- Fraction of combat time the two showed the same action, and how many of the
-- game's icon changes the harness made within `slack` seconds.
function H.score(r, slack)
    slack = slack or 0.3
    local same, total = 0, 0
    for t = 0, r.endT, 0.05 do
        total = total + 1
        if at(r.game, t) == at(r.harness, t) then same = same + 1 end
    end
    local hit, changes, misses = 0, 0, {}
    for k, c in ipairs(r.game) do
        if k > 1 or c.action ~= "none" then
            changes = changes + 1
            local ok = false
            for t = c.t - slack, c.t + slack + 1e-9, 0.05 do
                if at(r.harness, t) == c.action then ok = true end
            end
            if ok then hit = hit + 1 else misses[#misses + 1] = c end
        end
    end
    local rowsOk = 0
    for _, row in ipairs(r.rows) do
        if row.game == row.harness then rowsOk = rowsOk + 1 end
    end
    return { time = same / total, changes = changes, changesOk = hit, misses = misses,
        rows = #r.rows, rowsOk = rowsOk }
end

local function main(args)
    local path, o, verbose = H.LOG, {}, false
    local k = 1
    while args[k] do
        local a = args[k]
        if a == "--hit" then o.hit = tonumber(args[k + 1]); k = k + 1
        elseif a == "--exp" then o.exp = tonumber(args[k + 1]); k = k + 1
        elseif a == "--phase" then o.phase = tonumber(args[k + 1]); k = k + 1
        elseif a == "--reaction" then o.config = { reaction = tonumber(args[k + 1]) }; k = k + 1
        elseif a == "-v" then verbose = true
        else path = a end
        k = k + 1
    end
    if not io.open(path) then
        -- a skip, not a failure: `lua tests/*.lua` runs this file too
        print("skip: no /naglog file at " .. path .. " (share not mounted?)")
        return
    end
    local fights = H.parseLog(path)
    local all = { time = 0, changes = 0, changesOk = 0, rows = 0, rowsOk = 0 }
    for n, fight in ipairs(fights) do
        local r = H.replay(fight, o)
        local sc = H.score(r)
        print(("fight %d (%.1f s): same icon %.0f%% of the time, %d/%d of the game's icon changes within 0.3 s, %d/%d log lines")
            :format(n, r.endT, sc.time * 100, sc.changesOk, sc.changes, sc.rowsOk, sc.rows))
        print(("  rune model: %d late, %d respent between lines, %d early: %s")
            :format(r.notes.late, r.notes.respend, #r.notes.early, table.concat(r.notes.early, "; ")))
        for _, m in ipairs(sc.misses) do
            print(("  miss %.1f game %s, harness %s"):format(m.t, m.action, at(r.harness, m.t)))
        end
        if verbose then
            print("  game:    " .. table.concat((function()
                local o2 = {}; for _, c in ipairs(r.game) do o2[#o2 + 1] = ("%.1f %s"):format(c.t, c.action) end; return o2 end)(), ", "))
            print("  harness: " .. table.concat((function()
                local o2 = {}; for _, c in ipairs(r.harness) do o2[#o2 + 1] = ("%.2f %s"):format(c.t, c.action) end; return o2 end)(), ", "))
        end
        all.time = all.time + sc.time * r.endT
        all.rows, all.rowsOk = all.rows + sc.rows, all.rowsOk + sc.rowsOk
        all.changes, all.changesOk = all.changes + sc.changes, all.changesOk + sc.changesOk
        all.dur = (all.dur or 0) + r.endT
        if n == #fights then
            local names = {}
            for name, c in pairs(r.sim.calls) do names[#names + 1] = ("%s %d"):format(name, c) end
            table.sort(names)
            print("API calls (last fight): " .. table.concat(names, ", "))
            local ev = {}
            for name, c in pairs(r.sim.events) do if not name:match("^fonsas_") then ev[#ev + 1] = ("%s %d"):format(name, c) end end
            table.sort(ev)
            print("events fired: " .. table.concat(ev, ", "))
            local miss = {}
            for name in pairs(r.sim.missing) do miss[#miss + 1] = name end
            table.sort(miss)
            print("globals read but undefined: " .. table.concat(miss, ", "))
        end
    end
    print(("total: same icon %.0f%% of %.1f s, %d/%d icon changes, %d/%d log lines")
        :format(all.time / all.dur * 100, all.dur, all.changesOk, all.changes, all.rowsOk, all.rows))
end

if arg and arg[0] and arg[0]:match("fonsas_harness%.lua$") then main(arg) end
return H
