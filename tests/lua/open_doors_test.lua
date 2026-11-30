-- Unit test of the walk through open doorways (main.lua, NV.through_open_doors). The user
-- (2026-11-30, Haus Morlock): "the walker fought the doors, though one only had to walk
-- through". The manor's study rooms have doorways without a door of their own; the walk
-- stopped at each as at a shut door, pushed for "Öffnen, E", and was sent back to the same
-- door. Now the route goes straight through the doorway's middle.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\open_doors_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: open_doors_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local fn = source:match("(NV%.through_open_doors = function%(.-\nend)\n")
assert(fn, "no NV.through_open_doors in main.lua")
local NV = {}
assert(load(fn, "=through_open_doors", "t", { NV = NV, math = math, ipairs = ipairs }))()

local failed, passed = 0, 0
local function test(name, f)
    local ok, err = pcall(f)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function at(p, x, y, what)
    assert(p and math.abs(p.x - x) < 1e-6 and math.abs(p.y - y) < 1e-6,
        string.format("%s: (%s,%s), not (%d,%d)", what, p and p.x, p and p.y, x, y))
end

-- StudyRoom33's doorway: its plane through (-2000,-1400), facing +x
local DOOR = { name = "HouseEnterTriggerBP_StudyRoom33", cx = -2000, cy = -1400, cz = -420, nx = 1, ny = 0 }

test("a route across the doorway gets its middle line: 70 before, the centre, 70 behind", function()
    local raw = { { x = -2300, y = -1360 }, { x = -2170, y = -1360, z = -460 }, { x = -2040, y = -1350, z = -460 },
                  { x = -1910, y = -1340, z = -460 }, { x = -1700, y = -1300 } }
    local out = NV.through_open_doors(raw, { DOOR })
    assert(#out == #raw + 3, "three points more: " .. #out)
    at(out[3], -2040, -1350, "the cell before the doorway")
    at(out[4], -2070, -1400, "70 before the plane")
    at(out[5], -2000, -1400, "the doorway's centre")
    at(out[6], -1930, -1400, "70 behind it")
    at(out[7], -1910, -1340, "then on to the next cell")
end)

test("from the other side: the points in walking order", function()
    local raw = { { x = -1700, y = -1400 }, { x = -1940, y = -1420, z = -460 }, { x = -2070, y = -1420, z = -460 },
                  { x = -2300, y = -1450 } }
    local out = NV.through_open_doors(raw, { DOOR })
    at(out[3], -1930, -1400, "70 before the plane, on the walk's side")
    at(out[4], -2000, -1400, "the centre")
    at(out[5], -2070, -1400, "70 behind")
end)

test("a leg crossing the plane far beside the doorway, or a floor away, is left alone", function()
    -- (the plane goes on through the walls: a leg 400 to the side crosses another room)
    local beside = { { x = -2100, y = -1000, z = -460 }, { x = -1900, y = -1000, z = -460 } }
    assert(#NV.through_open_doors(beside, { DOOR }) == 2, "beside the doorway")
    local above = { { x = -2100, y = -1400, z = 40 }, { x = -1900, y = -1400, z = 40 } }
    assert(#NV.through_open_doors(above, { DOOR }) == 2, "a floor above")
end)

test("each doorway once; no doorways, no change", function()
    local raw = { { x = -2100, y = -1400 }, { x = -1900, y = -1400 }, { x = -2100, y = -1400 } }
    local out = NV.through_open_doors(raw, { DOOR })
    assert(#out == 6, "through it once (the way back is a new walk): " .. #out)
    assert(NV.through_open_doors(raw, {}) == raw and NV.through_open_doors(raw, nil) == raw, "nothing to do")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
