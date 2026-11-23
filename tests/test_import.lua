-- Run from the repo root: lua tests/test_import.lua
--
-- Pins Import.lua and the guide list: every aura file is in the .toc and
-- registers cleanly, /nagimport picks by class and never guesses between two,
-- and an old copy is deleted leaves-first, only after the new one decoded.

local ADDON = "NextActionGuide/"

-- 1. The .toc and auras/ agree. A guide missing from the .toc is never loaded,
--    and nothing says so in game.
local toc, listed = io.open(ADDON .. "NextActionGuide.toc"):read("*a"), {}
for line in toc:gmatch("[^\r\n]+") do
    if not line:match("^##") and line:match("%S") then
        local path = line:gsub("\\", "/")
        assert(io.open(ADDON .. path), ".toc lists a missing file: " .. path)
        listed[path] = true
    end
end
for file in io.popen("ls " .. ADDON .. "auras"):lines() do
    assert(listed["auras/" .. file], "auras/" .. file .. " is not in the .toc")
end

-- 2. Every guide registers with a real class token and a Wago string.
local CLASSES = { DEATHKNIGHT = 1, DRUID = 1, HUNTER = 1, MAGE = 1, PALADIN = 1,
    PRIEST = 1, ROGUE = 1, SHAMAN = 1, WARLOCK = 1, WARRIOR = 1 }
SlashCmdList = {}
local registered = {}
NAG_335_AddIcons = function(map) for id, path in pairs(map) do registered[id] = path end end
dofile(ADDON .. "Import.lua")
for path in pairs(listed) do
    if path:match("^patches/") then dofile(ADDON .. path) end
end
local keys = {}
for path in pairs(listed) do
    if path:match("^auras/") then dofile(ADDON .. path) end
end
for _, g in ipairs(NextActionGuide.list) do
    assert(not keys[g.key], "two guides share the key " .. g.key)
    keys[g.key] = true
    assert(CLASSES[g.class], g.key .. ": class must be a token like DRUID, got " .. g.class)
    assert(g.string:match("^!WA:2!%S+$"), g.key .. ": not a single-line !WA:2! string")
    assert(g.source and g.source:match("^https://"), g.key .. ": source must link the original")
    assert(g.author and g.built and g.status, g.key .. ": author, built and status are what the catalog shows")
    -- A misspelt patch name is nil in Lua, and the guide imports unpatched in silence.
    local text = io.open(ADDON .. "auras/" .. g.key .. ".lua"):read("*a")
    assert(not text:match("\n%s+patch = ") or type(g.patch) == "function",
        g.key .. ": names a patch that does not exist")
    for id, path in pairs(g.icons or {}) do
        assert(type(id) == "number" and path:match("^Interface\\Icons\\"), g.key .. ": bad icon " .. tostring(id))
        assert(registered[id], g.key .. ": icon table not registered with the shim")
    end
end
local shipped = #NextActionGuide.list
assert(shipped >= 50, "expected the whole catalog, got " .. shipped)

-- 3. /nagimport, against fakes. Fresh list so the shipped guides stay out of it.
local displays = {
    ["Guide A"] = { id = "Guide A", controlledChildren = { "Sub", "text" } },
    ["Sub"] = { id = "Sub", controlledChildren = { "leaf" } },
    ["leaf"] = { id = "leaf" },
    ["text"] = { id = "text" },
    ["Bartender bar"] = { id = "Bartender bar" }, -- somebody else's; must survive
}
WeakAurasSaved = { displays = displays }

local deleted, imported = {}, nil
WeakAuras = {
    Delete = function(data)
        assert(displays[data.id], "deleted '" .. data.id .. "' twice or never had it")
        displays[data.id] = nil
        deleted[#deleted + 1] = data.id
    end,
    Import = function(t) imported = t end,
}
-- The fake "string" is the group id, so decode is the identity on it.
LibStub = function(name)
    if name == "LibDeflate" then
        return { DecodeForPrint = function(_, s) return s end,
                 DecompressDeflate = function(_, s) return s end }
    end
    return { Deserialize = function(_, s) return true, { d = { id = s }, c = {} } end }
end
local class = "DRUID"
UnitClass = function() return "Druid", class end
local printed = {}
print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end

NextActionGuide.list = {}
NAG_ImportPatch = { apply = function(t) return t end }
local patched
NextActionGuide.add{ key = "a", class = "DRUID", name = "A", string = "!WA:2!Guide A",
    patch = function(t) patched = true; return t end }
NextActionGuide.add{ key = "b", class = "HUNTER", name = "B", string = "!WA:2!Guide B" }
NextActionGuide.add{ key = "c", class = "HUNTER", name = "C", string = "!WA:2!Guide C" }
local nagimport = SlashCmdList.NAGIMPORT

-- One guide for the class: delete the old copy leaves-first, patch, import.
nagimport("")
assert(patched, "the guide's patch did not run")
assert(imported and imported.d.id == "Guide A", "the druid guide was not imported")
assert(#deleted == 4 and displays["Bartender bar"], "deleted the wrong auras")
local at = {}
for i, id in ipairs(deleted) do at[id] = i end
for _, pair in ipairs({ { "leaf", "Sub" }, { "Sub", "Guide A" }, { "text", "Guide A" } }) do
    assert(at[pair[1]] < at[pair[2]], pair[1] .. " must go before " .. pair[2] .. ", or it is orphaned")
end

-- Nothing to delete the second time; it still imports.
deleted, imported = {}, nil
nagimport("  ")
assert(#deleted == 0 and imported, "a first-time import must not need an old copy")

-- Two guides for the class: list them, install neither.
class, imported = "HUNTER", nil
nagimport("")
assert(not imported, "guessed between two guides for one class")
assert(printed[#printed]:match("/nagimport c") and printed[#printed - 1]:match("/nagimport b"))

-- By key, regardless of class.
nagimport("c")
assert(imported.d.id == "Guide C", "/nagimport <key> picked the wrong guide")

-- A patch that refuses the export leaves the working copy alone.
displays["Guide A"] = { id = "Guide A" }
NextActionGuide.list[1].patch = function() error("marker gone") end
deleted, imported = {}, nil
assert(not pcall(nagimport, "a"), "a failing patch must abort the import")
assert(#deleted == 0 and displays["Guide A"], "deleted the old copy before the patch ran")

-- Nothing for the class, and an unknown key: a pointer to the list, no error.
class = "MAGE"
nagimport("")
assert(printed[#printed]:match("no guide for your class"))
nagimport("nope")
assert(printed[#printed]:match("no guide for nope"))

io.stdout:write("ok: " .. shipped .. " guides registered; /nagimport picks by class, "
    .. "never guesses, deletes leaves-first and only after a clean decode\n")
