-- Surgery on the decoded export, applied between WeakAuras' deserializer and
-- WeakAuras.Import. This is why the install has no hand-edit steps.
--
-- The Wago string on disk stays byte-identical (ADR 0001) — every difference
-- from upstream is one of the entries below, in plain sight, instead of being
-- baked into an 82KB blob nobody can diff.
--
-- ponytail: plain string surgery, no AST, no schema. Upstream is frozen, so
-- these markers cannot rot. Every one of them must match exactly once or the
-- import aborts loudly — a silently-skipped patch would produce a rotation that
-- looks fine and advises wrong, which is the failure mode this project keeps
-- paying for.

local UNITAURA_WRAPPER = [[
-- NextActionGuide: 3.3.5a UnitAura returns rank in slot 2; the 3.4.3 client NAG
-- was written against does not. Dropping rank realigns every field the aura
-- reads, above all expirationTime (slot 6) and spellId (slot 10). Without this
-- trackD_frost decides the diseases expired ~16000 seconds ago and loops
-- IT/PS/BS forever. A local, not a global override: shifting UnitAura
-- client-wide would break every addon that reads it positionally.
local _UnitAura = UnitAura
local function UnitAura(unit, index, filter)
    local name, _, icon, count, debuffType, duration, expirationTime,
          unitCaster, isStealable, shouldConsolidate, spellId =
          _UnitAura(unit, index, filter)
    return name, icon, count, debuffType, duration, expirationTime,
           unitCaster, isStealable, shouldConsolidate, spellId
end
]]

-- Talent index is (tab - 1) * 40 + n, and nothing in the export carries a name.
-- Sort wowsims/wotlk ui/core/talents/trees/deathknight.json by
-- rowIdx, colIdx to read one off.
--
-- use_talent stays false throughout: in WeakAuras that is multi-select mode, not
-- off, and this option is multiAll, so every listed index must be present.
--
-- Symptom when a gate bites: the aura loads for nobody and says nothing. The
-- frost AoE background gates on 45 (Black Ice) instead, so before this the
-- "AOE" backdrop appeared over an empty group.

-- Fonsas gates the frost auras on 48 — Lichborne, an anti-fear/self-heal talent
-- plenty of frost builds skip and an unholy build can take. Frost Strike (66)
-- and the frost capstone Howling Blast (69) are what actually mean "this
-- rotation applies". Obliterate cannot be gated on: it is baseline here, not a
-- talent.
local FROST = { from = 48, to = { 66, 69 } }

-- Unholy gates on 89, Necrosis. That one does admit unholy DKs, unlike
-- Lichborne — but it is tier 3, so a frost build spending its usual ~17 points
-- in the tree can reach it, and then both rotation managers load at once. The
-- backport has no spec load option (no name = "spec" prototype in
-- Prototypes.lua), so the talent gate is the only thing that separates them.
--
-- Summon Gargoyle (111) is the 51-point capstone: unreachable by any frost
-- build, and present in every unholy one. Fonsas meant it too — the aura's own
-- spellknown field is 49206, Summon Gargoyle, left switched off. Alone rather
-- than with 89, because multiAll would then also exclude an unholy build that
-- skipped Necrosis.
local UNHOLY = { from = 89, to = { 111 } }

local REGATE = {
    ["Rotation manager - frost"] = FROST,
    -- Frost AOE 5, the whole group
    ["Blood Boil 5"] = FROST,
    ["Frost Strike 5"] = FROST,
    ["Howling blast normal 5"] = FROST,
    ["Howling blast w/ KM 5"] = FROST,
    ["Howling blast w/ KM w/ time 2 2 3"] = FROST,
    ["Howling blast w/ rime 5"] = FROST,
    ["Oblit AOE 5"] = FROST,
    ["Oblit AOE (it) 5"] = FROST,
    ["Oblit AOE with both 5"] = FROST,
    ["Pesti AOE 5"] = FROST,
    ["Pesti AOE last 5"] = FROST,
    ["diseases 5"] = FROST,
    ["diseases 2 5"] = FROST,
    -- Unbreakable Armor, single-target. Same gate, same silence.
    ["UA full 5"] = FROST,

    ["Rotation manager - unholy + SS builds"] = UNHOLY,
}

-- BURST HELPER is a separate top-level display next to the rotation icon: a row
-- of cooldown trackers (ERW, Gargoyle, the ghoul) plus trinket proc bars. Every
-- icon in it excludes talents 4, 5 and 107, which on this client are Bladed
-- Armor, Scent of Blood and Wandering Plague. Unholy takes Wandering Plague 3/3
-- and frost sub-blood takes Bladed Armor 5/5, so the exclusions fail for both
-- specs this project cares about and the group is unreachable in silence, the
-- same failure mode as gate 48. Keyed off 107 because it is the one index all
-- twelve carry.
--
-- All of it goes to the unholy capstone, so the group is unholy-only. The
-- Gargoyle and ghoul trackers belong there anyway; the ERW sliver and the
-- trinket bars would work for any DK, but on frost they are clutter -- ERW is
-- already inside the frost engine's own priority logic, so the sliver reports a
-- cooldown the icon is accounting for. Nothing here is deleted, it just stops
-- loading. Drop these entries to get the whole group back.
local BURST = { from = 107, to = { 111 } }
local BURST_ERW = { from = 89, to = { 111 } }

for _, id in ipairs({
    -- the Gargoyle tracker, which also wanted 89 (Necrosis)
    "GargoyleCasting Bar 2 2", "Gary 2 2 2",
    "Gary Shadow 3 2 2 2", "Gary Shadow cd 2 2 2 2",
    -- the ghoul tracker, which also wanted 44 -- Icy Reach, a frost talent
    "Ghoul 4 2 2", "Ghoul Shadow 3 3 2 2", "Ghoul Shadow cd 2 3 2 2",
    -- trinket proc bars
    "DMC bar 2 2", "DC/DV 2 2", "FC Bar 2 2", "Vir Bar 2 2", "BZ bar 2 2",
}) do REGATE[id] = BURST end

-- Empower Rune Weapon, gated on 89 (Necrosis) alone rather than on 107.
for _, id in ipairs({ "ERW Morb 2 2", "ERW Shadow 2 2" }) do
    REGATE[id] = BURST_ERW
end

-- The rest of the group needs nothing: DRW and UF gate on 19 (Hysteria) and the
-- Death Coil bar on 89, none of which a frost build has, and 'Gary 3 2' ships
-- use_never = true.

-- 'Gary 3 2', the opener Gargoyle icon, is left alone: it ships use_never = true
-- and cannot load however it is gated. The DRW and UF trackers are left alone
-- too — they gate on 19, Hysteria, which is a blood talent neither spec here
-- takes, so excluding them is the right answer.

-- 'Frost desync helper' is gated on 6 *and* 48 and is deliberately not in the
-- list: GetHitModifier is shimmed to 0, which keeps the desync variant off.
--
-- Upstream's remaining unholy gates are left alone. They are loose rather than
-- wrong: the Bone Shield auras ask for 94 (Unholy Blight), the Scourge Strike
-- ones for 106 (Bone Shield), and 'Garry Alert 5' for 109 (Scourge Strike). Each
-- names a talent that a build taking the real one would hold anyway, so none is
-- the never-loads-and-says-nothing failure 48 was.
local function regate(a, gate)
    -- ~= nil, not truthy: a tristate multi stores "must NOT have this talent"
    -- as false, and BURST_HELPER keys off one of those.
    assert(a.load.talent.multi[gate.from] ~= nil, "NAG import patch: '" .. a.id
        .. "' is no longer gated on talent " .. gate.from
        .. ", check what it wants now")
    -- A fresh table per aura: sharing one would alias every gate together.
    local multi = {}
    for _, index in ipairs(gate.to) do multi[index] = true end
    a.load.talent.multi = multi
end

-- Neither has anything to do with the rotation, and both call C_Map, so both
-- throw on every fire here.
local DELETE = {
    ["support"] = true,          -- /kneels at ~50 hardcoded supporters of the
                                 -- author, and filters the emote out of your
                                 -- own chat so you never notice
    ["Fonsas welcome"] = true,   -- fakes two "[Fonsas] whispers:" lines
                                 -- advertising a Discord
}

-- 3.4.3 dropped spell ranks; 3.3.5a still has them, so an exact spell ID names
-- one rank and nothing else. 'Cooldown Progress (Spell)' honours that:
-- use_exact_spellName skips the ID -> name conversion (Prototypes.lua:3823), the
-- raw ID reaches IsSpellKnownIncludingPet (GenericTrigger.lua:2553), an unknown
-- rank is reported as not known, GetSpellCooldown returns nil, and a showAlways
-- trigger testing 'startTime ~= nil' is false forever.
--
-- NAG's four Howling Blast AoE icons ask for 49184 — rank 1, which no level 80
-- knows. They never fired, so HB was never suggested, so HB's cooldown never
-- started, so the three Obliterate icons (all gated on HB remaining > 5) could
-- not fire either: the AoE panel could only ever offer diseases, Pestilence,
-- Blood Boil and Frost Strike. 'Blood Boil 5' names rank 1 too (48721) and works
-- fine, because it leaves this flag off.
--
-- Clearing it everywhere resolves each trigger through the spell's name, which
-- lands on whatever rank the character actually has — right at 80 and while
-- levelling. 'Action Usable' converts unconditionally (Prototypes.lua:5171) and
-- 'Combat Log' matches by name already, so both are left alone.
local EXACT_SPELL_TRIGGERS = 51

local function unexact(aura)
    local n = 0
    for _, entry in pairs(aura.triggers or {}) do
        local t = type(entry) == "table" and entry.trigger
        if type(t) == "table" and t.type == "spell"
            and t.event == "Cooldown Progress (Spell)"
            and t.use_exact_spellName then
            t.use_exact_spellName = false
            n = n + 1
        end
    end
    return n
end

local function replace(s, from, to, what)
    local at = assert(s:find(from, 1, true), "NAG import patch: " .. what
        .. " — marker not found, the export changed under us")
    assert(not s:find(from, at + 1, true), "NAG import patch: " .. what
        .. " — marker matches more than once")
    return s:sub(1, at - 1) .. to .. s:sub(at + #from)
end

-- Trinket-proc bars. C_Item.GetItemID(ItemLocation:CreateFromEquipmentSlot(n))
-- is one GetInventoryItemID call here, and the whole body is shorter rewritten
-- than patched. UNIT_INVENTORY_CHANGED carries a unit, not a slot.
local function trinketTrigger(test)
    return [[
function(e, unit)
    if unit ~= "player" then return end
    local a, b = GetInventoryItemID("player", 13), GetInventoryItemID("player", 14)
    ]] .. test .. [[

end]]
end

-- UNIT_SPELLCAST_SUCCEEDED carries (unit, spellName, rank, lineID) here, with no
-- spell ID anywhere in the payload; 3.4.3 dropped ranks and sends
-- (unit, castGUID, spellID). Trigger 3 destructures the 3.4.3 shape and reads
-- slot 3 as the spell ID, so it spent every cast comparing "Rank 4" to 49938.
-- DnD, Gargoyle, ERW, Blood Tap, Scourge Strike and lastCastID were all tracked
-- this way, and none of them was ever recognised.
--
-- Read off a live client with /nagcast rather than assumed: the backport's own
-- APIDocumentation documents a fifth spellID field that this client does not
-- send, and trusting it cost a round trip.
--
-- Unholy dies of it: DDend is advanced nowhere but trigger 3, so it stayed at
-- its init value of GetTime()-3, DnD read as permanently off cooldown, and all
-- three rune branches answered "DD" forever. Symptom is exactly the opener
-- IT/PS/BS/DnD and then DnD for the rest of the fight. Frost survives it,
-- because its engine picks from runes and cooldowns and only uses lastCastID to
-- refine the choice — which is why the acceptance run (issue 0006) passed with
-- this broken. (issue 0011)
--
-- NAG_335_SpellID lives in the addon rather than inline here: it needs a
-- spellbook walk and a cache, and the aura sandbox falls through to _G.
local SPELL_ID_ARG = {
    from = "function(event, a1, a2, a3)",
    to = "function(event, a1, a2, _rank)\n"
        .. "    local a3 = NAG_335_SpellID(a2, _rank)",
}

-- Frost and unholy differ only in which trigger asks for the equipment event.
local function manager(a, equipTrigger)
    -- This client fires RUNE_POWER_UPDATE for runes 7 and 8. They are
    -- phantom slots and NAG only builds runes[1..6], so every phantom
    -- update throws and the rune model goes stale.
    a.triggers[2].trigger.custom = replace(a.triggers[2].trigger.custom,
        'if event == "RUNE_POWER_UPDATE" and rune then',
        'if event == "RUNE_POWER_UPDATE" and rune and aura_env.runes[rune] then',
        "rune guard")

    a.triggers[3].trigger.custom = replace(a.triggers[3].trigger.custom,
        SPELL_ID_ARG.from, SPELL_ID_ARG.to, "trigger 3 spell id")

    a.actions.init.custom = UNITAURA_WRAPPER .. a.actions.init.custom

    -- Both talent load gates are handled by REGATE.

    -- PLAYER_EQUIPMENT_CHANGED arrived in Cataclysm. Registration is
    -- pcall'd, so it fails silently and gear-derived hit/exp/haste stay
    -- stale until a talent change or /reload. (issue 0007)
    local t = a.triggers[equipTrigger].trigger
    t.events = replace(t.events, "PLAYER_EQUIPMENT_CHANGED",
        "UNIT_INVENTORY_CHANGED", "trigger " .. equipTrigger
        .. " equipment event")
end

-- Every (tab, index) pair the unholy manager hardcodes names the wrong talent on
-- this client, confirmed against /nagtalents:
--
--   asks for            index 2   14   18   25   26
--   NAG means      Morbidity  BoneSh  ImpUP   GF   SS
--   actually gets  Virulence  UnhBl  MagSup  Crypt  BoneSh
--
-- Four of the five happen to read the same rank on a standard build and one does
-- not: Ghoul Frenzy is 1/1 and the code tests GFtalented == 1, but it gets Crypt
-- Fever's 3/3, so aura_env.gf is pinned at 30 and Ghoul Frenzy is never
-- suggested. Scourge Strike gets Bone Shield's 1/1, so a build without Scourge
-- Strike is never told to press Death Strike in its place.
--
-- Swapped for a by-name lookup rather than corrected indexes. Guessing an index
-- has cost this project twice, a name cannot be off by seven, and the ranks that
-- coincide today stop being luck.
local UNHOLY_TALENTS = {
    ["GetTalentInfo(3,2)"] = 'NAG_335_Talent("Morbidity")',
    ["GetTalentInfo(3,14)"] = 'NAG_335_Talent("Bone Shield")',
    ["GetTalentInfo(3,18)"] = 'NAG_335_Talent("Improved Unholy Presence")',
    ["GetTalentInfo(3,25)"] = 'NAG_335_Talent("Ghoul Frenzy")',
    ["GetTalentInfo(3,26)"] = 'NAG_335_Talent("Scourge Strike")',
}

-- 5 in the init, 2 in trigger 5 (Morbidity, Ghoul Frenzy) and 2 in trigger 10
-- (Improved Unholy Presence, Scourge Strike), which re-read them on talent
-- change. The markers cannot overlap: "GetTalentInfo(3,2)" does not match inside
-- "GetTalentInfo(3,25)" because of the closing paren.
local UNHOLY_TALENT_SITES = 9

local function untalent(a)
    local n = 0
    local function fix(s)
        for from, to in pairs(UNHOLY_TALENTS) do
            local at = s:find(from, 1, true)
            while at do
                s = s:sub(1, at - 1) .. to .. s:sub(at + #from)
                n = n + 1
                at = s:find(from, at + #to, true)
            end
        end
        return s
    end
    a.actions.init.custom = fix(a.actions.init.custom)
    for _, trigger in ipairs({ 5, 10 }) do
        a.triggers[trigger].trigger.custom = fix(a.triggers[trigger].trigger.custom)
    end
    assert(n == UNHOLY_TALENT_SITES, "NAG import patch: expected "
        .. UNHOLY_TALENT_SITES .. " hardcoded unholy talent indexes, found " .. n)
end

-- Frost's own GetTalentInfo(3,5) is left alone. It sets aura_env.subUH, which
-- gates a lot of the frost engine, and index 5 is Morbidity here — a talent no
-- frost build takes, so subUH reads false. That is the right answer for the
-- frost sub-blood build this project tests, and the wrong one for sub-unholy:
-- latent, not absent. What Fonsas meant by it cannot be read off the code:
-- both frost subspecs take Virulence, and the marker for the deep-unholy one
-- could be Necrosis, Epidemic or Ravenous Dead. Guessing it would be the third
-- time a talent index cost this project a session. Frost's trigger 5 carries
-- dead copies of the Morbidity and Ghoul Frenzy reads, which frost never uses.

-- The keybind of the suggested spell, in the icon's top-right corner. NAG has no
-- text for this and every icon aura ships its customText slot empty, so it is a
-- subtext with %c plus one function, added to all of them at once rather than
-- listed per spell: the shim answers off the region's live texture, so an aura
-- whose icon changes per suggestion stays right. The subtext itself draws
-- nothing: the shim puts the key on the icon's frame so a covered icon's key is
-- covered too (see NAG_335_Bind), and %c is only how it gets called.
--
-- text_anchorPoint, not anchor_point: the export is internalVersion 68 and
-- Modernize renames it on the way in (Modernize.lua:2084, "< 80").
-- Every icon that survives DELETE. A count, so a future upstream (there is
-- none, it is frozen) or a widened DELETE cannot silently halve it.
local HOTKEY_ICONS = 84

local HOTKEY_TEXT = "function() return NAG_335_Bind(aura_env.region) end"

local function hotkey(a)
    if a.regionType ~= "icon" then return 0 end
    assert(not a.customText, "NAG import patch: '" .. a.id
        .. "' already has a custom text function")
    a.customText = HOTKEY_TEXT
    a.subRegions[#a.subRegions + 1] = {
        type = "subtext",
        text_text = "%c",
        text_anchorPoint = "INNER_TOPRIGHT",
        text_selfPoint = "AUTO",
        text_color = { 1, 1, 1, 1 },
        text_font = "Friz Quadrata TT",
        text_fontSize = 10,
        text_fontType = "OUTLINE",
        text_justify = "RIGHT",
        text_automaticWidth = "Auto",
        text_fixedWidth = 64,
        text_wordWrap = "WordWrap",
        text_shadowColor = { 0, 0, 0, 1 },
        text_shadowXOffset = 1,
        text_shadowYOffset = -1,
        text_visible = true,
        rotateText = "NONE",
    }
    return 1
end

local EDITS = {
    -- Upstream shows the two highest-priority AoE icons at once, best action
    -- anchored right and runner-up to its left. One suggestion at a time matches
    -- the single-target display, which is what this project is judged against.
    -- ponytail: preference, not a compat fix. Set it back to 2 here rather than
    -- in /wa, or the next /nagimport overwrites you.
    ["Frost AOE 5"] = function(a)
        assert(a.limit == 2 and a.useLimit,
            "NAG import patch: Frost AOE 5 no longer shows two icons")
        a.limit = 1
    end,

    -- The Frost Strike glyph is found by its rune's FileDataID, which this
    -- client gives as a path: FS waited for 40 RP instead of 32 with the glyph.
    -- NAG_335_GlyphSocketInfo is in patches/classic.lua.
    ["Rotation manager - frost"] = function(a)
        manager(a, 8)
        a.actions.init.custom = replace(a.actions.init.custom, "GetGlyphSocketInfo(i)",
            "NAG_335_GlyphSocketInfo(i)", "glyph rune")
    end,

    -- Unholy carries the same three defects, byte-for-byte: the same rune
    -- handler, the same UnitAura destructure (three call sites here — target,
    -- player and pet), the same trigger 3 signature. Only the trigger asking for
    -- the equipment event differs. The 2H unholy manager has them too and is not
    -- patched: it ships use_never = true, so it cannot load. (issue 0011)
    ["Rotation manager - unholy + SS builds"] = function(a)
        manager(a, 10)
        untalent(a)
    end,

    -- Blood DPS has the same phantom-rune handler and can load (unlike 2H
    -- unholy). Only the rune guard: its other defects are untested.
    ["Rotation manager - Blood DPS"] = function(a)
        a.triggers[2].trigger.custom = replace(a.triggers[2].trigger.custom,
            'if event == "RUNE_POWER_UPDATE" and rune then',
            'if event == "RUNE_POWER_UPDATE" and rune and aura_env.runes[rune] then',
            "blood rune guard")
    end,

    -- Deathbringer's Will and its heroic/off-set siblings. (issue 0008)
    ["DC/DV 2 2"] = function(a)
        local t = a.triggers[2].trigger
        assert(t.custom:find("ItemLocation", 1, true),
            "NAG import patch: DC/DV trigger 2 no longer uses ItemLocation")
        t.events = replace(t.events, "PLAYER_EQUIPMENT_CHANGED",
            "UNIT_INVENTORY_CHANGED", "DC/DV equipment event")
        t.custom = trinketTrigger([[
    for _, id in ipairs({47303, 47464, 47115, 47131}) do
        if a == id or b == id then return true end
    end
    return false]])
    end,

    -- Darkmoon Card, whichever one the aura's own init picked.
    ["DMC bar 2 2"] = function(a)
        local t = a.triggers[2].trigger
        assert(t.custom:find("ItemLocation", 1, true),
            "NAG import patch: DMC trigger 2 no longer uses ItemLocation")
        t.events = replace(t.events, "PLAYER_EQUIPMENT_CHANGED",
            "UNIT_INVENTORY_CHANGED", "DMC equipment event")
        t.custom = trinketTrigger([[
    return a == aura_env.itemId or b == aura_env.itemId]])
    end,
}

local function apply(t)
    assert(type(t) == "table" and type(t.d) == "table" and type(t.c) == "table",
        "NAG import patch: expected a decoded WeakAuras export")

    local seen, kept, exact, keys = {}, {}, 0, 0
    for _, aura in ipairs(t.c) do
        seen[aura.id] = true
        if not DELETE[aura.id] then
            kept[#kept + 1] = aura
            exact = exact + unexact(aura)
            if REGATE[aura.id] then regate(aura, REGATE[aura.id]) end
            if EDITS[aura.id] then EDITS[aura.id](aura) end
            keys = keys + hotkey(aura)
        end
    end
    t.c = kept
    assert(exact == EXACT_SPELL_TRIGGERS, "NAG import patch: expected "
        .. EXACT_SPELL_TRIGGERS .. " exact-spell-ID cooldown triggers, found "
        .. exact)
    assert(keys == HOTKEY_ICONS, "NAG import patch: expected " .. HOTKEY_ICONS
        .. " icons to take a keybind overlay, found " .. keys)

    -- Upstream parks the whole display at screen centre, 150px down, which on
    -- this setup sits under the character. Everything inside is anchored to the
    -- root group's region -- AnchorFrame resolves a child's SCREEN anchor to its
    -- parent -- so moving the root moves the lot.
    -- ponytail: preference, not a compat fix. Same deal as Frost AOE 5's limit:
    -- change it here, not in /wa, or the next /nagimport overwrites you.
    t.d.xOffset, t.d.yOffset = 35, -20

    -- The export is v2000, so WeakAuras.Import trusts controlledChildren as
    -- given rather than rebuilding it from the child list. Left alone it would
    -- still name the deleted auras.
    local groups = { t.d }
    for _, aura in ipairs(kept) do groups[#groups + 1] = aura end
    for _, group in ipairs(groups) do
        if group.controlledChildren then
            local list = {}
            for _, id in ipairs(group.controlledChildren) do
                if not DELETE[id] then list[#list + 1] = id end
            end
            group.controlledChildren = list
        end
    end

    for _, set in ipairs({ DELETE, EDITS, REGATE }) do
        for id in pairs(set) do
            assert(seen[id], "NAG import patch: '" .. id
                .. "' is not in this export")
        end
    end
    return t
end

NAG_ImportPatch = {
    apply = apply,
    unitAuraWrapper = UNITAURA_WRAPPER,
    deleted = DELETE,
    regated = REGATE,
    exactSpellTriggers = EXACT_SPELL_TRIGGERS,
    hotkeyIcons = HOTKEY_ICONS,
}
