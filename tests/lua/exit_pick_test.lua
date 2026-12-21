-- Unit test of an exit's goal (main.lua, NV.exit_pick): the place on the exit's trigger box
-- where the walker goes. A player's report (2026-11-30, 0.2.0): "can't find a route" to
-- Primrose's chapter 2 dungeon. The Secret Path's exit in F_Snow_2_2 is a box 300 x 100 and
-- 800 high, set into a rock: its mouth is a passage at the ground (401) under a rock whose top
-- is at 1013; the floor was looked for only 160 over to 240 under the box's middle (800) and
-- 40 inside its ends -- no place, the walker went for the actor inside the rock.
-- And Steingrad (2026-12-17): both exits' spawns stand at another level than their boxes,
-- and "the spawn's level first" took a floor nothing reaches (a ledge under a bridge, a
-- wall's top).
-- And Yvon's birthplace (2026-12-21): the cellar's passage stands on stairs going down under
-- a wall (no floor from above), the front door's in a house filled by an invisible volume.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\exit_pick_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: exit_pick_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local fn = source:match("(NV%.exit_pick = function%(.-\nend)\n")
assert(fn, "no NV.exit_pick in main.lua")
local NV = {}
local env = { NV = NV, math = math, table = table, ipairs = ipairs, type = type }
-- (the box's helpers it uses, and the constants: NV.EXIT_BODY up to the function)
for _, name in ipairs({ "box_local", "box_dist" }) do
    local h = assert(source:match("(NV%." .. name .. " = function%(.-\nend)\n"), "no NV." .. name)
    assert(load(h, "=" .. name, "t", env))()
end
assert(load(assert(source:match("(NV%.EXIT_BODY = .-)\nNV%.exit_pick = function"), "no NV.EXIT_BODY"), "=consts", "t", env))()
assert(load(fn, "=exit_pick", "t", env))()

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

-- Steingrad (T_Mount_L_A), the exit to the Steingrad-Höhen: the box at (1600,1050,990),
-- 64 x 500 x 800, forward (-1,0), across a bridge's deck (900, y 875..1225) between two
-- parapets (y 800..850 and 1250..1300, invisible walls on top to 1325). Under the deck's
-- edge, y <= 840, a ledge at 489 (the deck's underside at 700 shuts it off from above).
-- The spawn is 1650 away down the ramp, at (-80,1070,360) on its floor at 300.
local function bridge(x, y, hi, lo)
    local function at(z) return z <= hi and z >= lo end
    if x < 0 then return at(300) and 300 or false end            -- the ramp at the spawn
    if (y >= 800 and y <= 850) or (y >= 1250 and y <= 1300) then
        if hi >= 1325 then return at(1325) and 1325 or false end   -- a parapet's top
        if y <= 840 and at(489) then return 489 end
        return false
    end
    if y >= 875 and y <= 1225 then return at(900) and 900 or false end
    if y < 800 and at(489) then return 489 end
    return false
end

test("Steingrad: the bridge's deck, not the ledge under it at the far spawn's level", function()
    local x, y, z = NV.exit_pick(1600, 1050, 990, 32, 250, -1, 0, -80, 1070, bridge, 400, 360)
    assert(z == 900, "the deck: " .. tostring(z))
    assert(math.abs(x - 1600) < 1 and y >= 875 and y <= 1225, string.format("on the deck: (%s,%s)", x, y))
end)

-- Steingrad's other exit, to the pass: the box at (-2050,-2700,-510), 100 x 600 x 400, in
-- the street at -499; at its end (y >= -2450) a wall's top at -241. The spawn up the steps,
-- at (-1550,-2650,-240) on -299.
local function street(x, y, hi, lo)
    local function at(z) return z <= hi and z >= lo end
    if x > -1700 then return at(-299) and -299 or false end
    if y >= -2450 then return at(-241) and -241 or false end
    return at(-499) and -499 or false
end

test("Steingrad: the street the box stands in, not a wall's top at the spawn's level", function()
    local _, y, z = NV.exit_pick(-2050, -2700, -510, 50, 300, -1, 0, -1550, -2650, street, 200, -240)
    assert(z == -499 and y < -2450, string.format("the street: %s at y %s", tostring(z), tostring(y)))
end)

-- Felsfall (T_Cliff_L_A, 2026-12-18), the exit to the Felsfall-Unterland: the box at
-- (-2500,-1900,-1100), 64 x 600 x 400, forward (-1,0), across a wooden staircase (y -2040 to
-- -1800) that goes down from the landing at -999 (x >= -2000), where the spawn stands, to
-- -1228 under the box. At the box's end, beside the stairs, a rock with its top at -1126
-- (y -1700 to -1600); between them a drop to the lower town, out of reach; on the stairs'
-- other side a wall up to -845.
local function staircase(x, y, hi, lo)
    local function at(z) return z <= hi and z >= lo end
    if x >= -2000 and y >= -2100 and y <= -1600 then return at(-999) and -999 or false end
    if y >= -2040 and y <= -1800 then
        local z = -999 - (-2000 - x) * 0.458   -- (the steps)
        return at(z) and z or false
    end
    if y >= -1700 and y <= -1600 then return hi >= -1126 and at(-1126) and -1126 or false end
    if y >= -2100 and y < -2040 then return hi >= -845 and at(-845) and -845 or false end
    return false
end

test("Felsfall: the stairs the spawn walks down, not a rock's top nearer its level", function()
    local _, y, z = NV.exit_pick(-2500, -1900, -1100, 32, 300, -1, 0, -2000, -1900, staircase, 200, -900)
    assert(z and math.abs(z + 1228) < 2, "the stairs' foot: " .. tostring(z))
    assert(y >= -2040 and y <= -1800, "on the stairs: " .. tostring(y))
end)

test("a straight walk stops at a step too high, a wall and a drop", function()
    -- ground at 0; the box at (500,0,100) across x (y -200..200), the spawn at (0,0,50). In
    -- front of the box's middle (x >= 300, |y| <= 40) a platform 60 up, a wall (no room up to
    -- x 340) or a pit 100 deep: the walks to the middle fail there, the first one past it wins
    for _, kind in ipairs({ "step", "wall", "drop" }) do
        local function ground(x, y, hi, lo)
            local z = 0
            if x >= 300 and math.abs(y) <= 40 then
                if kind == "wall" and x < 340 then return false end
                z = (kind == "step") and 60 or (kind == "drop") and -100 or 0
            end
            return (z <= hi and z >= lo) and z or false
        end
        local calls = 0
        local function counted(x, y, hi, lo) calls = calls + 1; return ground(x, y, hi, lo) end
        local x, y, z = NV.exit_pick(500, 0, 100, 32, 200, 1, 0, 0, 0, counted, 200, 50)
        assert(x == 500 and z == 0 and math.abs(y) >= 90, string.format("%s: (%s,%s,%s)", kind, x, y, z))
        assert(calls < 100, kind .. ": " .. calls .. " floor probes")
    end
end)

test("a floor no body there fires is still the last resort", function()
    -- only a floor 50 over the box's top (300 + 200): taken, as nothing else is there
    local function over(x, y, hi, lo) return (550 <= hi and 550 >= lo) and 550 or false end
    local _, _, z = NV.exit_pick(0, 0, 300, 150, 50, 1, 0, 0, -400, over, 200, nil)
    assert(z == 550, "the one floor: " .. tostring(z))
end)

test("the box's very top is no place in it, only the last resort", function()
    -- a box 0..400 high; its middle filled up to 400, beside it (x >= 100) ground at 0
    local function filled(x, y, hi, lo)
        if x < 100 then return (hi >= 400 and lo <= 400) and 400 or false end
        return (0 <= hi and 0 >= lo) and 0 or false
    end
    local x, _, z = NV.exit_pick(0, 0, 200, 300, 50, 1, 0, 0, -400, filled, 200, nil)
    assert(z == 0 and x >= 100, string.format("the ground beside it: (%s,%s)", tostring(x), tostring(z)))
    local _, _, z2 = NV.exit_pick(0, 0, 200, 60, 50, 1, 0, 0, -400, filled, 200, nil)
    assert(z2 == 400, "nothing else: its top " .. tostring(z2))
end)

-- Yvon's birthplace (D_Mount_2_2, 2026-12-21), the passage to the cellar: the box at
-- (4850,1340,3025), 100 x 210 x 600, on a staircase that goes down from the hall (3101, x >=
-- 5400) to 2850 under it, between two walls (the body has y 1267 to 1403); over the stairs'
-- foot (x < 4950) the hall's wall from 3094 up: a trace from over it begins inside.
local function cellar(x, y, hi, lo)
    if y < 1267 or y > 1403 or (x < 4950 and hi > 3094) then return false end
    local z = (x >= 5400) and 3101 or math.max(2850, 3101 - (5400 - x) * 0.4564)
    return (z <= hi and z >= lo) and z or false
end

test("Yvon's cellar: the stairs the walk goes down, under a wall no trace from above passes", function()
    local x, y, z, tried = NV.exit_pick(4850, 1340, 3025, 50, 105, 1, 0, 5500, 1340, cellar, 300, 3250)
    assert(z and math.abs(z - 2850) < 1, "the stairs' foot: " .. tostring(z))
    assert(x == 4850 and y == 1340 and tried == 1, string.format("(%s,%s) after %s", x, y, tried))
end)

-- ...and its front door from the street (T_Mount_L_B): the box at (125,-400,200), 64 x 160 x
-- 400, behind the shut door (x 62 to 112, up to 400), in an invisible volume that fills the
-- house (x >= 100, z 200 to 400 = the box's top). The spawn on the street, 201.
local function house(x, y, hi, lo)
    if x >= 62 then return (hi >= 400 and lo <= 400) and 400 or false end   -- (else it begins inside)
    return (201 <= hi and 201 >= lo) and 201 or false
end

test("Yvon's front door: the spot in front of it, not the filled house's top", function()
    local x, y, z = NV.exit_pick(125, -400, 200, 32, 80, 1, 0, -120, -400, house, 200, 300)
    assert(z == 201, "on the street: " .. tostring(z))
    assert(y == -400 and x > 20 and x < 62, string.format("before the door: (%s,%s)", x, y))
end)

test("the spot in front only where the box has no floor, and only near it", function()
    -- ground at 0, the box at (500,0,100) with x 468 to 532; a fence all across at x 400 to
    -- 440: the ground in the box is the goal, whatever the walk
    local function fence(x, y, hi, lo)
        if x >= 400 and x <= 440 then return false end
        return (0 <= hi and 0 >= lo) and 0 or false
    end
    local x, _, z = NV.exit_pick(500, 0, 100, 32, 200, 1, 0, 0, 0, fence, 200, 50)
    assert(x == 500 and z == 0, string.format("in the box: (%s,%s)", tostring(x), tostring(z)))
    -- no floor from the fence on: the last spot before it (68 to 100 from the box)...
    local function blocked(from)
        return function(x, y, hi, lo)
            if x >= from then return false end
            return (0 <= hi and 0 >= lo) and 0 or false
        end
    end
    x, _, z = NV.exit_pick(500, 0, 100, 32, 200, 1, 0, 0, 0, blocked(400), 200, 50)
    assert(x and x < 400 and x >= 368 and z == 0, "in front of it: " .. tostring(x))
    -- ...but none from farther off: the walk stops 150 short, nothing found
    x = NV.exit_pick(500, 0, 100, 32, 200, 1, 0, 0, 0, blocked(320), 200, 50)
    assert(x == nil, "too far: " .. tostring(x))
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
