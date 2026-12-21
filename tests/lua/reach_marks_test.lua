-- Unit test of the "not reachable" marks (main.lua, NV.mark_here, NV.is_noroute, NV.bg_valid,
-- M.nav_forget): where a failed route and a background check still count. The user in Yvon's
-- birthplace (2026-12-21): the story pulls the party out of a pit on a rope (floor 2202), into
-- the hall 900 above it and 270 beside, and the list there went on calling every target "not
-- reachable" -- marks from the pit, which held within 600 to the sides whatever the height.
-- They hold on their own floor now, and a scene with a fade in it drops them all.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\reach_marks_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: reach_marks_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local function cut(pat, what)
    local s = source:match(pat)
    assert(s, "no " .. what .. " in main.lua")
    return s
end
local thresh = tonumber(cut("\nlocal LEVEL_THRESH = (%d+)", "LEVEL_THRESH"))
local chunks = {
    cut("(NV%.mark_here = function%(.-\nend)\n", "NV.mark_here"),
    cut("(NV%.is_noroute = function%(.-\nend)\n", "NV.is_noroute"),
    cut("(NV%.bg_valid = function%(.-\nend)\n", "NV.bg_valid"),
    cut("(M%.nav_forget = function%(%).-\nend)\n", "M.nav_forget"),
}

local area, stale, queued, logged = 27, false, 0, {}
local NV = { list = {}, bgq = {} }
local M = { map_id = function() return area end }
NV.list_stale = function(alive) assert(alive, "the dead actors are asked for too"); return stale and "gone" or false end
NV.bg_queue = function() queued = queued + 1; NV.bgq = { "the list" } end
local env = { NV = NV, M = M, LEVEL_THRESH = thresh, math = math, pairs = pairs, string = string,
    log = function(s) logged[#logged + 1] = s end }
for _, c in ipairs(chunks) do assert(load(c, "=main", "t", env))() end

local failed, passed = 0, 0
local function test(name, fn)
    area, stale, queued, logged = 27, false, 0, {}
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
-- the marks made in the pit, at (5434,2550) with the body's middle at 2284
local function in_the_pit()
    NV.noroute = { cellar = { x = 5434, y = 2550, z = 2284, area = 27 } }
    NV.reach = { cellar = { ok = false, x = 5434, y = 2550, z = 2284, area = 27 },
        chest = { ok = true, x = 5434, y = 2550, z = 2284, area = 27 } }
end

test("a mark holds near where it was made, on the same floor", function()
    in_the_pit()
    assert(NV.is_noroute("cellar", 5130, 2700, 2284), "in the pit, 340 away")
    assert(NV.is_noroute("cellar", 5434, 2550, 2484), "up a few steps")
    assert(NV.bg_valid("cellar", 5130, 2700, 2284) == false, "the check said no")
    assert(NV.bg_valid("chest", 5130, 2700, 2284) == true, "the check said yes")
    assert(NV.is_noroute("chest", 5130, 2700, 2284) == false, "no failed route to it")
    assert(NV.bg_valid("door", 5130, 2700, 2284) == nil, "not checked yet")
    assert(NV.is_noroute(nil, 5130, 2700, 2284) == false and NV.bg_valid(nil, 0, 0, 0) == nil, "no target")
end)

test("not 600 away, and not in another area", function()
    in_the_pit()
    assert(not NV.is_noroute("cellar", 5434, 3160, 2284), "610 away")
    assert(NV.bg_valid("cellar", 5434, 3160, 2284) == nil, "to be checked again")
    area = 14
    assert(not NV.is_noroute("cellar", 5434, 2550, 2284), "another area")
    assert(NV.bg_valid("chest", 5434, 2550, 2284) == nil, "nor what was reachable")
end)

test("not on another floor: from the pit into the hall over it", function()
    in_the_pit()
    -- (5324,2800) in the hall, 270 beside it and 900 above
    assert(not NV.is_noroute("cellar", 5324, 2800, 3183), "a mark from the pit")
    assert(NV.bg_valid("cellar", 5324, 2800, 3183) == nil, "the hall's check comes")
    assert(NV.bg_valid("chest", 5324, 2800, 3183) == nil, "what the pit reached, too")
    -- (and down again: the pit's own marks are still right)
    assert(NV.is_noroute("cellar", 5400, 2500, 2284), "back in the pit")
end)

test("a scene with a fade in it drops them all, and the list is checked again", function()
    in_the_pit()
    NV.bg, NV.bg_cache, NV.bg_boxed = { key = "x" }, { x = 1 }, { x = 1, y = 1 }
    M.nav_forget()
    assert(next(NV.noroute) == nil and next(NV.reach) == nil, "no marks left")
    assert(NV.bg == nil and NV.bg_cache == nil and NV.bg_boxed == nil, "no half-done check, no old traces")
    assert(queued == 1 and NV.bgq[1] == "the list", "the current list again")
    assert(#logged == 1 and logged[1]:find("1 ", 1, true), tostring(logged[1]))
end)

test("...but never a list whose actors are gone", function()
    in_the_pit()
    stale, NV.bgq = true, { "a freed actor" }
    M.nav_forget()
    assert(queued == 0 and #NV.bgq == 0, "nothing to check until the list is made anew")
    assert(next(NV.noroute) == nil, "the marks go all the same")
end)

test("nothing marked: nothing said in the log", function()
    NV.noroute, NV.reach = {}, {}
    M.nav_forget()
    assert(#logged == 0 and queued == 1, "quiet")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
