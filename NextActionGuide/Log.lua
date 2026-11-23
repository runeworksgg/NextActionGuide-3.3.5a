-- /naglog: a combat transcript in SavedVariables, so a guide can be judged
-- from what it showed and what was cast instead of from memory (issue 0002).
-- Off by default: this addon ships to other players. While on, and only in
-- combat, every WeakAuras icon that shows, hides or changes texture, and every
-- spell the player lands, becomes one line, with the state a rotation decides
-- on. SavedVariables reach disk only on /reload or logout.
--
-- /nagprobe runs the checks listed in Probe.lua and logs their results, on or
-- off, so API questions can be answered without anyone reading chat.

local CAP, KEEP = 20000, 18000
local RUNE = {"B", "U", "F", "D"}

-- The last part of a texture path, lower case: what a suggestion and a cast
-- are matched on.
local function file(path)
    return path and tostring(path):match("([^\\/]*)$"):lower() or "-"
end

local function auras(list)
    local out = {}
    for i, a in ipairs(list) do out[i] = ("%s %.1f"):format(a[1], a[2]) end
    return table.concat(out, ", ")
end

-- One transcript line. Plain, so tests/test_log.lua can pin it.
function NAG_LogFormat(t, what, s)
    local line = ("%.1f %s | rp %d"):format(t, what, s.power or 0)
    if s.runes then line = line .. " runes " .. s.runes end
    return line .. " | tgt " .. auras(s.tgt or {}) .. " | me " .. auras(s.me or {})
end

local function state()
    local s = {power = UnitPower("player"), tgt = {}, me = {}}
    local now = GetTime()
    for i = 1, 40 do
        local name, _, _, _, _, _, expires, caster = UnitDebuff("target", i)
        if not name then break end
        if caster == "player" then s.tgt[#s.tgt + 1] = {name, expires > 0 and expires - now or 0} end
    end
    for i = 1, 40 do
        local name, _, _, _, _, duration, expires = UnitBuff("player", i)
        if not name then break end
        -- ponytail: short buffs only (procs, cooldowns); long ones are noise
        if duration > 0 and duration <= 30 then s.me[#s.me + 1] = {name, expires - now} end
    end
    if select(2, UnitClass("player")) == "DEATHKNIGHT" then
        local r = ""
        for i = 1, 6 do
            local letter = RUNE[GetRuneType(i)] or "?"
            r = r .. (select(3, GetRuneCooldown(i)) and letter or letter:lower())
        end
        s.runes = r
    end
    return s
end

local function log()
    NextActionGuideLog = NextActionGuideLog or {}
    NextActionGuideLog.lines = NextActionGuideLog.lines or {}
    return NextActionGuideLog
end

function NAG_LogAppend(line)
    local lines = log().lines
    lines[#lines + 1] = line
    if #lines > CAP then
        -- drop the oldest tenth at once rather than one line per append
        local keep = {}
        for i = #lines - KEEP + 1, #lines do keep[#keep + 1] = lines[i] end
        log().lines = keep
    end
end

local start, icons, seen = nil, {}, {}

local function note(what)
    NAG_LogAppend(NAG_LogFormat(GetTime() - start, what, state()))
end

-- Every icon WeakAuras has saved; regions exist only for loaded ones.
-- ponytail: all icons, not just guides, and no clones; filter when reading.
local function scan()
    icons, seen = {}, {}
    for id, d in pairs(WeakAurasSaved and WeakAurasSaved.displays or {}) do
        if d.regionType == "icon" then icons[#icons + 1] = id end
    end
end

local function poll()
    for _, id in ipairs(icons) do
        local region = WeakAuras.GetRegion(id)
        local tex = region and region:IsVisible() and file(region.icon:GetTexture()) or nil
        if tex ~= seen[id] then
            if not tex then
                note(("hide %q"):format(id))
            elseif seen[id] then
                note(("tex %q %s"):format(id, tex))
            else
                note(("show %q %s"):format(id, tex))
            end
            seen[id] = tex
        end
    end
end

local frame, since = CreateFrame("Frame"), 0
frame:SetScript("OnUpdate", function(_, elapsed)
    if not start then return end
    since = since + elapsed
    if since < 0.05 then return end
    since = 0
    poll()
end)
frame:SetScript("OnEvent", function(_, event, unit, name)
    if event == "ADDON_LOADED" then
        if unit == "NextActionGuide" then log() end
    elseif not log().on then
        return
    elseif event == "PLAYER_REGEN_DISABLED" then
        start = GetTime()
        scan()
        note("start " .. (UnitName("target") or "-"))
    elseif event == "PLAYER_REGEN_ENABLED" then
        if start then note("end") end
        start = nil
    elseif start and unit == "player" then
        note(("cast %s %s"):format(name, file(select(3, GetSpellInfo(name)))))
    end
end)
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")

SLASH_NAGLOG1 = "/naglog"
SlashCmdList.NAGLOG = function(arg)
    local l = log()
    if arg == "on" or arg == "off" then
        l.on = arg == "on"
        if not l.on then start = nil end
    elseif arg == "clear" then
        l.lines = {}
    end
    print(("NAG log: %s, %d lines. /naglog on|off|clear; /reload writes it to disk")
        :format(l.on and "on" or "off", #l.lines))
end

local function results(ok, ...)
    local out = {}
    for i = 1, select("#", ...) do out[i] = tostring((select(i, ...))) end
    return (ok and "" or "error: ") .. table.concat(out, ", ")
end

-- pcall is fine here: this runs in the addon, not in WeakAuras' sandbox.
SLASH_NAGPROBE1 = "/nagprobe"
SlashCmdList.NAGPROBE = function()
    for _, p in ipairs(NAG_Probes or {}) do
        NAG_LogAppend(("probe %s = %s"):format(p[1], results(pcall(p[2]))))
    end
    print(("NAG probe: %d run; /reload writes them to disk"):format(#(NAG_Probes or {})))
end
