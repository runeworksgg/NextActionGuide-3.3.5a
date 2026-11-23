-- Every guide the addon carries, and the one command that installs it.
--
-- Each file in auras/ calls NextActionGuide.add with a Wago string kept
-- verbatim. The strings live in files rather than being pasted because the
-- 3.3.5a EditBox reprocesses its whole buffer per keystroke: an 82 KB paste
-- blocks the client long enough for the server to drop the connection.
--
-- Decoding here rather than handing the string to WeakAuras.Import is what lets
-- a guide written for another client carry a `patch`: Import takes a decoded
-- {d=,c=,v=} table as happily as a string (Transmission.lua:538), and both libs
-- ship inside WeakAuras.

NextActionGuide = { list = {} }

function NextActionGuide.add(guide)
    assert(guide.key and guide.class and guide.name and guide.string,
        "NextActionGuide.add: key, class, name and string are required")
    NextActionGuide.list[#NextActionGuide.list + 1] = guide
    -- Registered at load, not at import: an imported guide draws its icons on
    -- every login after, without /nagimport running again.
    if guide.icons then NAG_335_AddIcons(guide.icons) end
end

local function decode(s)
    local LibDeflate, LibSerialize = LibStub("LibDeflate"), LibStub("LibSerialize")
    local ok, data = LibSerialize:Deserialize(assert(
        LibDeflate:DecompressDeflate(assert(
            LibDeflate:DecodeForPrint(s:match("^!WA:2!(.+)$")), "import: decode failed")),
        "import: decompress failed"))
    assert(ok, "import: deserialize failed")
    return data
end

-- Children before parents: WeakAuras.Delete reparents a group's children to top
-- level rather than removing them, so a group has to go last.
local function deleteGroup(id, displays, order)
    local data = displays[id]
    if not data then return order end
    for _, child in ipairs(data.controlledChildren or {}) do
        deleteGroup(child, displays, order)
    end
    order[#order + 1] = data
    return order
end

-- Importing over a live copy adds a second group beside the first, so the old
-- one goes first. Decode and patch happen before that: a patch that refuses
-- this export must leave the working copy alone.
local function install(guide)
    local data = decode(guide.string)
    if guide.patch then data = guide.patch(data, guide) end
    local displays = WeakAurasSaved and WeakAurasSaved.displays or {}
    local doomed = deleteGroup(data.d.id, displays, {})
    for _, aura in ipairs(doomed) do WeakAuras.Delete(aura) end
    if #doomed > 0 then
        print("Next Action Guide: deleted " .. #doomed .. " auras of the old copy")
    end
    WeakAuras.Import(data)
end

local function show(guides)
    for _, g in ipairs(guides) do
        print(("  |cffffd100/nagimport %s|r  %s %s by %s (%s) - %s"):format(g.key,
            g.name, g.class:lower(), g.author or "?", g.built or "?", g.status or "untested"))
    end
end

SLASH_NAGIMPORT1 = "/nagimport"
SlashCmdList.NAGIMPORT = function(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$")
    local list, pick = NextActionGuide.list, {}
    if msg == "list" then
        print("Next Action Guide carries " .. #list .. " guides. Full table with checks: CATALOG.md")
        return show(list)
    elseif msg == "" then
        local _, class = UnitClass("player")
        for _, g in ipairs(list) do
            if g.class == class then pick[#pick + 1] = g end
        end
    else
        for _, g in ipairs(list) do
            if g.key == msg then pick[1] = g end
        end
    end

    if #pick == 1 then return install(pick[1]) end
    if #pick == 0 then
        print("Next Action Guide: no guide for " .. (msg == "" and "your class" or msg)
            .. ". /nagimport list shows them all.")
    else
        -- Two rotations for one class would both draw, so never guess.
        print("Next Action Guide: " .. #pick .. " guides for your class, pick one:")
        show(pick)
    end
end
