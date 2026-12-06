-- Pins ImportPatch.lua: the right auras are dropped, the group child lists are
-- left consistent, and a stale marker is loud rather than silent.
-- Run: lua tests/test_importpatch.lua

local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
dofile(here .. "/../NextActionGuide/patches/fonsas.lua")

-- Strings copied verbatim from nag-fonsas-5.8.3.json; each occurs exactly once
-- in the real export. The frost and unholy managers ship these two identical.
-- The five (tab, index) pairs the unholy init hardcodes, in the shape it writes
-- them. Frost's init has none of these; sharing the string keeps the fixture
-- honest about what both managers do have in common.
local TALENTS = "\nlocal a, b, c, d, currRank = GetTalentInfo(3,2)\n"
    .. "local a, b, c, d, currRank = GetTalentInfo(3,14)\n"
    .. "local a, b, c, d, currRank = GetTalentInfo(3,18)\n"
    .. "local a, b, c, d, currRank = GetTalentInfo(3,25)\n"
    .. "local a, b, c, d, currRank = GetTalentInfo(3,26)\n"

local INIT = "aura_env.t9 = {}\n"
-- Frost's alone: the Frost Strike glyph check.
local GLYPH = "local enabled, glyphType, glyphTooltipIndex, glyphSpellID, icon = GetGlyphSocketInfo(i);\n"

local RUNE_HANDLER = 'function(event, rune, status)\n'
    .. '    if event == "RUNE_POWER_UPDATE" and rune then\n'
    .. '        aura_env.runes[rune].free = status\n'
    .. '    end\nend'

-- Trigger 3's header, both managers, verbatim. a3 is the spell ID on 3.4.3; this
-- client sends (unit, name, rank, lineID) and no ID at all.
local CAST_HANDLER = "function(event, a1, a2, a3)\n"
    .. "    if a3==49938 then\n"
    .. "        aura_env.DDend = aura_env.DDdur + GetTime()\n"
    .. "    end\nend"

local function export()
    return {
        v = 2000,
        d = {
            id = "DK Next Action Guide - by Fonsas",
            controlledChildren = { "support", "Fonsas welcome",
                "Rotation manager - frost", "Bars 2 2" },
        },
        c = {
            { id = "support" },
            { id = "Fonsas welcome" },
            {
                id = "Rotation manager - frost",
                regionType = "icon",
                subRegions = { { type = "subbackground" } },
                load = { use_talent = false, talent = { single = 48, multi = { [48] = true } } },
                actions = { init = { custom = INIT .. GLYPH } },
                triggers = {
                    [2] = { trigger = { custom = RUNE_HANDLER } },
                    [3] = { trigger = { custom = CAST_HANDLER } },
                    [8] = { trigger = { events =
                        "PLAYER_TALENT_UPDATE, PLAYER_EQUIPMENT_CHANGED" } },
                },
            },
            {
                -- Only the rune guard.
                id = "Rotation manager - Blood DPS",
                triggers = { [2] = { trigger = { custom = RUNE_HANDLER } } },
            },
            {
                -- Same three markers as frost, on trigger 10 rather than 8.
                id = "Rotation manager - unholy + SS builds",
                load = { use_talent = false, talent = { single = 89, multi = { [89] = true } } },
                actions = { init = { custom = INIT .. TALENTS } },
                triggers = {
                    [2] = { trigger = { custom = RUNE_HANDLER } },
                    [3] = { trigger = { custom = CAST_HANDLER } },
                    [5] = { trigger = { custom =
                        "local a, b, c, d, currRank = GetTalentInfo(3,2)\n"
                        .. "local a, b, c, d, currRank = GetTalentInfo(3,25)" } },
                    [10] = { trigger = {
                        events = "PLAYER_LOGIN, PLAYER_TALENT_UPDATE, "
                            .. "PLAYER_EQUIPMENT_CHANGED, PLAYER_ENTERING_WORLD",
                        custom =
                            "local a, b, c, d, currRank = GetTalentInfo(3,18)\n"
                            .. "local a, b, c, d, currRank = GetTalentInfo(3,26)" } },
                },
            },
            { id = "Bars 2 2", controlledChildren = { "DMC bar 2 2", "DC/DV 2 2" } },
            { id = "Frost AOE 5", useLimit = true, limit = 2 },
            {
                id = "DC/DV 2 2",
                load = { use_talent = false, talent = { multi = { [107] = false } } },
                triggers = { [2] = { trigger = {
                    events = "PLAYER_EQUIPMENT_CHANGED",
                    custom = "function(e,slot)\n"
                        .. "    local loc = ItemLocation:CreateFromEquipmentSlot(slot)\n"
                        .. "end" } } },
            },
            {
                id = "DMC bar 2 2",
                load = { use_talent = false, talent = { multi = { [107] = false } } },
                triggers = { [2] = { trigger = {
                    events = "PLAYER_EQUIPMENT_CHANGED",
                    custom = "function(e,slot)\n"
                        .. "    local loc = ItemLocation:CreateFromEquipmentSlot(slot)\n"
                        .. "end" } } },
            },
        },
    }
end

-- Every aura shipping the Lichborne gate, as one stub each. The names are
-- checked against the real export at import time; what is pinned here is that
-- all of them get regated and none is forgotten.
local function withRegateStubs(t)
    local have = {}
    for _, aura in ipairs(t.c) do have[aura.id] = true end
    for id, gate in pairs(NAG_ImportPatch.regated) do
        if not have[id] then
            t.c[#t.c + 1] = { id = id, load = { use_talent = false,
                talent = { multi = { [gate.from] = true } } } }
        end
    end
    return t
end

-- One aura carrying as many exact-ID cooldown triggers as the real export, plus
-- the two trigger kinds the sweep must leave alone.
local function withExactStubs(t)
    local triggers = {
        -- Spell Usable converts a numeric spell name unconditionally, and
        -- Combat Log matches by name; touching either would be noise.
        ["a"] = { trigger = { type = "spell", event = "Action Usable",
            use_exact_spellName = true, spellName = 51425 } },
        ["b"] = { trigger = { type = "combatlog", event = "Combat Log",
            use_exact_spellName = true, spellName = { "Summon Gargoyle" } } },
        activeTriggerMode = -10,  -- not a trigger; the sweep must survive it
    }
    for i = 1, NAG_ImportPatch.exactSpellTriggers do
        triggers[i] = { trigger = { type = "spell",
            event = "Cooldown Progress (Spell)", genericShowOn = "showAlways",
            use_exact_spellName = true, spellName = 49184 } }
    end
    t.c[#t.c + 1] = { id = "exact stubs", triggers = triggers }
    return t
end

-- The keybind overlay goes on every surviving icon, so the fixture has to carry
-- as many as the export does. One text aura rides along to pin that a non-icon
-- is left alone.
local function withIconStubs(t)
    local icons = 0
    for _, aura in ipairs(t.c) do
        if aura.regionType == "icon" then icons = icons + 1 end
    end
    for i = icons + 1, NAG_ImportPatch.hotkeyIcons do
        t.c[#t.c + 1] = { id = "icon stub " .. i, regionType = "icon",
            subRegions = { { type = "subbackground" } } }
    end
    t.c[#t.c + 1] = { id = "not an icon", regionType = "text", subRegions = {} }
    return t
end

local t = NAG_ImportPatch.apply(
    withIconStubs(withExactStubs(withRegateStubs(export()))))

local byId = {}
for _, aura in ipairs(t.c) do byId[aura.id] = aura end
assert(not byId["support"], "support must be dropped")
assert(not byId["Fonsas welcome"], "Fonsas welcome must be dropped")
assert(byId["Rotation manager - frost"], "the frost rotation must survive")

-- A group naming a child that is no longer in the import is the failure that
-- would show up as an empty slot in /wa rather than as an error.
for _, id in ipairs(t.d.controlledChildren) do
    assert(not NAG_ImportPatch.deleted[id],
        "root controlledChildren still names " .. id)
end
assert(#t.d.controlledChildren == 2, "root should keep exactly its two survivors")

-- One suggestion at a time, matching the single-target display.
assert(byId["Frost AOE 5"].limit == 1, "Frost AOE 5 must be narrowed to one icon")

-- Both rotation managers, patched by the same four edits.
for id, equipTrigger in pairs({ ["Rotation manager - frost"] = 8,
                                ["Rotation manager - unholy + SS builds"] = 10 }) do
    local m = byId[id]
    assert(m, id .. " must survive the import")
    assert(m.triggers[2].trigger.custom:find("and aura_env.runes[rune] then", 1, true),
        id .. ": trigger 2 must guard phantom runes 7 and 8")
    assert(not m.triggers[equipTrigger].trigger.events:find("PLAYER_EQUIPMENT_CHANGED", 1, true),
        id .. ": trigger " .. equipTrigger .. " must drop the Cataclysm event")
    assert(m.triggers[equipTrigger].trigger.events:find("UNIT_INVENTORY_CHANGED", 1, true),
        id .. ": trigger " .. equipTrigger .. " must listen for what this client fires")
    assert(m.actions.init.custom:find("local _UnitAura = UnitAura", 1, true),
        id .. ": init must open with the UnitAura wrapper")
    assert(m.actions.init.custom:find("aura_env.t9", 1, true),
        id .. ": the wrapper must prepend to NAG's init, not replace it")
    assert(not m.actions.init.custom:find("= GetGlyphSocketInfo(", 1, true),
        id .. ": glyphs must go through NAG_335_GlyphSocketInfo")
    -- Without this the unholy manager never sees a DnD cast and suggests DnD
    -- for the rest of the fight. (issue 0011)
    assert(m.triggers[3].trigger.custom:find(
        "local a3 = NAG_335_SpellID(a2, _rank)", 1, true),
        id .. ": trigger 3 must resolve the spell ID from name and rank")
end

-- Ghoul Frenzy is the one that bites: the code tests GFtalented == 1 and index
-- 25 hands it Crypt Fever's 3/3, so Ghoul Frenzy is never suggested. (issue 0011)
local unholy = byId["Rotation manager - unholy + SS builds"]
assert(not unholy.actions.init.custom:find("GetTalentInfo(3,", 1, true),
    "the unholy init must not name a talent by index")
for _, trigger in ipairs({ 5, 10 }) do
    assert(not unholy.triggers[trigger].trigger.custom:find(
        "GetTalentInfo(3,", 1, true),
        "unholy trigger " .. trigger .. " re-reads talents by index on respec")
end
assert(unholy.triggers[5].trigger.custom:find(
    'NAG_335_Talent("Ghoul Frenzy")', 1, true), "Ghoul Frenzy must be by name")

-- The gate that hid the whole AoE icon set: 13 of these are the Frost AOE 5
-- group, and a load condition nobody satisfies fails without a word.
for id, gate in pairs(NAG_ImportPatch.regated) do
    local multi = byId[id].load.talent.multi
    local n = 0
    for _, index in ipairs(gate.to) do
        assert(multi[index], id .. " must load on talent " .. index)
    end
    for _ in pairs(multi) do n = n + 1 end
    assert(n == #gate.to, id .. " kept a gate it should have dropped")
    assert(not multi[gate.from],
        id .. " still carries the gate that loaded for nobody")
    -- false is multi-select mode, not off; nil is off. An empty multi with
    -- use_talent still false would compile to "(false)" and load for nobody.
    assert(#gate.to > 0, id .. ": a gate with nothing in it compiles to '(false)'"
        .. " and loads for nobody")
    assert(byId[id].load.use_talent == false,
        id .. ": use_talent must stay false — that is multi-select mode, not off,"
        .. " and off means the aura loads for every spec at once")
end

-- Frost keeps Frost Strike + Howling Blast; unholy the Gargoyle capstone, which
-- is the only thing stopping a frost DK with Necrosis loading both managers.
assert(byId["Rotation manager - frost"].load.talent.multi[69],
    "frost must load on Howling Blast")
assert(byId["Rotation manager - unholy + SS builds"].load.talent.multi[111],
    "unholy must load on Summon Gargoyle")
assert(not byId["Rotation manager - unholy + SS builds"].load.talent.multi[69],
    "the two managers must not share a gate")
assert(NAG_ImportPatch.regated["Blood Boil 5"]
    and NAG_ImportPatch.regated["UA full 5"],
    "the AoE icons and UA full carry the same gate as the rotation manager")
assert(byId["Rotation manager - frost"].load.talent.multi ~= byId["Blood Boil 5"].load.talent.multi,
    "each aura needs its own gate table, not one shared and aliased")

for _, id in ipairs({ "DC/DV 2 2", "DMC bar 2 2" }) do
    local trigger = byId[id].triggers[2].trigger
    assert(not trigger.custom:find("ItemLocation", 1, true),
        id .. " must not touch ItemLocation")
    assert(trigger.custom:find("GetInventoryItemID", 1, true),
        id .. " must read the slot the 3.3.5a way")
    assert(trigger.events == "UNIT_INVENTORY_CHANGED", id .. " event not swapped")
end

-- Howling Blast rank 1 with an exact-ID match is a trigger that can never fire
-- at 80, which is what emptied the AoE panel of every HB and Obliterate icon.
do
    local stubs = byId["exact stubs"].triggers
    local flipped = 0
    for _, entry in pairs(stubs) do
        local trigger = type(entry) == "table" and entry.trigger
        if type(trigger) == "table" and trigger.event == "Cooldown Progress (Spell)" then
            assert(trigger.use_exact_spellName == false,
                "an exact-ID cooldown trigger survived the sweep")
            flipped = flipped + 1
        end
    end
    assert(flipped == NAG_ImportPatch.exactSpellTriggers,
        "every exact-ID cooldown trigger must be swept, found " .. flipped)
    assert(stubs.a.trigger.use_exact_spellName == true,
        "Spell Usable resolves numeric names itself, leave it alone")
    assert(stubs.b.trigger.use_exact_spellName == true,
        "Combat Log matches by name, leave it alone")
end

-- The keybind overlay: %c plus a function on the icon, nothing on a text aura.
local frost = byId["Rotation manager - frost"]
local overlay = frost.subRegions[#frost.subRegions]
assert(overlay.type == "subtext" and overlay.text_text == "%c",
    "the frost icon must gain a custom-text subtext")
assert(overlay.text_anchorPoint == "INNER_TOPRIGHT",
    "the keybind belongs in the corner, where a bar draws it")
assert(frost.customText:find("NAG_335_Bind(aura_env.region)", 1, true),
    "the custom text must ask the shim, with the region")
assert(#frost.subRegions == 2, "the subbackground must survive")
assert(not byId["not an icon"].customText,
    "a non-icon region takes no keybind overlay")

-- The property the whole design rests on: a marker that no longer matches stops
-- the import instead of quietly shipping a half-patched aura. Re-patching an
-- already-patched export is the cheapest way to produce that state.
assert(not pcall(NAG_ImportPatch.apply, t),
    "a missing marker must abort the import, not pass silently")

-- The wrapper is compiled here exactly as WeakAuras compiles it in-game.
local compile = loadstring or load
UnitAura = function()  -- a 3.3.5a UnitAura: rank in slot 2, spellId in slot 11
    return "Frost Fever", nil, "icon.blp", 1, "Magic", 15, 1234.5,
           "player", false, false, 55095
end
local patched = assert(compile(NAG_ImportPatch.unitAuraWrapper .. "\nreturn UnitAura"))()
-- Destructured exactly as NAG's action-init.lua:230 does it.
local name, rank, icon, count, debuffType, expireWhen, expirationTime,
      unitCaster, isStealable, id = patched("target", 1, "PLAYER|HARMFUL")
assert(name == "Frost Fever", "slot 1 must stay the aura name")
assert(expireWhen == 1234.5, "what NAG calls expireWhen must land on expirationTime")
assert(id == 55095, "what NAG calls id must land on spellId")
-- And the bug it guards against: unpatched, slot 6 is duration, so the disease
-- tracker computes a remaining time of roughly -16000 seconds.
local _, _, _, _, _, rawSlot6 = UnitAura("target", 1, "PLAYER|HARMFUL")
assert(rawSlot6 == 15, "unpatched slot 6 is duration, the whole problem")

print("ok: import patch drops 2 auras, regates 30, unexacts "
    .. NAG_ImportPatch.exactSpellTriggers
    .. ", edits 5, keybinds " .. NAG_ImportPatch.hotkeyIcons
    .. ", and fails loud on a stale marker")
