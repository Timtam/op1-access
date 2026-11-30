-- Unit test of an exit's goal (main.lua, NV.exit_pick): the place on the exit's trigger box
-- where the walker goes. A player's report (2026-11-30, 0.2.0): "can't find a route" to
-- Primrose's chapter 2 dungeon. The Secret Path's exit in F_Snow_2_2 is a box 300 x 100 and
-- 800 high, set into a rock: its mouth is a passage at the ground (401) under a rock whose top
-- is at 1013; the floor was looked for only 160 over to 240 under the box's middle (800) and
-- 40 inside its ends -- no place, the walker went for the actor inside the rock.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\exit_pick_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: exit_pick_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local fn = source:match("(NV%.exit_pick = function%(.-\nend)\n")
assert(fn, "no NV.exit_pick in main.lua")
local NV = {}
assert(load(fn, "=exit_pick", "t", { NV = NV, math = math, table = table, ipairs = ipairs, type = type }))()

local failed, passed = 0, 0
local function test(name, f)
    local ok, err = pcall(f)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

-- the Secret Path's mouth: the box at (-900,3650,800), 150 x 50 x 400, yaw -90 (forward 0,-1);
-- ground 401 everywhere under it, a rock over y >= 3560 with its top at 1013 and its roof
-- (the passage's ceiling) at 806; the spawn at (-1350,3550,450)
local function mouth(x, y, hi, lo)
    local surfaces = {}
    if y >= 3560 then surfaces[#surfaces + 1] = 1013 end   -- the rock's top (from above)
    surfaces[#surfaces + 1] = 401                            -- the ground (in the passage too)
    for _, z in ipairs(surfaces) do
        if z <= hi and z >= lo then
            if z == 401 and y >= 3560 and hi > 806 then return false end   -- (the rock in the way)
            return z
        end
    end
    return false
end

test("the Secret Path's mouth: the passage at the ground, not the rock in the middle", function()
    local x, y, z = NV.exit_pick(-900, 3650, 800, 150, 50, 0, -1, -1350, 3550, mouth, 400, 450)
    assert(x and z == 401, "a place at the ground: " .. tostring(z))
    assert(x >= -950 and x <= -850 and y >= 3490 and y <= 3810, "on the box")
end)

test("an ordinary exit on flat ground: its spot nearest the spawn, as before", function()
    local function flat(x, y, hi, lo) return (100 <= hi and 100 >= lo) and 100 or false end
    -- a strip 2400 long along x, at (0,0,300), 200 high; the spawn at (700, -300)
    local x, y, z = NV.exit_pick(0, 0, 300, 1200, 50, 1, 0, 700, -300, flat, 200, 150)
    assert(z == 100 and math.abs(x - 700) < 1 and math.abs(y) < 1, string.format("(%s,%s,%s)", x, y, z))
end)

test("free ground only at a box's very end counts (the capsule reaches 10 past it)", function()
    -- a box 300 long along x at (0,0,200); free floor only beyond x = 140
    local function endonly(x, y, hi, lo) return (x >= 140 and 0 <= hi and 0 >= lo) and 0 or false end
    local x, _, z = NV.exit_pick(0, 0, 200, 150, 50, 1, 0, 500, 0, endonly, 200, 50)
    assert(z == 0 and x >= 140 and x <= 160, "the end: " .. tostring(x))
end)

test("two floors in a tall box: the one at the spawn's level", function()
    -- a bridge deck at 900 over a path at 300, the box 0..1200; the spawn on the path
    local function two(x, y, hi, lo)
        if 900 <= hi and 900 >= lo then return 900 end
        if 300 <= hi and 300 >= lo then return 300 end
        return false
    end
    local _, _, z = NV.exit_pick(0, 0, 600, 150, 50, 1, 0, 0, -400, two, 600, 380)
    assert(z == 300, "the path, not the deck: " .. tostring(z))
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
