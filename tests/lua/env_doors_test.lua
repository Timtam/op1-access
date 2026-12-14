-- Unit test of the room code's doors (main.lua, M.env_in_house). A crash (user 2026-12-14,
-- Edelhof): the scene in which Barham gets the crystal ore built the level anew under the same
-- level ID. The doors, kept per level ID, were the old ones; after the router cleared the room
-- boxes for the new doors, the next room step read Actor_Room of an old, freed door -- an
-- access violation inside UE4SS that pcall can't catch. The doors must go with the kept door
-- list (M.find_all), and a door whose handle is no longer good must not be used.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\env_doors_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: env_doors_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local fn = source:match("(M%.env_in_house = function%(.-\nend)\n")
assert(fn, "no M.env_in_house in main.lua")

local level, doorlist = 83, {}
local entered = {}    -- door address -> IsHouseEnter
local M = { env = { t = -1 }, house_cache = {}, plane_cache = {}, house_cache_src = nil }
M.level_id = function() return level end
M.find_all = function(cls)
    assert(cls == "HouseEnterTriggerBP_C")
    return doorlist
end
M.handle = function(o) return { o = o, a = o.addr } end
M.handle_ok = function(h) return not h.o.freed end
M.house_is_zone = function(a) return false end
M.house_entered = function(a) return entered[a] == true end
local env = { M = M, math = math, ipairs = ipairs, pairs = pairs,
    read_actor_pos = function(o)
        assert(not o.freed, "a freed door was read")
        return o.x, o.y, o.z
    end }
assert(load(fn, "=env_in_house", "t", env))()

local failed, passed = 0, 0
local function test(name, f)
    local ok, err = pcall(f)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

local function door(addr, x, y) return { addr = addr, x = x, y = y, z = -170 } end

-- Barham's house and another, before the scene
local old_barham, old_house = door(0x100, -3912, 3350), door(0x200, -2232, 2180)
doorlist = { old_barham, old_house }

test("inside Barham's house: his door", function()
    entered[0x100] = true
    local inside, near, home = M.env_in_house(-3950, 3400, -170)
    assert(inside and home and home.o == old_barham, "his door")
    assert(near and near.o == old_barham, "the nearest door")
end)

test("the scene builds the level anew under the same ID: the new doors, not the old", function()
    M.house_cache[0x100] = { minx = 0 }          -- (a room box of the old door)
    old_barham.freed, old_house.freed = true, true
    local new_barham, new_house = door(0x300, -3912, 3350), door(0x400, -2232, 2180)
    doorlist = { new_barham, new_house }          -- (M.find_all scanned again)
    entered[0x300] = true
    local inside, near, home = M.env_in_house(-3950, 3400, -170)
    assert(inside and home and home.o == new_barham, "the new door: " .. tostring(home and home.a))
    assert(near.o == new_barham)
    assert(M.house_cache[0x100] == nil and M.house_cache_src == doorlist, "the room boxes go with the list")
end)

test("the same list again: not made again", function()
    local before = M.env.doors
    M.env_in_house(-3950, 3400, -170)
    assert(M.env.doors == before, "kept")
end)

test("a door freed under a list still kept: not used, the list made again next time", function()
    local list = doorlist
    list[1].freed = true
    local inside, near, home = M.env_in_house(-3950, 3400, -170)
    assert(not inside and home == nil and near == nil, "the freed door isn't used")
    assert(M.env.doors == nil, "made again next time")
    list[1].freed = nil
    inside, near, home = M.env_in_house(-3950, 3400, -170)
    assert(inside and home.o == list[1], "back")
end)

test("another level: its own doors", function()
    level = 84
    local d = door(0x500, 100, 100)
    doorlist = { d }
    local inside, near = M.env_in_house(120, 100, -170)
    assert(not inside and near and near.o == d)
end)

-- the navigator's list after such a scene (NV.list_stale): its targets' actors are gone too;
-- the keys that read their properties (an exit's m_nNextMapID) must build it again first
local sfn = source:match("(NV%.list_stale = function%(.-\nend)\n")
assert(sfn, "no NV.list_stale in main.lua")
local NV = { list = {}, list_t = 10, cat = 2 }
local senv = { NV = NV, M = M, ipairs = ipairs, NAV_CLASSES = { { name = "chest" }, { name = "exit" } } }
assert(load(sfn, "=list_stale", "t", senv))()
M.jump_t, M.marker_change_t = nil, nil

test("the navigator's list: a target gone makes it stale for the keys", function()
    local exit1, exit2 = door(0x600, 0, 0), door(0x700, 500, 0)
    NV.list = { { actor = exit1, h = M.handle(exit1) }, { actor = exit2, h = M.handle(exit2) } }
    assert(NV.list_stale(true) == false, "all there")
    exit2.freed = true
    assert(NV.list_stale(true) == "gone", "an exit gone")
    assert(NV.list_stale() == false, "the background check reads positions only: not asked")
end)

test("the navigator's list: a shop's keeper gone", function()
    local trig, keeper = door(0x800, 0, 0), door(0x900, 50, 0)
    NV.list = { { actor = trig, h = M.handle(trig), keeper = keeper, kh = M.handle(keeper) } }
    assert(NV.list_stale(true) == false)
    keeper.freed = true
    assert(NV.list_stale(true) == "gone")
end)

test("the navigator's list: entries without a handle (a marker on a spot) stay", function()
    NV.list = { { pos = { x = 1, y = 2, z = 3 } } }
    assert(NV.list_stale(true) == false)
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
