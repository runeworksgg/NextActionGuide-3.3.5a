-- The mechanical part of porting a guide exported from Wrath Classic (3.4.x):
-- fixes that need no judgement, for traps that fail in silence on this client.
-- A guide opts in with `patch = NAG_Classic.apply`. Anything that needs reading
-- the guide's own logic goes in a patch of its own (see patches/fonsas.lua and
-- PORTING.md).

-- 3.3.5a has one event per power type. Registration is pcall'd, so an unknown
-- event costs nothing but the trigger never hearing it.
-- ponytail: a handler that compares `event` or reads UNIT_POWER_UPDATE's
-- powerType argument still needs a hand port; this only makes it fire.
local POWER = "UNIT_MANA UNIT_RAGE UNIT_ENERGY UNIT_RUNIC_POWER"
local RENAME = {
    UNIT_POWER_UPDATE = POWER,
    UNIT_POWER_FREQUENT = POWER,
    PLAYER_EQUIPMENT_CHANGED = "UNIT_INVENTORY_CHANGED",
}

local function rename(events)
    -- "UNIT_POWER_UPDATE:player" keeps its unit filter on every replacement.
    return (events:gsub("([%u_]+)(:?[%w_]*)", function(event, unit)
        local to = RENAME[event]
        return to and (to:gsub("%S+", "%0" .. unit:gsub("%%", "%%%%"))) or nil
    end))
end

-- A talent index is GetTalentInfo's order, and Wrath Classic numbers its trees
-- differently: its 48 is Howling Blast, which is Lichborne here. talents.lua maps
-- one onto the other. `single` and `multi` are the two shapes of a talent option,
-- in load gates and in Talent Known triggers alike; a `false` in `multi` means
-- "must not have" and moves with its key.
local function renumber(option, map)
    if type(option) ~= "table" then return end
    if option.single then option.single = map[option.single] or option.single end
    if type(option.multi) == "table" then
        local moved = {}
        for index, want in pairs(option.multi) do moved[map[index] or index] = want end
        option.multi = moved
    end
end

-- GetGlyphSocketInfo's 4th return is the glyph's rune texture: a path here
-- ("Interface\Spellbook\UI-Glyph-Rune-12"), a FileDataID on Wrath Classic,
-- which is what Classic guides compare (fonsas_dk: 237635, Rune-12, means Glyph
-- of Frost Strike). Global so the aura sandbox finds it; apply() points every
-- call in a guide's code here. IDs from the listfile, Rune-1..20.
local RUNE_FILE = { 237632, 237643, 237645, 237646, 237647, 237648, 237649, 237650,
    237651, 237633, 237634, 237635, 237636, 237637, 237638, 237639, 237640, 237641,
    237642, 237644 }
function NAG_335_GlyphSocketInfo(i)
    local enabled, kind, spell, icon = GetGlyphSocketInfo(i)
    local n = type(icon) == "string" and tonumber(icon:lower():match("ui%-glyph%-rune%-(%d+)"))
    return enabled, kind, spell, RUNE_FILE[n] or icon
end

-- Positional reads that 3.3.5a shifts (PORTING.md, client differences):
-- UnitCastingInfo/UnitChannelInfo have nameSubtext in slot 2, so Classic's
-- start/end times (4, 5) are 5, 6 here; GetSpellInfo's cast time is slot 7, not 4.
-- ponytail: only the select(n, ...) and `_, _, _, x =` forms seen in shipped
-- guides; a longer destructure still needs a hand port.
local function slots(v)
    v = v:gsub("select%(%s*([45])%s*,%s*(Unit%a+Info)%(", function(n, f)
        if f ~= "UnitCastingInfo" and f ~= "UnitChannelInfo" then return nil end
        return "select(" .. (n + 1) .. ", " .. f .. "("
    end)
    v = v:gsub("select%(%s*4%s*,%s*GetSpellInfo%(", "select(7, GetSpellInfo(")
    v = v:gsub("_%s*,%s*_%s*,%s*_%s*,%s*([%a_][%w_]*)%s*=%s*GetSpellInfo%(", "_, _, _, _, _, _, %1 = GetSpellInfo(")
    return v
end

-- Every string in the aura, code or not: the names only ever appear in code.
local function glyphs(t)
    for k, v in pairs(t) do
        if type(v) == "string" then
            t[k] = slots((v:gsub("GetGlyphSocketInfo%(", "NAG_335_GlyphSocketInfo(")))
        elseif type(v) == "table" then
            glyphs(v)
        end
    end
end

local function apply(data, guide)
    local map = assert(NAG_ClassicTalents[guide.class], "no talent map for " .. tostring(guide.class))
    local auras = { data.d }
    for _, aura in ipairs(data.c or {}) do auras[#auras + 1] = aura end
    for _, aura in ipairs(auras) do
        glyphs(aura)
        local load = aura.load or {}
        renumber(load.talent, map)
        renumber(load.talent2, map)
        renumber(load.talent3, map)
        for _, entry in pairs(aura.triggers or {}) do
            local t = type(entry) == "table" and entry.trigger
            if type(t) == "table" then
                -- An exact spell ID names one rank here. Through the name, the
                -- trigger finds whatever rank the character knows.
                if t.type == "spell" and t.event == "Cooldown Progress (Spell)"
                    and t.use_exact_spellName then
                    t.use_exact_spellName = false
                end
                if t.type == "custom" and type(t.events) == "string" then
                    t.events = rename(t.events)
                end
                if t.event == "Talent Known" then renumber(t.talent, map) end
            end
        end
    end
    return data
end

NAG_Classic = { apply = apply, rename = rename }
