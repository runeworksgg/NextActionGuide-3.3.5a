-- Checks /nagprobe runs and logs to NextActionGuideLog (see Log.lua). Edit
-- this list, /reload (no restart: the .toc already names this file), run
-- /nagprobe in the state the check needs, /reload again, read the log.
-- Nothing here runs at load.

-- Inventory slots in wowsims' ItemSlot order: head, neck, shoulder, back,
-- chest, wrist, hands, waist, legs, feet, finger 1-2, trinket 1-2, main hand,
-- off hand, ranged/sigil.
local SLOTS = {1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18}

-- "itemID:enchantID:gemItemID,gemItemID" per slot, "0" for an empty slot.
local function gear()
    local out = {}
    for _, slot in ipairs(SLOTS) do
        local link = GetInventoryItemLink("player", slot)
        -- not `link and link:match(...)`: `and` keeps only the first capture
        local id, enchant
        if link then id, enchant = link:match("item:(%d+):(%d+)") end
        if id then
            local gems = {}
            for g = 1, 3 do
                local _, gemLink = GetItemGem(link, g)
                gems[g] = gemLink and gemLink:match("item:(%d+)") or "0"
            end
            out[#out + 1] = id .. ":" .. enchant .. ":" .. table.concat(gems, ",")
        else
            out[#out + 1] = "0"
        end
    end
    return table.concat(out, " ")
end

-- "type:spellID" per glyph socket (type 1 major, 2 minor).
local function glyphs()
    local out = {}
    for i = 1, 6 do
        local enabled, kind, spell = GetGlyphSocketInfo(i)
        out[#out + 1] = (kind or 0) .. ":" .. (enabled and spell or 0)
    end
    return table.concat(out, " ")
end

-- "tab:tier:column:rank" per talent with points, so the reader can sort them
-- into wowsims' talent string whatever order this client lists them in.
local function talents()
    local out = {}
    for tab = 1, GetNumTalentTabs() do
        for i = 1, GetNumTalents(tab) do
            local _, _, tier, column, rank = GetTalentInfo(tab, i)
            out[#out + 1] = tab .. ":" .. tier .. ":" .. column .. ":" .. rank
        end
    end
    return table.concat(out, " ")
end

local function skills()
    local out = {}
    for i = 1, GetNumSkillLines() do
        local name, header, _, rank = GetSkillLineInfo(i)
        if not header then out[#out + 1] = name .. "=" .. rank end
    end
    return table.concat(out, ", ")
end

-- "name#spellID(seconds left)" per aura; 3.3.5a's UnitAura puts spellId in slot 11.
local function auras(unit, filter)
    local out = {}
    for i = 1, 40 do
        local name, _, _, count, _, _, expires, _, _, _, id = UnitAura(unit, i, filter)
        if not name then break end
        local left = expires and expires > 0 and ("%.0f"):format(expires - GetTime()) or "-"
        out[#out + 1] = ("%s#%s(%s)%s"):format(name, id or "?", left, (count or 0) > 1 and "x" .. count or "")
    end
    return table.concat(out, ", ")
end

NAG_Probes = {
    -- issue 0003: mirash_druid parses an NPC ID out of the target's GUID
    {"target GUID", function() return UnitGUID("target"), UnitName("target") end},
    {"haste shims", function() return GetMeleeHaste(), GetRangedHaste(), UnitSpellHaste("player") end},
    -- issue 0007: the character as the sim needs it
    {"race", function() return select(2, UnitRace("player")), UnitLevel("player") end},
    {"gear", gear},
    {"glyphs", glyphs},
    -- slot 4 should be a UI-Glyph-Rune-N path, and the shim its FileDataID
    {"glyph socket 1", function() return GetGlyphSocketInfo(1) end},
    {"glyph shim 1", function() return NAG_335_GlyphSocketInfo(1) end},
    {"talents", talents},
    {"skills", skills},
    {"buffs", function() return auras("player", "HELPFUL") end},
    {"target debuffs", function() return auras("target", "HARMFUL") end},
    {"target level", function() return UnitLevel("target"), UnitClassification("target"), UnitHealthMax("target") end},
}
