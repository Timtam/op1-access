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
    assert(#out == #raw + 2, "its three for the cell in it: " .. #out)
    at(out[2], -2170, -1360, "the cell before the doorway")
    at(out[3], -2070, -1400, "70 before the plane")
    at(out[4], -2000, -1400, "the doorway's centre")
    at(out[5], -1930, -1400, "70 behind it")
    at(out[6], -1910, -1340, "then on to the next cell")
end)

test("a cell just on the doorway's plane, in its frame: the middle line all the same", function()
    -- (2026-12-23, the academy's study: neither the step to that cell nor the one from it counted
    -- as going through, and the walk stood at the frame)
    local raw = { { x = -2260, y = -1440 }, { x = -2130, y = -1440, z = -460 }, { x = -2000, y = -1440, z = -460 },
                  { x = -1870, y = -1440, z = -460 }, { x = -1740, y = -1440 } }
    for _, back in ipairs({ false, true }) do
        local way = raw
        if back then way = { raw[5], raw[4], raw[3], raw[2], raw[1] } end
        local out = NV.through_open_doors(way, { DOOR })
        local s = back and -1 or 1
        assert(#out == 7, "the points: " .. #out)
        at(out[2], -2000 - 130 * s, -1440, "the cell before")
        at(out[3], -2000 - 70 * s, -1400, "70 before the plane")
        at(out[4], -2000, -1400, "the centre")
        at(out[5], -2000 + 70 * s, -1400, "70 behind")
        at(out[6], -2000 + 130 * s, -1440, "the cell behind")
    end
end)

test("the walk's own ends stay, however near to the doorway", function()
    local raw = { { x = -2030, y = -1420 }, { x = -1960, y = -1420 } }
    local out = NV.through_open_doors(raw, { DOOR })
    assert(#out == 5, "the points: " .. #out)
    at(out[1], -2030, -1420, "where you stand")
    at(out[5], -1960, -1420, "the target")
end)

test("from the other side: the points in walking order", function()
    local raw = { { x = -1700, y = -1400 }, { x = -1940, y = -1420, z = -460 }, { x = -2070, y = -1420, z = -460 },
                  { x = -2300, y = -1450 } }
    local out = NV.through_open_doors(raw, { DOOR })
    at(out[2], -1930, -1400, "70 before the plane, on the walk's side")
    at(out[3], -2000, -1400, "the centre")
    at(out[4], -2070, -1400, "70 behind")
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
