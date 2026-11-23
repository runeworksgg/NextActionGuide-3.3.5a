-- Next Action Guide engine. tools/wa.py puts this file, followed by a
-- priority list, into the On Init action of a generated guide's icon:
--
--   aura_env.priority = {
--       { 47867, function() return not active("target", 47867, true) end },
--       { 47838 },
--   }
--
-- The first entry whose spell is known, usable, off cooldown (the GCD does
-- not count) and whose condition holds is the suggestion. An entry whose
-- first field is a list of spells is a strict sequence (wowsims'
-- strictSequence), cast in order once it starts:
--
--       { { 50842, 51271 }, function() return <condition> end },
--
-- When nothing is usable, the first entry whose condition holds and whose
-- spell is off cooldown is shown dimmed: what to press once runes or power
-- come back. Written for the
-- 3.3.5a API (see PORTING.md): spells are looked up by name, because an ID is
-- one rank, and UnitAura's slots are read with `rank` in slot 2.
local e = aura_env
local huge, max, min, now = math.huge, math.max, math.min, GetTime

local function name(id) return (GetSpellInfo(id)) end

-- count, expirationTime of an aura on unit, from anyone or only the player.
local function aura(unit, id, mine)
    local n = name(id)
    if not n then return end
    for _, filter in ipairs({ "HELPFUL", "HARMFUL" }) do
        for i = 1, 40 do
            local an, _, _, count, _, _, expires, caster = UnitAura(unit, i, filter)
            if not an then break end
            if an == n and (not mine or caster == "player") then return count or 0, expires or 0 end
        end
    end
end

local function active(unit, id, mine) return aura(unit, id, mine) ~= nil end
local function stacks(unit, id, mine) return (aura(unit, id, mine)) or 0 end
-- Reaction time: wowsims presses a refresh the instant a threshold is met, a
-- player about a second later (0.8-0.9 s in the owner's frost traces, where
-- "Frost Fever <= 1.5 s" let the disease drop). So an aura reads as running
-- out LAG seconds early. Tune it if refreshes come too early or too late.
local LAG = 1
local function remains(unit, id, mine)
    local _, expires = aura(unit, id, mine)
    if not expires then return 0 end
    if expires == 0 then return huge end  -- no duration: never runs out
    return max(0, expires - now() - LAG)
end

-- Seconds until the spell is off cooldown, ignoring the GCD; huge if unknown.
local function cooldown(id)
    local start, dur = GetSpellCooldown(name(id) or id)
    if not start then return huge end
    if start == 0 or dur <= 1.5 then return 0 end
    return max(0, start + dur - now())
end
local function ready(id) return cooldown(id) == 0 end
local function usable(id)
    local n = name(id)
    return n ~= nil and IsUsableSpell(n) and ready(id)
end
local function gcd()
    for _, p in ipairs(e.priority) do
        local id = type(p[1]) == "table" and p[1][1] or p[1]
        local start, dur = GetSpellCooldown(name(id) or id)
        if start and start > 0 and dur <= 1.5 then return max(0, start + dur - now()) end
    end
    return 0
end
local function castTime(id) return (select(7, GetSpellInfo(id)) or 0) / 1000 end
local function channeling(id) return UnitChannelInfo("player") == name(id) end

local function power(t) return UnitPower("player", t) end
local function combo() return GetComboPoints("player", "target") end
local function health(unit)
    local m = UnitHealthMax(unit)
    return m > 0 and UnitHealth(unit) / m or 0
end
local function mana(unit)
    local m = UnitPowerMax(unit, 0)
    return m > 0 and UnitPower(unit, 0) / m or 0
end

-- Fight clock and a time-to-die guess: a straight line through the target's
-- health since we first saw it. A dummy never dies, so it reads as huge.
local fight = {}
local function elapsed() return fight.start and now() - fight.start or 0 end
local function ttd()
    local guid, hp = UnitGUID("target"), UnitHealth("target")
    if fight.guid ~= guid then fight.guid, fight.hp, fight.t = guid, hp, now() end
    local lost, t = fight.hp - hp, now() - fight.t
    if lost <= 0 or t < 3 then return huge end
    return hp / (lost / t)
end

-- Enemies in combat, counted by nameplate. Without the awesome_wotlk client
-- patch there are no nameplate units, and this is always 1.
local function targets()
    local n = 0
    for i = 1, 40 do
        local u = "nameplate" .. i
        if UnitExists(u) and UnitCanAttack("player", u) and UnitAffectingCombat(u) then n = n + 1 end
    end
    return max(n, 1)
end

-- Runes: type 1 blood, 2 unholy, 3 frost, 4 death; slots 1-2 blood, 3-4 unholy, 5-6 frost.
local function runeCd(slot)
    local start, dur, isReady = GetRuneCooldown(slot)
    if isReady then return 0 end
    return max(0, (start or 0) + (dur or 0) - now())
end
local function runeReady(slot) return runeCd(slot) == 0 end
local function runeDeath(slot) return GetRuneType(slot) == 4 end
local function runes(t, withDeath)
    local n = 0
    for i = 1, 6 do
        local rt = GetRuneType(i)
        if runeReady(i) and (rt == t or (withDeath and rt == 4)) then n = n + 1 end
    end
    return n
end
local function runeWait(t)
    local m = huge
    for i = 1, 6 do
        local rt = GetRuneType(i)
        if rt == t or rt == 4 then m = min(m, runeCd(i)) end
    end
    return m
end

-- A strict sequence, as wowsims runs it: it starts when its condition holds,
-- every step is off cooldown and the first is usable; then it owns the
-- suggestion until each step is cast, and ends early when the next step is
-- not usable once the GCD is over. Steps the player doesn't know (another
-- race's racial, an item's use spell) are left out when it starts.
-- ponytail: a step the player simply doesn't press holds the sequence for 5 s;
-- tune STALL if that feels long.
local STALL = 5
local function known(id) return cooldown(id) ~= huge end
local function start(list)
    local steps = {}
    for _, id in ipairs(list) do
        if known(id) then
            if cooldown(id) > 0 then return end
            steps[#steps + 1] = id
        end
    end
    if steps[1] and usable(steps[1]) then return { steps = steps, i = 1, t = now() } end
end

-- Called from the guide's second trigger on UNIT_SPELLCAST_SUCCEEDED.
function e.cast(spellName)
    local r = e.running
    if r and spellName == name(r.steps[r.i]) then
        r.i, r.t = r.i + 1, now()
        if r.i > #r.steps then e.running = nil end
    end
end

local function step()
    local r = e.running
    local id = r and r.steps[r.i]
    if not id then return end
    if usable(id) then return id end
    if gcd() == 0 or now() - r.t > STALL then e.running = nil return end
    return id, true
end

-- No pcall: WeakAuras blocks it in custom code (it returns nothing, so every
-- condition read as failed). A condition that errors surfaces as WeakAuras'
-- own Lua error for this aura.
-- Returns the spell to show, and true when it is shown dimmed (not usable yet).
function e.pick()
    if UnitAffectingCombat("player") then fight.start = fight.start or now() else fight.start = nil end
    if not UnitCanAttack("player", "target") or UnitIsDead("target") then e.running = nil return end
    local id, dim = step()
    if id then return id, dim end
    local wait
    for _, p in ipairs(e.priority) do
        local seq = type(p[1]) == "table"
        if not p[2] or p[2]() then
            if seq then
                e.running = start(p[1])
                if e.running then return e.running.steps[1] end
            elseif usable(p[1]) then
                return p[1]
            elseif not wait and ready(p[1]) then
                wait = p[1]  -- off cooldown, waiting on runes or power
            end
        end
    end
    return wait, wait ~= nil
end
