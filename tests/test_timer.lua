-- Self-check for the C_Timer shim. Run from repo root: lua tests/test_timer.lua
unpack = unpack or table.unpack
local now, onupdate, onevent = 0, nil, {}
GetTime = function() return now end
CreateFrame = function()
    return {
        -- the diagnostics frames also SetScript, so match on the handler name
        SetScript = function(_, script, f)
            if script == "OnUpdate" then onupdate = f end
            if script == "OnEvent" then onevent[#onevent + 1] = f end
        end,
        RegisterEvent = function() end,
    }
end
geterrorhandler = function() return function(e) error(e, 0) end end
WeakAuras = {}

-- Enough of a texture for the fileID hook to install itself against.
local painted
local texture = setmetatable({}, {__index = {
    SetTexture = function(_, arg) painted = arg end,
}})
UIParent = { CreateTexture = function() return texture end }
SlashCmdList = {}
-- One spell tab, two slots. Death and Decay is the one unholy's rotation stalls
-- on; Blood Tap stands in for a spell whose rank string is empty.
local book = {
    { name = "Death and Decay", rank = "Rank 4", id = 49938 },
    { name = "Blood Tap", rank = "", id = 45529 },
}
-- Tab 3 in the order this client reports, which is not the order NAG assumes:
-- it asks index 25 for Ghoul Frenzy and would get Crypt Fever.
local talents = {
    { "Improved Unholy Presence", 0, 2 },
    { "Ghoul Frenzy", 1, 1 },
    { "Crypt Fever", 3, 3 },
    { "Bone Shield", 1, 1 },
}
GetNumTalentTabs = function() return 3 end
GetNumTalents = function(tab) return tab == 3 and #talents or 0 end
GetTalentInfo = function(tab, n)
    local t = tab == 3 and talents[n]
    if t then return t[1], nil, nil, nil, t[2], t[3] end
end

GetNumSpellTabs = function() return 1 end
GetSpellTabInfo = function() return "Death Knight", nil, 0, #book end
GetSpellLink = function(slot)
    local e = book[slot]
    return e and ("|cff71d5ff|Hspell:%d|h[%s]|h|r"):format(e.id, e.name)
end
GetSpellInfo = function(id, bookType)
    if bookType == "spell" then
        local e = book[id]
        if e then return e.name, e.rank end
        return
    end
    if id == 57330 then return "Horn of Winter", nil, "Interface\\Icons\\HoW" end
end
local banner, realprint = nil, print
GetAddOnMetadata = function(_, field) return field == "Version" and "test" or nil end
print = function(s) banner = s end

-- 3.3.5a FrameXML values; haste rating gives 18/19/20 -> 7/8/9 %.
CR_HASTE_MELEE, CR_HASTE_RANGED, CR_HASTE_SPELL = 18, 19, 20
GetCombatRatingBonus = function(cr) return cr - 11 end
dofile("NextActionGuide/Shims.lua")
-- The banner fires on PLAYER_LOGIN, not at load, because ElvUI eats load-time
-- prints. Nothing may reach chat until the event does.
assert(banner == nil, "banner printed at load, ElvUI will eat it")
for _, f in ipairs(onevent) do f(nil, "PLAYER_LOGIN") end
print = realprint
assert(banner == "Next Action Guide 3.3.5a vtest loaded", "load banner: " .. tostring(banner))

local fired = 0
C_Timer.After(0.2, function() fired = fired + 1 end)
now = 0.1; onupdate(); assert(fired == 0, "fired early")
now = 0.25; onupdate(); assert(fired == 1, "did not fire")
now = 1.0; onupdate(); assert(fired == 1, "one-shot repeated")

local ticks = 0
local t = C_Timer.NewTicker(0.2, function() ticks = ticks + 1 end)  -- armed for 1.2
now = 1.5; onupdate(); assert(ticks == 1, "ticker missed")
-- re-armed from now (1.7), not from 1.2 -- a stall must not fire a burst
now = 1.6; onupdate(); assert(ticks == 1, "ticker caught up, should not")
now = 1.75; onupdate(); assert(ticks == 2, "ticker did not re-arm")
t:Cancel()
now = 5; onupdate(); assert(ticks == 2, "cancel ignored")

-- a callback scheduling during iteration must not corrupt the list
local nested = false
C_Timer.After(0, function() C_Timer.After(0, function() nested = true end) end)
now = 6; onupdate(); now = 7; onupdate(); assert(nested, "nested schedule lost")

assert(WeakAuras.IsClassicEra() == true, "IsClassicEra must be true on 3.3.5a")
assert(GetHitModifier() == 0, "GetHitModifier must be a number, not nil")
assert(GetMeleeHaste() == 7 and GetRangedHaste() == 8 and UnitSpellHaste("player") == 9,
    "haste shims must read their own rating")

-- A mapped fileID resolves to a path; anything else passes straight through,
-- so SetTexture(r, g, b) colour calls from other addons still work.
texture:SetTexture(134228)
assert(painted == "Interface\\Icons\\HoW", "fileID not mapped, got " .. tostring(painted))
texture:SetTexture(1, 0, 0)
assert(painted == 1, "colour call was swallowed, got " .. tostring(painted))
texture:SetTexture("Interface\\Icons\\Whatever")
assert(painted == "Interface\\Icons\\Whatever", "string path was rewritten")

-- A guide's own table maps its fileIDs; a fileID nobody mapped is a question
-- mark, never the red square 3.3.5a paints for SetTexture(<number>).
NAG_335_AddIcons({ [132143] = "Interface\\Icons\\Ability_Druid_Mangle2" })
texture:SetTexture(132143)
assert(painted == "Interface\\Icons\\Ability_Druid_Mangle2", "guide icon not mapped")
texture:SetTexture(999999)
assert(painted == "Interface\\Icons\\INV_Misc_QuestionMark", "unmapped fileID painted "
    .. tostring(painted))
texture:SetTexture(0.5)
assert(painted == 0.5, "a lone colour value in 0..1 must pass through")

-- AuraUtil answers in Classic's order: no rank, so expirationTime is slot 6
-- and spellId slot 10, where Classic code reads them.
UnitAura = function(unit, i, filter)
    local auras = { { "Rip", "Rank 9", "rip.blp", 0, nil, 16, 120, "player", nil, nil, 49800 },
                    { "Rake", "Rank 7", "rake.blp", 0, nil, 9, 110, "player", nil, nil, 48574 } }
    local a = unit == "target" and filter == "HARMFUL" and auras[i]
    if a then return unpack(a, 1, 11) end
end
local name, icon, _, _, duration, expires, source, _, _, spellId =
    AuraUtil.FindAuraByName("Rake", "target", "HARMFUL")
assert(name == "Rake" and icon == "rake.blp" and duration == 9 and expires == 110
    and source == "player" and spellId == 48574, "FindAuraByName slots shifted")
assert(AuraUtil.FindAuraByName("Mangle", "target", "HARMFUL") == nil, "found a missing aura")
assert(select(10, AuraUtil.FindAura(function(_, _, _, _, _, _, _, _, _, _, _, _, id)
    return id == 49800 end, "target", "HARMFUL")) == 49800, "FindAura predicate args shifted")

-- Every (tab, index) pair the unholy manager hardcodes names the wrong talent
-- here, so ImportPatch.lua swaps them for this. Rank is what the call sites read.
local _, _, _, _, rank, maxRank = NAG_335_Talent("Ghoul Frenzy")
assert(rank == 1 and maxRank == 1, "Ghoul Frenzy: " .. tostring(rank))
local _, _, _, _, unknown = NAG_335_Talent("Hysteria")
assert(unknown == 0, "an unknown talent must read 0, the call sites do "
    .. "arithmetic on it")

-- This client's UNIT_SPELLCAST_SUCCEEDED has no spell ID field, so trigger 3
-- asks for one by name and rank. Getting 0 back for a cast NAG tracks is what
-- left the unholy rotation stuck on Death and Decay. (issue 0011)
assert(NAG_335_SpellID("Death and Decay", "Rank 4") == 49938, "rank not matched")
assert(NAG_335_SpellID("Blood Tap", "") == 45529, "empty rank not matched")
assert(NAG_335_SpellID("Death and Decay", "Rank 1") == 0, "downrank must not "
    .. "resolve to the rank the player knows")
assert(NAG_335_SpellID("Obliterate", "Rank 4") == 0, "unknown spell must be 0")
assert(NAG_335_SpellID(nil, nil) == 0, "a nil name must not throw")

print("ok")
