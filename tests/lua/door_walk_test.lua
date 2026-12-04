-- Unit test of a door's height for a walk to it (main.lua, NV.door_walk_z). The user
-- (2026-12-02, Victorskuhl): the walk to the inn said "Nicht erreichbar, kein Weg gefunden",
-- 432 from its door on the same street. The inn's trigger stands at z 1240, its room's floor
-- a step up at 1000, the street at 801 (the level's collision rebuilt): the router takes a
-- cell as the goal only within 300 of the goal's height, so no street cell ever was one.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\door_walk_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: door_walk_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local fn = source:match("(NV%.door_walk_z = function%(.-\nend)\n")
assert(fn, "no NV.door_walk_z in main.lua")
local NV, M = {}, { pfoot = 82 }
-- the door's own mesh (DoorObj): read raw through the shim -- a stub with one door
local DOORS = {}   -- trigger address -> { x, y, z } of its door mesh
local shim = {
    Peek = function(a, kind) for ta, _ in pairs(DOORS) do if a == ta + 0x450 then return ta + 0x1000 end end return 0 end,
    ActorLoc = function(a) for ta, d in pairs(DOORS) do if a == ta + 0x1000 then return d[1], d[2], d[3] end end end,
}
local env = { NV = NV, M = M, math = math, shim = shim, type = type }
assert(load(source:match("(NV%.DOOR_PROBE = %d+)\n") .. "\n" .. fn, "=door_walk_z", "t", env))()
for _, name in ipairs({ "door_mesh_pos", "plane_at_door", "house_spot" }) do
    local f2 = source:match("(M%." .. name .. " = function%(.-\nend)\n")
    assert(f2, "no M." .. name .. " in main.lua")
    assert(load(source:match("(M%.DOOR_OBJ = 0x%x+)\n") .. "\n" .. f2, "=" .. name, "t", env))()
end

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

-- Victorskuhl's inn: the door's plane at x -2137; the street west of it at 801, the inn's
-- floor east of it at 1000. floor_at as NV.floor_at: the first floor from z + 50 down to
-- z - 400, else nil. (asked: the probe points, for the test)
local asked = {}
local function inn(x, y, z)
    asked[#asked + 1] = { x = x, y = y, z = z }
    local fl = (x < -2137) and 801 or 1000
    if fl <= z + 50 and fl >= z - 400 then return fl end
    return nil
end
local DX, DY, DZ = -2137, -1397, 1240

test("the inn from the street: the street before the door, not the trigger's 1240", function()
    asked = {}
    local z = NV.door_walk_z(DX, DY, DZ, -2257, -982, inn)
    assert(z == 801 + 82, "z " .. tostring(z))
    -- probed 60 toward you: (-2137,-1397) + 60 x the way to (-2257,-982)
    local p = asked[1]
    assert(math.abs(math.sqrt((p.x - DX) ^ 2 + (p.y - DY) ^ 2) - 60) < 0.01 and p.x < DX, "the probe point")
end)

test("leaving the inn: the inn's own floor", function()
    local z = NV.door_walk_z(DX, DY, DZ, -1900, -1200, inn)
    assert(z == 1000 + 82, "z " .. tostring(z))
end)

test("a trigger near its floor keeps its height; nothing found keeps it too", function()
    local function low(x, y, z) return (801 <= z + 50 and 801 >= z - 400) and 801 or nil end
    assert(NV.door_walk_z(0, 0, 880, 300, 0, low) == 880, "80 over the floor")
    assert(NV.door_walk_z(0, 0, 3000, 300, 0, function() return nil end) == 3000, "no floor under it")
    assert(NV.door_walk_z(0, 0, nil, 300, 0, low) == nil, "no height")
end)

-- the inn in the level's file (T_Forest_L_A): its trigger at (-2137.4,-1396.9,1240), its
-- BorderBox 10.25 into the house (+x), its door MrmMD_Anim_Door_A_Inn at (-2081.25,-1393.75,800);
-- the inn's counter, a shop trigger at the door, at (-2120,-1395,840)
local INN = 0x7000
DOORS[INN] = { -2081.25, -1393.75, 800 }

test("the inn's doorway plane goes through its door, at the door's height", function()
    local cx, cy, cz, moved = M.plane_at_door(-2127.125, -1396.875, 1240, 1, 0, M.door_mesh_pos(INN))
    assert(math.abs(cx - -2081.25) < 0.01 and math.abs(cy - -1396.875) < 0.01, string.format("(%.2f,%.2f)", cx, cy))
    assert(cz == 840 and math.abs(moved - 45.875) < 0.01, "z " .. cz .. ", moved " .. moved)
    -- the counter: 39 in front of the plane now -- outside (the inner test's 5 for a moved plane)
    local along = (-2120 - cx) * 1 + (-1395 - cy) * 0
    assert(along < -5, "the counter is in front of the door: " .. along)
end)

test("a door mesh that is not this trigger's leaves the plane alone", function()
    -- (beside the doorway, far along the normal, or a floor away)
    for _, d in ipairs({ { -2081, -1250, 800 }, { -1900, -1397, 800 }, { -2081, -1397, -200 } }) do
        local cx, cy, cz, moved = M.plane_at_door(-2127, -1397, 1240, 1, 0, d[1], d[2], d[3])
        assert(cx == -2127 and cy == -1397 and cz == 1240 and moved == 0, "moved by " .. moved)
    end
    local cx, _, cz, moved = M.plane_at_door(-2127, -1397, 1240, 1, 0, nil)
    assert(cx == -2127 and cz == 1240 and moved == 0, "no door")
end)

test("the inn's spot for the walk, the list and the radar: its door, 40 over the floor", function()
    local x, y, z, door = M.house_spot(INN, -2137.375, -1396.875, 1240)
    assert(door and x == -2081.25 and y == -1393.75 and z == 840, string.format("(%s,%s,%s)", x, y, z))
    -- (a trigger without a door of its own: its own position)
    local x2, y2, z2, door2 = M.house_spot(0x9000, -300, -1750, 40)
    assert(not door2 and x2 == -300 and y2 == -1750 and z2 == 40, "an open doorway")
    -- (the walk's goal height then: as high as the door's floor -- NV.door_walk_z keeps it)
    assert(NV.door_walk_z(x, y, z, -2257, -982, inn) == 840, "no probe needed")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
