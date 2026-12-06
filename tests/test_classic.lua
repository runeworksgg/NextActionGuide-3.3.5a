-- Pins patches/classic.lua. Run from the repo root: lua tests/test_classic.lua
dofile("NextActionGuide/patches/talents.lua")
dofile("NextActionGuide/patches/classic.lua")

local POWER = "UNIT_MANA UNIT_RAGE UNIT_ENERGY UNIT_RUNIC_POWER"
local function custom(events) return { trigger = { type = "custom", events = events } } end
local data = {
    d = { id = "Group", triggers = { custom("UNIT_POWER_UPDATE,UNIT_AURA") } },
    c = {
        { id = "Shred", triggers = {
            { trigger = { type = "spell", event = "Cooldown Progress (Spell)",
                          spellName = 48572, use_exact_spellName = true } },
            { trigger = { type = "spell", event = "Action Usable",
                          spellName = 48572, use_exact_spellName = true } },
            custom("UNIT_POWER_FREQUENT:player PLAYER_EQUIPMENT_CHANGED"),
            custom("UNIT_INVENTORY_CHANGED UNIT_SPELLCAST_SUCCEEDED:player"),
            activeTriggerMode = -10,
        } },
    },
}

NAG_Classic.apply(data, { class = "DRUID" })
local shred = data.c[1].triggers
assert(shred[1].trigger.use_exact_spellName == false, "exact cooldown ID kept")
assert(shred[2].trigger.use_exact_spellName == true,
    "Action Usable converts by itself; leave it as the author set it")
assert(data.d.triggers[1].trigger.events == POWER .. ",UNIT_AURA",
    "group trigger: " .. data.d.triggers[1].trigger.events)
assert(shred[3].trigger.events == "UNIT_MANA:player UNIT_RAGE:player UNIT_ENERGY:player "
    .. "UNIT_RUNIC_POWER:player UNIT_INVENTORY_CHANGED", "unit filter lost: " .. shred[3].trigger.events)
assert(shred[4].trigger.events == "UNIT_INVENTORY_CHANGED UNIT_SPELLCAST_SUCCEEDED:player",
    "rewrote an event this client has")

-- The talent map, pinned to facts found without it. Fonsas' unholy code names
-- the Classic talents it asks GetTalentInfo(3, n) for; the 3.3.5a side is what
-- /nagtalents printed on a real client; 89 -> 111 is the regate signed off in game.
local DK = NAG_ClassicTalents.DEATHKNIGHT
for classic, want in pairs({
    [48] = 69,  -- Howling Blast, Fonsas' frost gate (Lichborne here)
    [89] = 111, -- Summon Gargoyle, Fonsas' unholy gate (Necrosis here)
    [82] = 85,  -- Morbidity, GetTalentInfo(3, 2)
    [94] = 106, -- Bone Shield, GetTalentInfo(3, 14)
    [98] = 103, -- Improved Unholy Presence, GetTalentInfo(3, 18)
    [105] = 104, -- Ghoul Frenzy, GetTalentInfo(3, 25)
    [106] = 109, -- Scourge Strike, GetTalentInfo(3, 26)
}) do
    assert(DK[classic] == want, ("DK %d -> %s, want %d"):format(classic, tostring(DK[classic]), want))
end
for class, map in pairs(NAG_ClassicTalents) do
    local seen = {}
    for from, to in pairs(map) do
        assert(not seen[to], class .. ": two talents renumber to " .. to)
        seen[to] = true
    end
end

-- Taewogg's cat gate: Berserk, and not Natural Reaction (a bear talent).
local cat = { id = "Cat", load = { use_talent = false, talent = { multi = { [67] = true, [69] = false } },
    use_talent2 = true, talent2 = { single = 67 }, talent3 = { multi = { [40] = true } } },
    triggers = { { trigger = { type = "unit", event = "Talent Known", use_talent = false,
        talent = { multi = { [69] = true } } } },
        { trigger = { type = "spell", event = "Action Usable", talent = { single = 67 } } } } }
NAG_Classic.apply({ d = cat }, { class = "DRUID" })
local m = cat.load.talent.multi
assert(m[70] == true and m[56] == false and m[67] == nil and m[69] == nil,
    "the gate did not move, or lost its must-not-have")
assert(cat.load.talent2.single == 70, "single-select gate not renumbered")
assert(cat.load.talent3.multi[40] == true, "an index no tree has must stay as it was")
assert(cat.triggers[1].trigger.talent.multi[56] == true, "Talent Known trigger not renumbered")
assert(cat.triggers[2].trigger.talent.single == 67, "renumbered a trigger that never reads it")

-- Glyphs: calls are pointed at the shim, which gives Classic's rune FileDataID.
local g = { d = { id = "G", actions = { init = { custom = "local a, b, c, d = GetGlyphSocketInfo(i)" } } } }
NAG_Classic.apply(g, { class = "DEATHKNIGHT" })
assert(g.d.actions.init.custom == "local a, b, c, d = NAG_335_GlyphSocketInfo(i)", g.d.actions.init.custom)
GetGlyphSocketInfo = function(i)
    if i == 1 then return true, 1, 58647, "Interface\\Spellbook\\UI-Glyph-Rune-12" end
    return true, 2, 0, "Interface\\Spellbook\\Other"
end
assert(select(4, NAG_335_GlyphSocketInfo(1)) == 237635, "Rune-12 is FileDataID 237635")
assert(select(3, NAG_335_GlyphSocketInfo(1)) == 58647, "the spell ID stays")
assert(select(4, NAG_335_GlyphSocketInfo(2)) == "Interface\\Spellbook\\Other", "an unknown texture passes through")

-- Slot reads 3.3.5a shifts: cast info by one, GetSpellInfo's cast time to 7.
local s = { d = { id = "S", actions = { init = { custom = table.concat({
    'local e = select(5,UnitCastingInfo("player"))/1000',
    "local b = select(4, UnitChannelInfo('player'))",
    "local t = select(4, GetSpellInfo(60043))",
    "local _, _, _, castTime = GetSpellInfo(id)",
    "local n = select(4, UnitAura('player', 1))",
}, "\n") } } } }
NAG_Classic.apply(s, { class = "SHAMAN" })
assert(s.d.actions.init.custom == table.concat({
    'local e = select(6, UnitCastingInfo("player"))/1000',
    "local b = select(5, UnitChannelInfo('player'))",
    "local t = select(7, GetSpellInfo(60043))",
    "local _, _, _, _, _, _, castTime = GetSpellInfo(id)",
    "local n = select(4, UnitAura('player', 1))",
}, "\n"), s.d.actions.init.custom)

print("ok: classic patch clears exact cooldown IDs, renames the missing events, "
    .. "and renumbers talent gates")
