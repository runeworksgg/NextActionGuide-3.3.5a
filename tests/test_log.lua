-- Self-check for /naglog and /nagprobe. Run from repo root: lua tests/test_log.lua
local now, frame = 100, nil
GetTime = function() return now end
CreateFrame = function()
    frame = {scripts = {}, SetScript = function(self, k, f) self.scripts[k] = f end,
             RegisterEvent = function() end}
    return frame
end
SlashCmdList = {}
print = function() end
UnitPower = function() return 45 end
UnitClass = function() return "Death Knight", "DEATHKNIGHT" end
UnitName = function() return "Dummy" end
GetRuneType = function(i) return ({1, 1, 2, 2, 3, 4})[i] end
GetRuneCooldown = function(i) return 0, 10, i % 2 == 1 end
UnitDebuff = function(_, i)
    if i == 1 then return "Frost Fever", nil, nil, 0, nil, 15, 108.2, "player" end
    if i == 2 then return "Sunder Armor", nil, nil, 5, nil, 30, 120, "party1" end
end
UnitBuff = function(_, i)
    if i == 1 then return "Killing Machine", nil, nil, 1, nil, 30, 109.5 end
    if i == 2 then return "Horn of Winter", nil, nil, 1, nil, 120, 200 end
end
GetSpellInfo = function(n) return n, nil, "Interface\\Icons\\Spell_DeathKnight_ClassIcon" end

local shown, texture = false, "Interface\\Icons\\Spell_Frost_ArcticWinds"
WeakAurasSaved = {displays = {guide = {regionType = "icon"}, group = {regionType = "group"}}}
WeakAuras = {GetRegion = function(id)
    return id == "guide" and {IsVisible = function() return shown end,
                              icon = {GetTexture = function() return texture end}}
end}

dofile("NextActionGuide/Log.lua")
local event, update = frame.scripts.OnEvent, frame.scripts.OnUpdate
local function tick() update(frame, 0.05) end

-- the line format, pinned
assert(NAG_LogFormat(12.44, "cast Obliterate x", {power = 60, runes = "BbUuFd",
    tgt = {{"Frost Fever", 8.2}}, me = {}})
    == "12.4 cast Obliterate x | rp 60 runes BbUuFd | tgt Frost Fever 8.2 | me ")

-- off by default: a fight logs nothing
event(frame, "ADDON_LOADED", "NextActionGuide")
event(frame, "PLAYER_REGEN_DISABLED")
shown = true; tick()
event(frame, "PLAYER_REGEN_ENABLED")
assert(#NextActionGuideLog.lines == 0)

-- on: start, show, texture change, cast, hide, end
SlashCmdList.NAGLOG("on")
shown = false
event(frame, "PLAYER_REGEN_DISABLED")
tick()                                       -- hidden from the start: no line
now = 101; shown = true; tick()
now = 102; texture = "Interface\\Icons\\Spell_Shadow_DeathAndDecay"; tick()
tick()                                       -- unchanged: no line
event(frame, "UNIT_SPELLCAST_SUCCEEDED", "player", "Obliterate")
event(frame, "UNIT_SPELLCAST_SUCCEEDED", "pet", "Claw")
now = 103; shown = false; tick()
event(frame, "PLAYER_REGEN_ENABLED")
event(frame, "UNIT_SPELLCAST_SUCCEEDED", "player", "Obliterate")  -- out of combat
local l = NextActionGuideLog.lines
local state = " | rp 45 runes BbUuFd | tgt Frost Fever 8.2 | me Killing Machine 9.5"
local want = {
    "0.0 start Dummy",
    '1.0 show "guide" spell_frost_arcticwinds',
    '2.0 tex "guide" spell_shadow_deathanddecay',
    "2.0 cast Obliterate spell_deathknight_classicon",
    '3.0 hide "guide"',
    "3.0 end",
}
assert(#l == #want, #l .. " lines")
for i, w in ipairs(want) do
    assert(l[i]:sub(1, #w) == w and l[i]:find("| rp ", 1, true), l[i])
end
assert(l[1] == "0.0 start Dummy" .. state, l[1])

-- clear, and the cap keeps the newest lines
SlashCmdList.NAGLOG("clear")
assert(#NextActionGuideLog.lines == 0)
for i = 1, 20001 do NAG_LogAppend(tostring(i)) end
assert(#NextActionGuideLog.lines == 18000 and NextActionGuideLog.lines[18000] == "20001")

-- probes: a failing one logs its error and the rest still run, on or off
SlashCmdList.NAGLOG("off"); SlashCmdList.NAGLOG("clear")
NAG_Probes = {{"a", function() return 1, nil, "x" end},
              {"b", function() error("boom", 0) end},
              {"c", function() return true end}}
SlashCmdList.NAGPROBE()
l = NextActionGuideLog.lines
assert(l[1] == "probe a = 1, nil, x" and l[2] == "probe b = error: boom"
    and l[3] == "probe c = true", table.concat(l, "\n"))

-- the shipped probe list loads
NAG_Probes = nil
dofile("NextActionGuide/Probe.lua")
assert(#NAG_Probes > 0)
local probes = {}
for _, p in ipairs(NAG_Probes) do probes[p[1]] = p[2] end
GetInventoryItemLink = function(_, slot)
    if slot == 1 then return "|cffa335ee|Hitem:45402:3820:3627:0:0:0:0:0:80|h[Helm]|h|r" end
end
GetItemGem = function(link, n)
    if n == 1 then return "Gem", "|Hitem:41398:0:0:0:0:0:0:0:80|h[Gem]|h" end
end
local g = probes.gear()
assert(g:match("^45402:3820:41398,0,0 0 "), g)
io.write("ok: naglog and nagprobe\n")
