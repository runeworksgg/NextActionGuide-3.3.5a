-- Mirash's guides (mirash_dk, mirash_druid, mirash_warrior): the classic
-- patch, plus one fix they share.
--
-- Every update trigger starts with
--     aura_env.windowDuration = GetCVar("SpellQueueWindow")/1000
-- 3.3.5a has no spell queue window CVar, so that is nil/1000 and the trigger
-- throws on every frame: most of the guide's icons never show. With 0 a spell
-- counts as ready only when its cooldown is actually over.
-- ponytail: 0, not a guessed queue window; tune here if suggestions feel late.

local CALL = 'GetCVar("SpellQueueWindow")'

local function fix(t)
    local n = 0
    for k, v in pairs(t) do
        if type(v) == "string" and v:find(CALL, 1, true) then
            local s, c = v:gsub('GetCVar%("SpellQueueWindow"%)', "0")
            t[k], n = s, n + c
        elseif type(v) == "table" then
            n = n + fix(v)
        end
    end
    return n
end

local function apply(data, guide)
    data = NAG_Classic.apply(data, guide)
    assert(fix(data) > 0, "NAG import patch: no SpellQueueWindow read in "
        .. tostring(guide and guide.key) .. ", the export changed under us")
    return data
end

NAG_Mirash = { apply = apply }
