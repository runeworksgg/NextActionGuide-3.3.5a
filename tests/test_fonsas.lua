-- Pins Fonsas' frost rotation manager under the mocked 3.3.5a API
-- (tests/fonsas_harness.lua, issue 0007): scripted states in, the icon it
-- would show out. Every answer here is one the game showed in the owner's
-- /naglog trace for a like state. Run from the repo root: lua tests/test_fonsas.lua

local H = dofile((arg and arg[0] or ""):gsub("test_fonsas%.lua$", "") .. "fonsas_harness.lua")

local T = 1000
local s = H.new({ t = T })
local HOW = { ["Horn of Winter"] = 300 }

local function at(dt, want, why)
    s:advance(T + dt)
    assert(s.shown == want, why .. ": wanted " .. want .. ", got " .. tostring(s.shown))
end
local function cast(dt, name, runes)
    s.t = T + dt
    for _, i in ipairs(runes or {}) do s:spend(i) end
    s:cast(name)
end

-- Loads clean: the patched init and all nine triggers compile and run, and the
-- only global it reads that nothing defines is its own typo (pesDrop, a local
-- of trigger 1 read out of scope).
s:auras({}, HOW)
at(0.4, "IT", "out of combat with Horn of Winter up: open with Icy Touch")
for name in pairs(s.missing) do
    assert(name == "pesDrop", "Fonsas read an undefined global: " .. name)
end
-- The Frost Strike glyph is seen through its rune (patches/classic.lua): FS at
-- 32 RP, not 40.
assert(s.aura_env.FSRP == 32, "FSRP " .. tostring(s.aura_env.FSRP) .. ", want 32 with the glyph")

s:auras({}, {})
at(1.6, "HOW", "out of combat without the buff: Horn of Winter")
s:auras({}, HOW)
at(2.0, "IT", "buff back: Icy Touch again")

-- The pull, as both logged fights open.
cast(10, "Icy Touch", { 5 })
s.combat = true
s:auras({ ["Frost Fever"] = 15 }, HOW)
at(10.2, "PS", "Frost Fever only: Plague Strike")

cast(11.3, "Plague Strike", { 3 })
s.rp = 10
s:auras({ ["Frost Fever"] = 13.7, ["Blood Plague"] = 15 }, HOW)
at(11.6, "OB", "both diseases, an unholy and a frost rune up: Obliterate")
assert(s.aura_env.lastCastID == 49921, "trigger 3 must know Plague Strike by name (NAG_335_SpellID)")

cast(13, "Obliterate", { 4, 6 })
assert(s.aura_env.oblitCounter == 1, "trigger 3 counts Obliterates")
s.rp = 35
s:auras({ ["Frost Fever"] = 12, ["Blood Plague"] = 13.3 }, HOW)
at(13.2, "BS", "frost and unholy down, blood up, diseases long: Blood Strike")

cast(14.6, "Blood Strike", { 1 })
cast(14.6, "Blood Strike", { 2 })   -- both blood runes gone
s.rp = 100
s:auras({ ["Frost Fever"] = 10.4, ["Blood Plague"] = 11.7 }, HOW)
at(15, "FS", "every rune down, 100 RP: Frost Strike")

s.rp = 30
s:auras({ ["Frost Fever"] = 10, ["Blood Plague"] = 11.3 },
    { ["Horn of Winter"] = 300, ["Freezing Fog"] = 14 })
at(15.4, "HB", "Freezing Fog and no RP to spend: Howling Blast")

-- Frost and unholy spent again, the blood runes back as the diseases are
-- about to drop: Pestilence refreshes both.
cast(22, "Obliterate", { 3, 5 })
cast(23.6, "Obliterate", { 4, 6 })
s.t = T + 24.6
s:refresh(1)
s:refresh(2)
s:auras({ ["Frost Fever"] = 2.5, ["Blood Plague"] = 2.5 }, HOW)
at(24.8, "PES", "diseases at 2.5 s, a blood rune up: Pestilence")

print("ok: fonsas frost manager runs under the mocked 3.3.5a API, 9 decisions pinned")
