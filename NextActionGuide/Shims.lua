-- Shims the APIs WeakAuras written for Wrath Classic expect but 3.3.5a lacks.
-- Global on purpose: an aura's sandbox falls through to _G (AuraEnvironment.lua:590).
-- ponytail: defines only what is missing; a real client API always wins.

if not C_Timer then
    local timers, pending = {}, {}

    local ticker = {}
    ticker.__index = ticker
    function ticker:Cancel() self.cancelled = true end
    function ticker:IsCancelled() return self.cancelled == true end

    local function schedule(duration, callback, repeating)
        local t = setmetatable({
            at = GetTime() + duration,
            duration = duration,
            callback = callback,
            repeating = repeating,
        }, ticker)
        -- queued, not inserted: a callback may schedule while we iterate
        pending[#pending + 1] = t
        return t
    end

    CreateFrame("Frame"):SetScript("OnUpdate", function()
        local now = GetTime()
        while #pending > 0 do
            timers[#timers + 1] = table.remove(pending)
        end
        for i = #timers, 1, -1 do
            local t = timers[i]
            if t.cancelled then
                table.remove(timers, i)
            elseif now >= t.at then
                if t.repeating then
                    -- ponytail: re-arm from now, never catch up. A stalled frame
                    -- must not run the 41KB rotation engine several times over.
                    t.at = now + t.duration
                else
                    table.remove(timers, i)
                end
                local ok, err = pcall(t.callback)
                if not ok then geterrorhandler()(err) end
            end
        end
    end)

    C_Timer = {
        After = function(duration, callback) schedule(duration, callback, false) end,
        NewTimer = function(duration, callback) return schedule(duration, callback, false) end,
        -- ponytail: no iteration limit, nothing in NAG passes one
        NewTicker = function(duration, callback) return schedule(duration, callback, true) end,
    }
end

if not GetHitModifier then
    -- Retail returns bonus hit % from talents/auras, i.e. everything not
    -- coming from hit rating. NAG adds it to GetCombatRatingBonus(CR_HIT_MELEE)
    -- to decide aura_env.desyncFlag.
    -- ponytail: 0, not a talent scan. Under-reporting hit only ever turns the
    -- desync rotation off, which is the safe direction. If a capped DK wants it
    -- back, they lower the hitRating threshold in the aura's own config.
    -- Upgrade path: read Nerves of Cold Steel, GetTalentInfo(2, 8), 1% per rank
    -- and one-hand only.
    GetHitModifier = function() return 0 end
end

-- Haste %, which Wrath Classic guides call and 3.3.5a lacks (seen: all three
-- nil on wotlk5). Used by fonsas_dk, zwox_mm/zwox_survival, zwox_feral_tank.
-- ponytail: rating only; Bloodlust, Icy Talons, presences and other haste
-- buffs are missed, so these read low. Upgrade path: scan the player's auras.
local function hasteFrom(rating)
    return function() return GetCombatRatingBonus(rating) end
end
GetMeleeHaste = GetMeleeHaste or hasteFrom(CR_HASTE_MELEE)
GetRangedHaste = GetRangedHaste or hasteFrom(CR_HASTE_RANGED)
UnitSpellHaste = UnitSpellHaste or hasteFrom(CR_HASTE_SPELL)  -- ponytail: the unit is always the player

if WeakAuras and not WeakAuras.IsClassicEra then
    -- NAG uses this solely as "does this client have boss1-5 unit tokens".
    -- 3.3.5a does not, so true is the right answer even though 3.3.5 is not
    -- Classic Era. Returning false injects five phantom units into the scan.
    WeakAuras.IsClassicEra = function() return true end
end

if WeakAuras and not WeakAuras.IsClassic then
    -- Same question, older name: Mirash's druid asks it before adding boss1-5
    -- to its time-to-die scan.
    WeakAuras.IsClassic = function() return true end
end

if not GetSpellPowerCost then
    -- Legion API; WasPerfect's feral reads GetSpellPowerCost(id)[1].cost.
    -- Here the cost is GetSpellInfo's slot 4 and the power type its slot 6.
    function GetSpellPowerCost(spell)
        local name, _, _, cost, _, powerType = GetSpellInfo(spell)
        if not name then return {} end
        return { { type = powerType, cost = cost, minCost = cost } }
    end
end

if not C_Map then
    -- The unholy rotation compares GetBestMapForUnit("player") to 1423 in ten
    -- places, and every one of them is the author's own test-zone switch: it
    -- pins time-to-die at 30s, suggests Ghoul Frenzy regardless of how long the
    -- target will live, marks the fight as an encounter, and whispers DnD-drift
    -- statistics. 3.3.5a has no uiMapIDs and none of that branch is wanted here,
    -- so the shim only has to answer something that is not 1423.
    -- ponytail: a constant, not a map table. Ten call sites, one comparison.
    C_Map = { GetBestMapForUnit = function() return 0 end }
end

-- NAG was exported from WotLK Classic 3.4.3, where an icon can be a numeric
-- fileID. 3.3.5a has no fileIDs: SetTexture(135771) is read as SetTexture(r,g,b),
-- clamps to (1, 0, 0) and paints the icon solid red. 99 of the 138 auras carry
-- one, but they collapse to 32 distinct values.
--
-- Mapped to spell IDs rather than icon paths, and resolved through GetSpellInfo
-- at draw time, so the client supplies the artwork and a typo here shows up as a
-- recognisably wrong spell instead of a plausible-looking wrong file name.
-- Every other guide brings its own fileID -> icon path table, resolved offline
-- from the community listfile by tools/add_guide.py, and registers it through
-- NAG_335_AddIcons. A fileID nobody mapped draws a question mark, not red.
-- ponytail: hooks the shared Texture metatable, which is global. Safe because
-- only a lone number above 1 is touched, and on this client that is never a
-- colour: a real colour call passes three or four values in 0..1. Verify the
-- table with /nagicons.
do
    local FILEID_TO_SPELL = {
        [134228] = 57330,  -- Horn of Winter
        [135771] = 51425,  -- Obliterate
        [237520] = 55268,  -- Frost Strike
        [135833] = 49184,  -- Howling Blast
        [237526] = 49909,  -- Icy Touch
        [237519] = 49921,  -- Plague Strike
        [135772] = 49930,  -- Blood Strike
        [237513] = 49941,  -- Blood Boil
        [136182] = 50842,  -- Pestilence
        [136144] = 49938,  -- Death and Decay
        [136145] = 49895,  -- Death Coil
        [237517] = 49924,  -- Death Strike
        [237530] = 55271,  -- Scourge Strike
        [132388] = 51271,  -- Unbreakable Armor
        [132152] = 63560,  -- Ghoul Frenzy
        [132728] = 49222,  -- Bone Shield
        [136119] = 46584,  -- Raise Dead
        [237511] = 42650,  -- Army of the Dead
        [135372] = 47568,  -- Empower Rune Weapon
        [135277] = 49028,  -- Dancing Rune Weapon
        [135770] = 48266,  -- Blood Presence
        [135775] = 48265,  -- Unholy Presence
        [135675] = 55050,  -- Heart Strike
        [237512] = 49016,  -- Unholy Frenzy
        [132182] = 49206,  -- Summon Gargoyle
        [237514] = 55078,  -- Blood Plague
        [237522] = 55095,  -- Frost Fever
        [237515] = 45529,  -- Blood Tap
        -- Unidentified. They sit on trinket bars and decorative textures, not on
        -- rotation icons, so a question mark is an acceptable ceiling.
        [237166] = false,  -- trinket bars (DMC, DC/DV, FC, Vir, BZ)
        [134149] = false,
        [135946] = false,
        [341221] = false,
    }

    local QUESTION_MARK = "Interface\\Icons\\INV_Misc_QuestionMark"
    local resolved, paths, unmapped = {}, {}, {}

    function NAG_335_AddIcons(map)
        for fileID, path in pairs(map) do paths[fileID] = path end
    end

    local function pathFor(fileID)
        local path = resolved[fileID]
        if path == nil then
            local spell = FILEID_TO_SPELL[fileID]
            path = spell and select(3, GetSpellInfo(spell)) or paths[fileID]
            if not path then
                unmapped[fileID] = true
                path = QUESTION_MARK
            end
            resolved[fileID] = path
        end
        return path
    end

    local texture = UIParent:CreateTexture()
    local meta = getmetatable(texture).__index
    local SetTexture = meta.SetTexture
    meta.SetTexture = function(self, arg, ...)
        if type(arg) == "number" and arg > 1 and select("#", ...) == 0 then
            return SetTexture(self, pathFor(arg))
        end
        return SetTexture(self, arg, ...)
    end

    SLASH_NAGICONS1 = "/nagicons"
    SlashCmdList.NAGICONS = function()
        for fileID in pairs(FILEID_TO_SPELL) do
            print(("|T%s:20|t  %d -> %s"):format(pathFor(fileID), fileID,
                pathFor(fileID)))
        end
        local n = 0
        for _ in pairs(paths) do n = n + 1 end
        print(n .. " more fileIDs come from the guides' own icon tables")
        for fileID in pairs(unmapped) do
            print(("|T%s:20|t  %d drew a question mark: map it in its guide")
                :format(QUESTION_MARK, fileID))
        end
    end
end

-- AuraUtil arrived after 3.3.5a. Classic auras call FindAuraByName and FindAura
-- and read the answer in Classic's UnitAura order, which has no rank, so the
-- shim drops it: name, icon, count, debuffType, duration, expirationTime,
-- source, isStealable, (consolidate), spellId.
-- ponytail: scans 40 slots per call, which is what Blizzard's own did.
if not AuraUtil then
    local function find(predicate, unit, filter, a1, a2, a3)
        for i = 1, 40 do
            local name, _, icon, count, debuffType, duration, expirationTime,
                source, isStealable, consolidate, spellId = UnitAura(unit, i, filter)
            if not name then return end
            if predicate(a1, a2, a3, name, icon, count, debuffType, duration,
                expirationTime, source, isStealable, consolidate, spellId) then
                return name, icon, count, debuffType, duration, expirationTime,
                    source, isStealable, consolidate, spellId
            end
        end
    end
    AuraUtil = {
        FindAura = find,
        FindAuraByName = function(name, unit, filter)
            return find(function(want, _, _, n) return n == want end,
                unit, filter, name)
        end,
    }
end

-- The keybind of the suggested spell, drawn in the icon's top-left corner.
--
-- The lookup is a texture match: every rotation icon shows the spell's icon, and
-- so does whichever button holds that spell, so the button's artwork is the
-- join. No spell IDs to keep in step with the table above, no slot -> binding
-- command mapping to get wrong per bar addon, and a #showtooltip macro resolves
-- to the spell's own icon and matches for free. A macro with its own artwork
-- does not match and the icon simply draws bare, which is the asked-for
-- fallback.
--
-- The region is passed rather than a spell, because the rotation manager swaps
-- its own texture per suggestion: anything baked in at import time would name
-- whichever action shipped as that aura's default icon.
--
-- ponytail: scans button frames by name, stock bars and ElvUI's ten. Another
-- bar addon needs its prefix added here. The key text is read off the button's
-- own hotkey string rather than GetBindingKey, so it reads exactly what the bar
-- shows, abbreviations and all.
do
    local PREFIXES = {
        "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
        "MultiBarRightButton", "MultiBarLeftButton",
    }
    for bar = 1, 10 do
        PREFIXES[#PREFIXES + 1] = "ElvUI_Bar" .. bar .. "Button"
    end

    local binds, stale = {}, true

    local function rebuild()
        wipe(binds)
        for _, prefix in ipairs(PREFIXES) do
            for i = 1, 12 do
                local name = prefix .. i
                local button = _G[name]
                if button then
                    local icon = button.icon or _G[name .. "Icon"]
                    local hotkey = button.HotKey or _G[name .. "HotKey"]
                    local path = icon and icon:GetTexture()
                    local key = hotkey and hotkey:GetText()
                    -- RANGE_INDICATOR is what a bar prints when a button has no
                    -- binding at all.
                    if path and key and key ~= "" and key ~= RANGE_INDICATOR then
                        binds[path:lower()] = key
                    end
                end
            end
        end
        stale = false
    end

    -- The key is drawn on the icon's own frame, not returned to the %c subtext.
    -- Unholy stacks auras on one spot — Death Coil shows over the rune action
    -- underneath — and this WeakAuras gives siblings one frame level with every
    -- subtext a level above it, so the covered icon's key drew over Death Coil.
    -- A font string on the region is covered along with its icon. The subtext
    -- stays only as the hook that calls this on every state update.
    function NAG_335_Bind(region)
        if stale then rebuild() end
        local icon = region and region.icon
        if not icon then return "" end
        local key = region.nagKey
        if not key then
            key = region:CreateFontString(nil, "OVERLAY")
            key:SetFont(STANDARD_TEXT_FONT, 14, "OUTLINE")
            key:SetPoint("TOPLEFT", icon, "TOPLEFT", -2, -2)
            region.nagKey = key
        end
        local path = icon:GetTexture()
        key:SetText(path and binds[path:lower()] or "")
        return ""
    end

    local f = CreateFrame("Frame")
    f:SetScript("OnEvent", function() stale = true end)
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "UPDATE_BINDINGS",
        "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED",
        "ACTIONBAR_HIDEGRID" }) do
        f:RegisterEvent(event)
    end

    SLASH_NAGBINDS1 = "/nagbinds"
    SlashCmdList.NAGBINDS = function()
        rebuild()
        local n = 0
        for path, key in pairs(binds) do
            n = n + 1
            print(("|T%s:20|t  %s"):format(path, key))
        end
        print(n .. " bound buttons found")
    end
end

-- ponytail: diagnostics for issue 0005, restored — the definition of done still
-- wants one hand-checked GetRuneCooldown dump. Delete once that is signed off;
-- nothing above depends on it.
do
    local watching = false

    local function dump()
        -- 1..8, not 1..6: this client fires RUNE_POWER_UPDATE for 7 and 8.
        for i = 1, 8 do
            local start, duration, ready = GetRuneCooldown(i)
            -- GetRuneType returns nothing at all for phantom slots, so it needs
            -- a local: tostring() with zero arguments is an error, not nil.
            local runeType = GetRuneType(i)
            print(("rune %d  type=%s  start=%s  dur=%s  ready=%s"):format(
                i, tostring(runeType), tostring(start), tostring(duration),
                tostring(ready)))
        end
    end

    -- 'Rotation manager - frost' trigger 2 dies on aura_env.runes[rune], so the
    -- type of rune matters as much as its value.
    local f = CreateFrame("Frame")
    f:SetScript("OnEvent", function(_, event, rune, status)
        if watching then
            print(("%s  rune=%s (%s)  status=%s (%s)"):format(
                event, tostring(rune), type(rune), tostring(status), type(status)))
        end
    end)
    f:RegisterEvent("RUNE_POWER_UPDATE")
    f:RegisterEvent("RUNE_TYPE_UPDATE")

    SLASH_NAGRUNES1 = "/nagrunes"
    SlashCmdList.NAGRUNES = function(arg)
        if arg == "watch" then
            watching = not watching
            print("nagrunes watch: " .. tostring(watching))
        else
            dump()
        end
    end
end

-- Which talent a load gate names is the one thing about it that cannot be read
-- off the export: the index is (tab - 1) * 40 + n and nothing carries the name.
-- Guessing it has cost this project twice — 48 turned out to be Lichborne, which
-- no frost build takes, and fifteen auras loaded for nobody in total silence.
-- It also settles what NAG's own GetTalentInfo(tab, index) calls resolve to --
-- see NAG_335_Talent above. Prints all three trees, ~90 lines, into the
-- scrollback.
-- ponytail: no filtering. Run once, read it, never think about it again.
SLASH_NAGTALENTS1 = "/nagtalents"
SlashCmdList.NAGTALENTS = function()
    for tab = 1, GetNumTalentTabs() do
        local tree = GetTalentTabInfo(tab)
        for n = 1, GetNumTalents(tab) do
            local name, _, _, _, rank, maxRank = GetTalentInfo(tab, n)
            print(string.format("%d  %s: %s %d/%d",
                (tab - 1) * 40 + n, tree, name or "?", rank or 0, maxRank or 0))
        end
    end
end

-- GetTalentInfo by name, returning exactly what GetTalentInfo returns so a call
-- site swaps in place. NAG hardcodes (tab, index) pairs and every unholy one is
-- wrong here: it asks tab 3 index 25 for Ghoul Frenzy and gets Crypt Fever,
-- index 26 for Scourge Strike and gets Bone Shield. Fonsas hit this too --
-- there is a commented-out loop in the unholy init that walks all three trees
-- looking for nameTalent == "Scourge Strike".
--
-- A talent's position never changes, only its rank, so the map is built once.
-- Unknown name returns rank 0 rather than nil, because the call sites do
-- arithmetic on it (30 - 5 * currRank).
--
-- ponytail: English names, matching the client. Localising would mean shipping
-- a name table per locale for a client that only ever runs enUS here.
do
    local slot
    function NAG_335_Talent(name)
        if not slot then
            slot = {}
            for tab = 1, GetNumTalentTabs() do
                for n = 1, GetNumTalents(tab) do
                    local found = GetTalentInfo(tab, n)
                    if found then slot[found] = { tab, n } end
                end
            end
        end
        local at = slot[name]
        if not at then return name, nil, nil, nil, 0, 0 end
        return GetTalentInfo(at[1], at[2])
    end
end

-- UNIT_SPELLCAST_SUCCEEDED on this client is (unit, spellName, rank, lineID) --
-- no spell ID in the payload at all, where 3.4.3 sends (unit, castGUID,
-- spellID). Every rotation manager reads slot 3 as the spell ID, so nothing they
-- track by casting was ever recognised. ImportPatch.lua rewrites trigger 3 to
-- ask this instead; the aura sandbox falls through to _G, so a global is all it
-- takes (ADR 0001).
--
-- The spellbook is the only offline name+rank -> ID table on this client:
-- GetSpellLink returns a |Hspell:ID| hyperlink for a book slot. Built on first
-- use rather than at load, because the book is not populated when addons load.
--
-- ponytail: highest known rank only, which is what the spellbook lists and what
-- an action bar casts. Deliberately casting a downranked spell returns 0, i.e.
-- exactly the "unrecognised cast" the managers already tolerate.
do
    local ids
    function NAG_335_SpellID(name, rank)
        if not name then return 0 end
        if not ids then
            ids = {}
            for tab = 1, GetNumSpellTabs() do
                local _, _, offset, count = GetSpellTabInfo(tab)
                for slot = offset + 1, offset + count do
                    local n, r = GetSpellInfo(slot, "spell")
                    local link = GetSpellLink(slot, "spell")
                    local id = link and tonumber(link:match("spell:(%d+)"))
                    if n and id then ids[n .. "|" .. (r or "")] = id end
                end
            end
        end
        return ids[name .. "|" .. (rank or "")] or 0
    end

    local f = CreateFrame("Frame")
    f:SetScript("OnEvent", function() ids = nil end)
    f:RegisterEvent("SPELLS_CHANGED")
end

-- Two questions this project keeps having to answer from a screenshot of chat:
-- did /nagimport actually run with the current patches/fonsas.lua, and what does
-- this client really put in UNIT_SPELLCAST_SUCCEEDED. The patched auras live in
-- WeakAurasSaved, not in this addon, so a fresh .toc version proves nothing
-- about the rotation that is running.
--
-- With no argument it prints trigger 3's first line for every rotation manager
-- WeakAuras has saved. Patched reads '_rank, _lineID, a3'; unpatched reads
-- 'a1, a2, a3' and means the group was never deleted and re-imported.
--
-- '/nagcast on' then logs every spellcast the player lands, all five payload
-- slots, so the arg positions are read off the client instead of assumed.
-- ponytail: prints, no capture buffer. Read it in chat, turn it off.
do
    local logger
    SLASH_NAGCAST1 = "/nagcast"
    SlashCmdList.NAGCAST = function(arg)
        if arg == "on" or arg == "off" then
            if not logger then
                logger = CreateFrame("Frame")
                logger:SetScript("OnEvent", function(_, _, unit, name, rank, ...)
                    if unit ~= "player" then return end
                    print("NAG cast:", name, rank, ...,
                        "-> id " .. NAG_335_SpellID(name, rank))
                end)
            end
            if arg == "on" then
                logger:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
            else
                logger:UnregisterAllEvents()
            end
            print("NAG cast log: " .. arg)
            return
        end
        for id, d in pairs(WeakAurasSaved and WeakAurasSaved.displays or {}) do
            if id:find("Rotation manager", 1, true) then
                local t = d.triggers and d.triggers[3] and d.triggers[3].trigger
                local line = t and t.custom and t.custom:match("^[^\n]*")
                -- Which manager is live matters as much as whether it is
                -- patched: only one may be, and the icon set is shared, so a
                -- second one running turns the suggestion into a fight.
                print(id .. "  |  "
                    .. (WeakAuras.IsAuraLoaded(id) and "LOADED" or "not loaded")
                    .. "  |  " .. (line or "no trigger 3 custom"))
            end
        end
    end
end

-- The .toc Version is the only version marker; this echoes it so a screenshot
-- of chat says which build is loaded. Bump the .toc on every change.
-- On PLAYER_LOGIN, not at load: ElvUI rebuilds the chat frames after addons
-- load and eats anything printed before that. /reload does not re-read the
-- .toc, so the version shown is the one from the last full client start.
do
    local f = CreateFrame("Frame")
    f:SetScript("OnEvent", function()
        print(("Next Action Guide 3.3.5a v%s loaded"):format(
            GetAddOnMetadata("NextActionGuide", "Version") or "?"))
    end)
    f:RegisterEvent("PLAYER_LOGIN")
end
