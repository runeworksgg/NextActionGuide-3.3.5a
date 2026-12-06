-- Every guide's custom Lua in a fake 3.3.5a client. Run from the repo root:
--
--   lua tests/test_smoke.lua [-v] [key ...]
--
-- Each guide is loaded as /nagimport hands it to WeakAuras (decoded, then its
-- own patch). Every aura's init, custom triggers and untriggers, overlay, text
-- and condition functions then run for a few passes in a sandbox shaped like
-- the backport's (AuraEnvironment.lua): one shared env per guide, pcall and
-- friends blocked, events delivered with 3.3.5a payloads. Per guide it prints
--
--   error <slot>:<line>: <msg> (xN)  a Lua error BugSack would show, in N auras
--   undefined X                      a global it read that neither this client,
--                                    Shims.lua nor the guide ever defines (a
--                                    guarded `X and X()` counts too)
--   event E never fires              a custom trigger waits for an event 3.3.5a
--                                    lacks and nothing in the guide sends
--   bare CLEU                        COMBAT_LOG_EVENT_UNFILTERED with no subevent
--                                    registers nothing (PORTING.md)
--
-- It catches "this guide throws or is half-dead", not "the advice is bad".
-- KNOWN pins today's findings: the test fails when a guide's line changes, so
-- a new break shows up, and so does a fix (then update KNOWN).
--
-- ponytail: one fixed world (in combat, a hostile target, the player mid-cast,
-- one buff and one debuff up, every by-name aura lookup a hit). Branches that
-- world never reaches go unrun, and its answers are plausible, not real.

local H = dofile((arg and arg[0] or ""):match("^(.-)[^/\\]*$") .. "fonsas_harness.lua")
local ADDON = H.ROOT .. "/NextActionGuide/"
local unpack = unpack or table.unpack

-- Today's findings, exactly as printed. A guide not listed must print ok.
local KNOWN = {
    -- ENCOUNTER_START/END do not exist here (CATALOG)
    bq_shadow = "event ENCOUNTER_END never fires; event ENCOUNTER_START never fires",
    -- guarded `GetSpellHitModifier and ...`: harmless
    doubtmyrotation_enhancement = "undefined GetSpellHitModifier",
    -- trigger:3 is runes[7] in the Blood DPS and 2H unholy (Outdated) managers: patches/fonsas.lua
    -- guards the phantom rune only in frost and unholy. pesDrop is the author's typo.
    fonsas_dk = "error trigger:3: attempt to index a nil value (field '?') (x2); event ENCOUNTER_END never fires; event ENCOUNTER_START never fires; event PLAYER_AURAS_CHANGED never fires; event fonsas_BP2 never fires; event fonsas_DC3 never fires; event fonsas_UA_solo never fires; undefined pesDrop",
    jiw_warlock = "event ENCOUNTER_END never fires; event ENCOUNTER_START never fires",
    -- bare CLEU (CATALOG); "UNIT" is a stray token in the events list
    kira_balance = "bare CLEU; event UNIT never fires",
    kira_demo = "bare CLEU; event UNIT never fires",
    kira_fury = "bare CLEU; event UNIT never fires",
    kira_mm = "bare CLEU; event UNIT never fires",
    kira_unholy = "bare CLEU; event UNIT never fires",
    -- mirash_*: GetCVar("SpellQueueWindow")/1000 every frame, and this client has no such CVar
    mirash_dk = "error trigger:5: attempt to perform arithmetic on a nil value (x39)",
    -- the druid's init also calls WeakAuras.IsClassic(), which the backport does not have
    mirash_druid = "error init:7: attempt to call a nil value (field 'IsClassic'); error trigger:5: attempt to perform arithmetic on a nil value (x21); undefined WeakAuras.IsClassic",
    mirash_warrior = "error trigger:5: attempt to perform arithmetic on a nil value (x60)",
    -- nothing in the guide sends TP_ROT_RANGE
    tednug_mm = "event TP_ROT_RANGE never fires",
    tednug_mm_weave = "event TP_ROT_RANGE never fires",
    -- GetSpellPowerCost is Legion+; `o` is a typo for 0
    wasperfect_feral = "error init:122: attempt to call a nil value (global 'GetSpellPowerCost') (x2); undefined GetSpellPowerCost; undefined o",
    -- select(5, UnitCastingInfo())/1000 reads the texture here (CATALOG)
    zwox_mm = "error customDuration:11: attempt to div a 'string' with a 'number'; error trigger:15: attempt to perform arithmetic on a nil value (field 'expT0')",
    zwox_survival = "error customDuration:11: attempt to div a 'string' with a 'number'; error trigger:15: attempt to perform arithmetic on a nil value (field 'expT0')",
}

local verbose, only = false, nil
for _, a in ipairs(arg or {}) do
    if a == "-v" then verbose = true else only = only or {}; only[a] = true end
end

-- --- the guides, as /nagimport sees them ---------------------------------------

SlashCmdList, NAG_335_AddIcons = {}, function() end
dofile(ADDON .. "Import.lua")
local toc = io.open(ADDON .. "NextActionGuide.toc"):read("*a")
for path in toc:gmatch("(patches\\[%w_]+%.lua)") do dofile(ADDON .. path:gsub("\\", "/")) end
for path in toc:gmatch("(auras\\[%w_]+%.lua)") do dofile(ADDON .. path:gsub("\\", "/")) end
local guides, keys = {}, {}
for _, g in ipairs(NextActionGuide.list) do
    if not only or only[g.key] then guides[#guides + 1] = g; keys[#keys + 1] = g.key end
end
table.sort(guides, function(a, b) return a.key < b.key end)
local decoded = H.decode(unpack(keys))

-- --- the fake client --------------------------------------------------------------

-- Events this client fires, of those any guide or the shims register.
-- ponytail: a list, not the client's; an event added here must exist on 3.3.5a.
local EVENTS = {}
for e in ([[ACTIONBAR_HIDEGRID ACTIONBAR_PAGE_CHANGED ACTIONBAR_SLOT_CHANGED
    ACTIVE_TALENT_GROUP_CHANGED CHARACTER_POINTS_CHANGED COMBAT_LOG_EVENT_UNFILTERED
    CURRENT_SPELL_CAST_CHANGED LEARNED_SPELL_IN_TAB PLAYER_ENTER_COMBAT PLAYER_ENTERING_WORLD
    PLAYER_LEAVE_COMBAT PLAYER_LEVEL_UP PLAYER_LOGIN PLAYER_REGEN_DISABLED PLAYER_REGEN_ENABLED
    PLAYER_TALENT_UPDATE PLAYER_TARGET_CHANGED PLAYER_TOTEM_UPDATE RUNE_POWER_UPDATE
    RUNE_TYPE_UPDATE SPELLS_CHANGED UNIT_ATTACK_SPEED UNIT_AURA UNIT_ENERGY
    UNIT_INVENTORY_CHANGED UNIT_MANA UNIT_RAGE UNIT_RUNIC_POWER UNIT_SPELLCAST_CHANNEL_START
    UNIT_SPELLCAST_CHANNEL_STOP UNIT_SPELLCAST_CHANNEL_UPDATE UNIT_SPELLCAST_DELAYED
    UNIT_SPELLCAST_FAILED UNIT_SPELLCAST_INTERRUPTED UNIT_SPELLCAST_INTERRUPTIBLE
    UNIT_SPELLCAST_NOT_INTERRUPTIBLE UNIT_SPELLCAST_SENT UNIT_SPELLCAST_START
    UNIT_SPELLCAST_STOP UNIT_SPELLCAST_SUCCEEDED UPDATE_BINDINGS
    UPDATE_SHAPESHIFT_FORM]]):gmatch("%S+") do EVENTS[#EVENTS + 1] = e; EVENTS[e] = true end

local SUBEVENTS = { "SPELL_CAST_START", "SPELL_CAST_SUCCESS", "SPELL_CAST_FAILED", "SPELL_AURA_APPLIED",
    "SPELL_AURA_REFRESH", "SPELL_AURA_REMOVED", "SPELL_DAMAGE", "SPELL_MISSED", "SPELL_SUMMON", "SWING_DAMAGE" }
local PG, TG = "0x0000000000000042", "0xF13000796F000123"   -- GUIDs are hex here

-- 3.3.5a payloads (PORTING.md): CLEU has no hideCaster or raidFlags, a cast
-- carries (unit, name, rank, lineID), and runes 7 and 8 are phantoms.
local function payloads(event, now)
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        local out = {}
        for i, sub in ipairs(SUBEVENTS) do
            local extra = sub:find("AURA") and "DEBUFF" or sub:find("MISSED") and "MISS"
                or sub:find("FAILED") and "Not yet recovered" or 1000
            out[i] = { now, sub, PG, "Player", 0x511, TG, "Target", 0x10a48, 1, "Spell1", 1, extra, 0, 1, 0, 0, 0 }
        end
        return out
    elseif event:find("^UNIT_SPELLCAST") then return { { "player", "Spell1", "Rank 1", 1 } }
    elseif event:find("^UNIT_") then return { { "player" }, { "target" } }
    elseif event == "RUNE_POWER_UPDATE" then return { { 1, false }, { 7, true } }
    end
    return { {} }
end

local function noop() end

-- Frames, textures, font strings: one permissive widget. A method nobody
-- defined is a no-op (WoW methods are CamelCase); any other missing field is nil.
local Widget = setmetatable({
    GetWidth = function() return 64 end, GetHeight = function() return 64 end,
    GetName = function(self) return self.name end, GetObjectType = function() return "Frame" end,
    IsShown = function() return true end, IsVisible = function() return true end,
    GetAlpha = function() return 1 end, GetText = function() return "" end,
    GetTexture = function() return "Interface\\Icons\\Spell1" end,
    SetScript = function(self, k, f) self.scripts[k] = f end,
    GetScript = function(self, k) return self.scripts[k] end,
    RegisterEvent = function(self, e)
        if not EVENTS[e] then error(('Attempt to register unknown event "%s"'):format(tostring(e)), 2) end
        self.events[e] = true
    end,
    UnregisterEvent = function(self, e) self.events[e] = nil end,
    UnregisterAllEvents = function(self) self.events = {} end,
}, { __index = function(_, k) if type(k) == "string" and k:match("^%u") then return noop end end })

local function client(w, guide)
    local C = {}
    local function widget(name)
        local f = setmetatable({ name = name, scripts = {}, events = {} }, { __index = Widget })
        w.frames[#w.frames + 1] = f
        if name then C[name] = f end
        return f
    end
    Widget.CreateTexture = function() return widget() end
    Widget.CreateFontString, Widget.CreateAnimationGroup = Widget.CreateTexture, Widget.CreateTexture
    Widget.GetParent = function() return C.UIParent end

    for k in ("assert error ipairs pairs next select tonumber tostring type setmetatable getmetatable "
        .. "rawget rawset rawequal string coroutine"):gmatch("%S+") do C[k] = _G[k] end
    -- WoW's Lua is 5.1 plus its own aliases
    C.unpack, C.print, C.pcall, C.xpcall = unpack, noop, pcall, xpcall   -- the sandbox blocks the last two
    C.table = setmetatable({ getn = function(t) return #t end }, { __index = table })
    C.math = setmetatable({ mod = math.fmod, pow = function(a, b) return a ^ b end }, { __index = math })
    C.os = { time = os.time, date = os.date, clock = os.clock, difftime = os.difftime }
    C.tinsert, C.tremove, C.sort, C.wipe = table.insert, table.remove, table.sort,
        function(t) for k in pairs(t) do t[k] = nil end return t end
    C.format, C.strfind, C.strmatch, C.strsub, C.strlen, C.strlower, C.strupper, C.gsub, C.strrep =
        string.format, string.find, string.match, string.sub, string.len, string.lower, string.upper,
        string.gsub, string.rep
    C.floor, C.ceil, C.abs, C.max, C.min, C.sqrt, C.random, C.mod =
        math.floor, math.ceil, math.abs, math.max, math.min, math.sqrt, math.random, math.fmod
    C.time, C.date = os.time, os.date
    C.strsplit = function(d, s)   -- ponytail: no piece limit
        local out, i, set = {}, 1, "[" .. d:gsub("%p", "%%%0") .. "]"
        while true do
            local a, b = s:find(set, i)
            if not a then out[#out + 1] = s:sub(i); return unpack(out) end
            out[#out + 1], i = s:sub(i, a - 1), b + 1
        end
    end
    C.strtrim = function(s) return (s:match("^%s*(.-)%s*$")) end
    C.tContains = function(t, v) for _, x in pairs(t) do if x == v then return 1 end end end
    C.debugprofilestop = function() return os.clock() * 1000 end
    C.geterrorhandler = function() return function(e) w.report("timer", e) end end

    -- 3.3.5a shapes: UnitAura and UnitCastingInfo have rank/subtext in slot 2,
    -- GetSpellInfo's cast time is slot 7, GetNetStats has three returns.
    local function aura(unit, i)
        if unit ~= "player" and unit ~= "target" then return end
        local name = type(i) == "string" and i or i == 1 and "Spell1"
        if name then return name, "Rank 1", "Interface\\Icons\\Spell1", 1, nil, 10, w.now + 5, "player", nil, nil, 1 end
    end
    local API = {
        GetTime = function() return w.now end,
        UnitAura = aura, UnitBuff = aura, UnitDebuff = aura,
        WA_GetUnitAura = aura, WA_GetUnitBuff = aura, WA_GetUnitDebuff = aura,
        WA_IterateGroupMembers = function() local d; return function() if not d then d = true; return "player" end end end,
        UnitCastingInfo = function(u)
            if u == "player" then return "Spell1", "Rank 1", "Spell1", "Interface\\Icons\\Spell1",
                (w.now - 0.5) * 1000, (w.now + 1) * 1000, false, 1, false end
        end,
        UnitChannelInfo = noop,
        GetSpellInfo = function(x)
            if x then return type(x) == "string" and x or "Spell" .. x, "Rank 1", "Interface\\Icons\\Spell1",
                100, false, 0, 1500, 0, 30 end
        end,
        GetSpellTexture = function() return "Interface\\Icons\\Spell1" end,
        GetSpellCooldown = function() return 0, 0, 1 end,
        IsUsableSpell = function() return 1, nil end, IsSpellKnown = function() return true end,
        IsCurrentSpell = noop, IsSpellInRange = function() return 1 end, CheckInteractDistance = function() return 1 end,
        UnitExists = function(u) return u == "player" or u == "target" end,
        UnitGUID = function(u) return u == "player" and PG or u == "target" and TG or nil end,
        UnitName = function(u) return u == "player" and "Player" or "Target" end,
        UnitClass = function() return guide.class, guide.class end,
        UnitLevel = function(u) return u == "player" and 80 or -1 end,
        UnitClassification = function() return "worldboss" end,
        UnitIsPlayer = function(u) return u == "player" end,
        UnitIsUnit = function(a, b) return a == b end,
        UnitCanAttack = function(_, u) return u == "target" end,
        UnitIsFriend = function(_, u) return u ~= "target" end,
        UnitAffectingCombat = function() return 1 end,
        UnitIsDead = noop, UnitIsDeadOrGhost = noop, UnitInVehicle = noop, UnitHasVehicleUI = noop,
        UnitOnTaxi = noop, UnitInBattleground = noop, IsMounted = noop, IsActiveBattlefieldArena = noop,
        UnitPower = function() return 50 end, UnitPowerMax = function() return 100 end,
        UnitHealth = function() return 80000 end, UnitHealthMax = function() return 100000 end,
        UnitAttackSpeed = function() return 2.6, 2.6 end,
        UnitDamage = function() return 1000, 1200, 500, 600, 0, 0, 1 end,
        UnitRangedDamage = function() return 2.8, 1000, 1200, 0, 0, 1 end,
        UnitAttackPower = function() return 4000, 500, 0 end,
        GetCritChance = function() return 30 end, GetSpellCritChance = function() return 25 end,
        GetCombatRating = function() return 100 end, GetCombatRatingBonus = function() return 5 end,
        GetSpellBonusDamage = function() return 2000 end, GetExpertise = function() return 26, 26 end,
        GetShapeshiftForm = function() return 0 end, GetComboPoints = function() return 3 end,
        GetRuneType = function(i) return ({ 1, 1, 2, 2, 3, 3 })[i] end,
        GetRuneCooldown = function(i) if i <= 6 then return w.now - 5, 10, i % 2 == 1 end end,
        GetNumTalentTabs = function() return 3 end, GetNumTalents = function() return 28 end,
        GetTalentTabInfo = function(t) return "Tree" .. t end,
        GetTalentInfo = function(t, i) if i <= 28 then return "Talent" .. t .. "_" .. i, "icon", 1, 1, 1, 5 end end,
        GetGlyphSocketInfo = function(i) if i <= 6 then return true, 1, 58647, "Interface\\Spellbook\\UI-Glyph-Rune-12" end end,
        IsEquippedItem = noop, GetItemCount = function() return 0 end,
        GetItemInfo = function() return "Item", "|Hitem:1|h[Item]|h", 4, 200, 80, "Armor", "Misc", 1,
            "INVTYPE_TRINKET", "Interface\\Icons\\Item", 0 end,
        GetItemIcon = function() return "Interface\\Icons\\Item" end,
        GetInventoryItemID = noop, GetInventoryItemLink = noop, GetWeaponEnchantInfo = noop,
        GetTotemInfo = function() return false, "", 0, 0, "" end, GetTotemTimeLeft = function() return 0 end,
        GetUnitSpeed = function() return 0, 7, 4.5, 4.7 end,
        GetNetStats = function() return 0, 0, 50 end,
        GetBuildInfo = function() return "3.3.5", "12340", "Jun 24 2010", 30300 end,
        GetCVar = noop,   -- the only CVar any guide reads is SpellQueueWindow, which this client lacks
        GetLocale = function() return "enUS" end, GetRealmName = function() return "Realm" end,
        GetNumRaidMembers = function() return 0 end, GetNumPartyMembers = function() return 0 end,
        GetNumSpellTabs = function() return 0 end, GetSpellTabInfo = noop, GetSpellLink = noop,
        GetAddOnMetadata = noop, DoEmote = noop, ChatFrame_AddMessageEventFilter = noop, SendChatMessage = noop,
        CreateFrame = function(_, name) return widget(name) end,
        LibStub = function() return setmetatable({}, { __index = Widget }) end,
        CR_HIT_MELEE = 6, CR_HIT_RANGED = 7, CR_HIT_SPELL = 8, CR_CRIT_MELEE = 9, CR_CRIT_RANGED = 10,
        CR_CRIT_SPELL = 11, CR_HASTE_MELEE = 18, CR_HASTE_RANGED = 19, CR_HASTE_SPELL = 20,
        CR_EXPERTISE = 24, CR_ARMOR_PENETRATION = 25,
        RANGE_INDICATOR = "*", STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF",
        SlashCmdList = {}, WeakAurasSaved = { displays = {} },
    }
    for k, v in pairs(API) do C[k] = v end
    for _, name in ipairs({ "UIParent", "WorldFrame", "CastingBarFrame", "ChatFontNormal" }) do widget(name) end
    -- The backport's WeakAuras as custom code sees it; a member it lacks reads nil.
    C.WeakAuras = {
        ScanEvents = function(event, ...)   -- queued, as GenericTrigger.lua does
            if type(event) == "string" then
                w.sent[event] = true
                w.queue[#w.queue + 1] = { n = select("#", ...) + 1, event, ... }
            end
        end,
        WatchGCD = noop, CalculatedGcdDuration = function() return 1.5 end,
        CheckRange = function() return true end, GetRegion = function() return widget() end,
        GetData = function() return nil end, IsOptionsOpen = noop, myGUID = PG, me = "Player",
    }
    C._G = C
    assert(loadfile(ADDON .. "Shims.lua", "t", C))()
    assert(loadfile(ADDON .. "patches/classic.lua", "t", C))()   -- NAG_335_GlyphSocketInfo
    setmetatable(C.WeakAuras, { __index = function(_, k) w.undefined["WeakAuras." .. tostring(k)] = true end })
    return C
end

-- --- one guide ---------------------------------------------------------------------

local BLOCKED = { getfenv = 1, setfenv = 1, loadstring = 1, pcall = 1, xpcall = 1, RunScript = 1, securecall = 1 }

local function smoke(guide, data)
    local w = { now = 1000, frames = {}, queue = {}, undefined = {}, errors = {}, sent = {} }
    local findings, current, where = {}, nil, nil
    function w.report(slot, err)
        local msg = tostring(err):gsub("0x%x+", "0x?")
        if not msg:find("^[%w ]+:%d+:") then msg = slot .. ": " .. msg end
        w.errors[msg] = w.errors[msg] or {}
        w.errors[msg][where or "?"] = true
    end
    local function run(slot, f, ...)
        debug.sethook(function() error("runaway: 10M instructions") end, "", 10000000)
        local ok, err = pcall(f, ...)
        debug.sethook()
        if not ok then w.report(slot, err) end
    end
    local C = client(w, guide)
    -- WA's own C_Timer brings the aura's env back for the callback; a frame
    -- script runs with none.
    local function timer(name)
        return function(d, f, ...)
            local ae, at = current, where
            return C.C_Timer[name](d, function(...) current, where = ae, at; return f(...) end, ...)
        end
    end
    local Timer = { After = timer("After"), NewTimer = timer("NewTimer"), NewTicker = timer("NewTicker") }
    local env = setmetatable({}, { __index = function(t, k)
        if k == "_G" then return t elseif k == "aura_env" then return current elseif k == "C_Timer" then return Timer end
        if BLOCKED[k] then findings[#findings + 1] = "blocked " .. k; return noop end
        local v = C[k]
        if v == nil then w.undefined[k] = true end
        return v
    end })

    -- An event the guide passes to ScanEvents, literally or at run time, fires.
    local code, waits = {}, {}
    local function collect(t) for _, v in pairs(t) do
        if type(v) == "string" then code[#code + 1] = v elseif type(v) == "table" then collect(v) end end end
    collect(data)
    code = table.concat(code, "\n")
    local function sent(e)
        return w.sent[e] or code:find("ScanEvents%(%s*[\"']" .. e:gsub("%p", "%%%0") .. "[\"']")
    end

    local function compile(slot, src, wrap)
        if type(src) ~= "string" or not src:find("%S") then return end
        local f, err = load(wrap and "return " .. src or src, "=" .. slot, "t", env)
        if not f then return w.report(slot, err) end
        if not wrap then return f end
        local ok, fn = pcall(f)
        if ok and type(fn) == "function" then return fn end
    end

    -- How GenericTrigger.lua reads a custom trigger's events.
    local function listen(t)
        local l = {}
        if t.custom_type ~= "event" then l.STATUS = true end
        if t.check == "update" and t.custom_type ~= "event" then l.FRAME_UPDATE = true; return l end
        for e in (t.events or ""):gmatch("[^,%s]+") do
            local name, units = e:match("^([^:]*):?(.*)$")
            local up = name:upper()
            if up == "CLEU" or up == "COMBAT_LOG_EVENT_UNFILTERED" then
                if units == "" then findings[#findings + 1] = "bare CLEU" end
                l.CLEU = l.CLEU or {}
                for s in units:gmatch("[^:]+") do l.CLEU[s:upper()] = true end
            elseif up ~= "TRIGGER" then   -- ponytail: trigger-state events are not modelled
                if not EVENTS[name] then waits[name] = true end
                if units == "" or not up:match("^UNIT_") then l[name] = true else
                    l[name] = l[name] == true or l[name] or {}
                    if l[name] ~= true then for u in units:gmatch("[^:]+") do l[name][u] = true end end
                end
            end
        end
        return l
    end

    local auras, trigs = { data.d }, {}
    for _, a in ipairs(data.c or {}) do auras[#auras + 1] = a end
    for _, a in ipairs(auras) do
        local config = {}
        for k, v in pairs(a.config or {}) do config[k] = v end
        local new = Widget.CreateTexture
        local region = setmetatable({ id = a.id, width = 64, height = 64, scripts = {}, events = {},
            icon = new(), text = new(), cooldown = new(), subRegions = {},
            bar = setmetatable({ fg = new(), bg = new(), spark = new(), scripts = {}, events = {} }, { __index = Widget }),
        }, { __index = Widget })
        a.env = { id = a.id, cloneId = "", config = config, region = region, state = {}, states = {} }
        current, where = a.env, a.id
        local acts = a.actions or {}
        a.init = compile("init", acts.init and acts.init.custom)
        a.start = compile("start", acts.start and acts.start.custom)
        a.finish = compile("finish", acts.finish and acts.finish.custom)
        -- WA runs custom text only for a %c in the aura's own text.
        local function hasC(t) for k, v in pairs(t) do
            if type(v) == "string" and v:find("%c", 1, true) or type(v) == "table" and hasC(v) then return true end end end
        a.text = hasC({ a.subRegions or {}, a.displayText, a.text1, a.text2 }) and compile("text", a.customText, true)
        a.checks = {}
        for i, c in ipairs(a.conditions or {}) do
            if c.check and c.check.variable == "customcheck" then
                a.checks[#a.checks + 1] = compile("condition " .. i, c.check.value, true)
            end
        end
        local tt = a.triggers or {}
        if tt.disjunctive == "custom" then a.logic = compile("trigger logic", tt.customTriggerLogic, true) end
        for i, entry in ipairs(tt) do
            local t = type(entry) == "table" and entry.trigger
            if type(t) == "table" and t.type == "custom" then
                local slot = "trigger"   -- one name for all, so an error repeated across triggers is one line
                local tr = { slot = slot, aura = a, listen = listen(t), states = {}, trigger = t,
                    where = a.id .. " (trigger " .. i .. ")",
                    tsu = t.custom_type == "stateupdate",
                    fn = compile(slot, t.custom, true),
                    untrigger = compile(slot .. " untrigger", entry.untrigger and entry.untrigger.custom, true),
                    overlays = {} }
                for _, k in ipairs({ "customDuration", "customName", "customIcon", "customStacks", "customTexture" }) do
                    tr.overlays[#tr.overlays + 1] = compile(k, t[k], true)
                end
                if tr.fn then trigs[#trigs + 1] = tr end
            end
        end
    end
    for _, a in ipairs(auras) do
        current, where = a.env, a.id
        if a.init then run("init", a.init) end
    end

    local function dispatch(event, ...)
        local key = event == "COMBAT_LOG_EVENT_UNFILTERED" and "CLEU" or event
        local arg = select(event == "COMBAT_LOG_EVENT_UNFILTERED" and 2 or 1, ...)
        for _, tr in ipairs(trigs) do
            local want = tr.listen[key]
            if want and (want == true or want[arg]) then
                current, where = tr.aura.env, tr.where
                if tr.tsu then run(tr.slot, tr.fn, tr.states, event, ...) else
                    run(tr.slot, tr.fn, event, ...)
                    if tr.untrigger then run(tr.slot .. " untrigger", tr.untrigger, event, ...) end
                end
            end
        end
        current, where = nil, "frame"
        for _, f in ipairs(w.frames) do
            if f.events[event] and f.scripts.OnEvent then run("OnEvent", f.scripts.OnEvent, f, event, ...) end
        end
    end
    local function drain()   -- ponytail: 500 a pass, so two auras pinging each other end
        for _ = 1, 500 do
            local e = table.remove(w.queue, 1)
            if not e then return end
            dispatch(unpack(e, 1, e.n))
        end
        w.queue = {}
    end

    for pass = 1, 3 do
        w.now = w.now + 0.7
        if pass == 1 then dispatch("STATUS") end
        dispatch("FRAME_UPDATE")
        for _, e in ipairs(EVENTS) do
            for _, args in ipairs(payloads(e, w.now)) do dispatch(e, unpack(args)) end
        end
        drain()
        for _, a in ipairs(auras) do
            current, where = a.env, a.id
            if pass == 1 and a.start then run("start", a.start) end
            if a.text then run("text", a.text, w.now + 5, 10, 50, "10", "Spell1", "Interface\\Icons\\Spell1", 1) end
            local states = {}
            for i = 1, 6 do states[i] = { show = true, expirationTime = w.now + 5, duration = 10, value = 50,
                total = 100, percenthealth = 80, stacks = 1, name = "Spell1" } end
            for _, check in ipairs(a.checks) do run("condition", check, states) end
            if a.logic then run("trigger logic", a.logic, { true, false, true, false, true, false }) end
        end
        for _, tr in ipairs(trigs) do
            current, where = tr.aura.env, tr.where
            for _, f in ipairs(tr.overlays) do run("overlay", f, tr.trigger) end
        end
        current, where = nil, "frame"
        for _, f in ipairs(w.frames) do
            if f.scripts.OnUpdate then run("OnUpdate", f.scripts.OnUpdate, f, 0.7) end
        end
        drain()
    end
    for _, a in ipairs(auras) do
        current, where = a.env, a.id
        if a.finish then run("finish", a.finish) end
    end

    for e in pairs(waits) do if not sent(e) then findings[#findings + 1] = "event " .. e .. " never fires" end end
    local seen, out, where = {}, {}, {}
    for _, f in ipairs(findings) do if not seen[f] then seen[f] = true; out[#out + 1] = f end end
    for msg, at in pairs(w.errors) do
        local n, ids = 0, {}
        for id in pairs(at) do n = n + 1; ids[#ids + 1] = id end
        table.sort(ids)
        local f = "error " .. msg .. (n > 1 and " (x" .. n .. ")" or "")
        out[#out + 1], where[f] = f, table.concat(ids, ", ")
    end
    -- read before the guide defined it (`if not X then X = ...`) is no finding
    for name in pairs(w.undefined) do
        if rawget(env, name) == nil and C[name] == nil then out[#out + 1] = "undefined " .. name end
    end
    table.sort(out)
    return out, where
end

-- --- all of them --------------------------------------------------------------------

local ok, known, changed = 0, 0, {}
for _, g in ipairs(guides) do
    local data = decoded[g.key]
    local patched, err = pcall(function() if g.patch then data = g.patch(data, g) end end)
    local out, where = { "patch failed: " .. tostring(err) }, {}
    if patched then out, where = smoke(g, data) end
    local line = #out == 0 and "ok" or table.concat(out, "; ")
    if verbose then
        print(g.key)
        for _, f in ipairs(out) do print("    " .. f .. (where[f] and "\n        in " .. where[f] or "")) end
    else
        print(("%-28s %s"):format(g.key, line))
    end
    if line == (KNOWN[g.key] or "ok") then
        if line == "ok" then ok = ok + 1 else known = known + 1 end
    else
        changed[#changed + 1] = g.key
    end
end
print(("%d guides: %d ok, %d with known findings, %d changed%s"):format(#guides, ok, known, #changed,
    #changed > 0 and " (" .. table.concat(changed, ", ") .. "): fix the guide, or update KNOWN" or ""))
if #changed > 0 then os.exit(1) end
