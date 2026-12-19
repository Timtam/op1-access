-- Unit test of the walker's router on a made-up level (scripts/router-sim: the router cut
-- from main.lua, the traces answered from boxes). The user (2026-12-13, Stillschnee):
-- "Grüblerisches Mädchen" not reachable. Out of the pub's door the route went back in and
-- cut the door jamb diagonally out through the pub's wall, which channel 0 doesn't see;
-- the walk bumped, learned walls across the doorway and got shut in. Now a diagonal the
-- character's own profile calls blocked is no step, a straight step through such a wall
-- costs as much as a shut door, and a learned wall follows the surface it was learned at.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\router_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: router_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local repo = main_path:match("^(.-)[/\\]?scripts[/\\]Mods[/\\]OP1Access[/\\]Scripts[/\\]main%.lua$")
repo = (repo == nil or repo == "") and "." or repo
local World = dofile(repo .. "/scripts/router-sim/world.lua")
local Router = dofile(repo .. "/scripts/router-sim/router.lua")

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

-- a box solid: flags 1 = channel 0 sees it, 2 = the capsule's profile does
local function box(flags, x0, x1, y0, y1, z0, z1)
    return { flags, x0, x1, y0, y1, z0, z1,
        { -1, 0, 0, -x0, 1, 0, 0, x1, 0, -1, 0, -y0, 0, 1, 0, y1, 0, 0, -1, -z0, 0, 0, 1, z1 } }
end

-- The pub: its west wall (x 0..40) only the capsule's profile sees, a doorway 90 wide in
-- it (|y| < 45). In front of it a porch 130 deep between the wall and a railing that ends
-- just south of the doorway; the porch's steps along the wall graze it ("soft").
local function pub()
    return World.load({
        box(3, -1500, 1500, -1500, 1500, -100, 0),     -- the ground
        box(2, 0, 40, -1500, -45, 0, 400),             -- the wall, south of the doorway
        box(2, 0, 40, 45, 1500, 0, 400),               -- ...and north of it
        box(3, -150, -130, -60, 1500, 0, 120),         -- the porch's railing
    })
end
-- does a leg of the route go through the wall beside the doorway?
local function through_wall(pts)
    for i = 2, #pts do
        local a, b = pts[i - 1], pts[i]
        if (a.x - 20) * (b.x - 20) < 0 then
            local y = a.y + (b.y - a.y) * (20 - a.x) / (b.x - a.x)
            if math.abs(y) >= 45 then return string.format("(%.0f,%.0f)->(%.0f,%.0f) at y %.0f", a.x, a.y, b.x, b.y, y) end
        end
    end
end

test("out of the doorway along the porch: not back in and out through the wall", function()
    local W = pub()
    local NV = Router.new(source, W)
    -- (the target 3 cells from the wall: a goal right outside it is "within one cell" of
    -- the pub's own cells -- no leg is traced to a person, who may stand behind a counter)
    local res, node, R = Router.search(NV, -22, 0, 0, -412, -520, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local cells, pts = Router.cells(NV, R, node)
    for _, q in ipairs(pts) do
        assert(q.x < 0, "into the pub: " .. cells)
    end
end)

test("from inside the pub: out through the doorway", function()
    local W = pub()
    local NV = Router.new(source, W)
    local res, node, R = Router.search(NV, 108, 0, 0, -412, -520, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local cells, pts = Router.cells(NV, R, node)
    local bad = through_wall(pts)
    assert(not bad, "through the wall " .. tostring(bad) .. ": " .. cells)
end)

test("a straight step through the wall stays a step (dear): the only way still found", function()
    -- no doorway: the pub's wall closed, the target behind it -- "not reachable" would be
    -- wrong where the profile's wall is something the character can pass after all
    local W = World.load({
        box(3, -1500, 1500, -1500, 1500, -100, 0),
        box(2, 0, 40, -1500, 1500, 0, 400),
    })
    local NV = Router.new(source, W)
    local res, node, R = Router.search(NV, -300, 0, 0, 400, 0, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local cells = Router.cells(NV, R, node)
    assert(cells:find("S"), "the step through the wall is marked S: " .. cells)
end)

-- NV.wall_line: the learned wall's ends
local fn = source:match("(NV%.wall_line = function%(.-\nend)\n")
assert(fn, "no NV.wall_line in main.lua")
local NVw = {}
assert(load(fn, "=wall_line", "t", { NV = NVw, math = math }))()
local function near(x, y, ex, ey, what)
    assert(math.abs(x - ex) < 1 and math.abs(y - ey) < 1,
        string.format("%s: (%.1f,%.1f), not (%.0f,%.0f)", what, x, y, ex, ey))
end
local function ends(x1, y1, x2, y2, a, b, what)   -- either order
    if math.abs(x1 - a[1]) + math.abs(y1 - a[2]) > math.abs(x2 - a[1]) + math.abs(y2 - a[2]) then
        x1, y1, x2, y2 = x2, y2, x1, y1
    end
    near(x1, y1, a[1], a[2], what .. ", one end")
    near(x2, y2, b[1], b[2], what .. ", the other")
end

test("wall_line: both side lines hit -> along the surface, 100 each way, 15 behind it", function()
    -- the pub's wall from inside (Stillschnee's bump at (-1566,106), walking west)
    local x1, y1, x2, y2 = NVw.wall_line(-1590, 107, -1, 0, { -1590, 67 }, { -1590, 147 })
    ends(x1, y1, x2, y2, { -1605, 7 }, { -1605, 207 }, "the wall")
end)

test("wall_line: at a door jamb (one side line free) it ends at the hit, not across the doorway", function()
    -- (-1566,221) walking (-0.87,-0.50) into the jamb: the line on the doorway's side was free
    local vx, vy = -0.87, -0.50
    local l = math.sqrt(vx * vx + vy * vy)
    vx, vy = vx / l, vy / l
    local x1, y1, x2, y2 = NVw.wall_line(-1590, 207, vx, vy, { -1590, 161 }, nil)
    ends(x1, y1, x2, y2, { -1605, 207 }, { -1605, 7 }, "the wall")
    -- and the other way round (the free line on the other side)
    x1, y1, x2, y2 = NVw.wall_line(-1590, 207, vx, vy, nil, { -1590, 161 })
    ends(x1, y1, x2, y2, { -1605, 207 }, { -1605, 7 }, "mirrored")
end)

test("wall_line: no side line hits (a post) -> 50 each way across the walk", function()
    local x1, y1, x2, y2 = NVw.wall_line(100, 0, 1, 0, nil, nil)
    ends(x1, y1, x2, y2, { 115, -50 }, { 115, 50 }, "the post's wall")
end)

test("the walls learned at both jambs leave the doorway open", function()
    local NV = Router.new(source, pub())
    local walls = {}
    for _, e in ipairs({ { NVw.wall_line(0, -50, 1, 0, { 0, -90 }, nil) },   -- the south jamb, from outside
                         { NVw.wall_line(0, 50, 1, 0, nil, { 0, 90 }) } }) do   -- the north one
        walls[#walls + 1] = { x1 = e[1], y1 = e[2], x2 = e[3], y2 = e[4], z = 0 }
    end
    assert(not NV.walls_cross(walls, -100, 0, 100, 0), "through the doorway's middle")
    assert(not NV.walls_cross(walls, -100, 30, 100, 30), "through the doorway, 30 off its middle")
    assert(NV.walls_cross(walls, -100, -100, 100, -100), "through the wall beside it")
end)

-- A RAMP UNDER A BRIDGE (user 2026-12-15, Grab des Imperators: the purple chest "Nicht
-- erreichbar"). A ramp from a platform (300) down to a floor (-100), 300 wide with nothing
-- beside it, and a beam across it; going down, a cell's floor was traced from inside the
-- beam: "no room", the ramp ended there.
local function ramp(beam_x0, beam_x1, beam_lo, beam_hi)
    local k = 1 / math.sqrt(1.25)   -- the ramp's top: z = 300 + x / 2, x -800..0
    return World.load({
        box(3, 0, 600, -150, 150, 200, 300),                       -- the platform
        { 3, -800, 0, -150, 150, -200, 300,
            { -1, 0, 0, 800, 1, 0, 0, 0, 0, -1, 0, 150, 0, 1, 0, 150, 0, 0, -1, 200, -0.5 * k, 0, k, 300 * k } },
        box(3, -1500, -800, -150, 150, -200, -100),                -- the floor below
        box(3, beam_x0, beam_x1, -300, 300, beam_lo, beam_hi),     -- the beam across
    })
end

test("a ramp down under a beam: the floor under it is found", function()
    -- (the beam 190..290 over the ramp's -25..25: room for the body; the cell at x -640
    -- is traced from 205, inside the beam)
    local NV = Router.new(source, ramp(-650, -550, 190, 290))
    local res, node, R = Router.search(NV, 400, 0, 300, -1200, 0, -100)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local cells, pts = Router.cells(NV, R, node)
    local under = false
    for _, q in ipairs(pts) do
        if q.x >= -650 and q.x <= -550 and q.z < 100 then under = true end
    end
    assert(under, "not under the beam: " .. cells)
    assert((R.nbeam or 0) > 0, "no floor found under a beam")
end)

test("a beam too low for the head over the ramp: still no way", function()
    -- (its underside 110: the ramp's floor under it is -40..30, the head needs 150)
    local NV = Router.new(source, ramp(-680, -540, 110, 290))
    local res, _, R = Router.search(NV, 400, 0, 300, -1200, 0, -100)
    assert(res ~= "found", "found a way under it: pops " .. tostring(R.pops))
end)

test("the ledge rule under a beam: the ramp's floor between two cells is a slope", function()
    -- every probe of the step x -510 -> -640 begins inside the beam (from 45 + 160)
    local NV = Router.new(source, ramp(-700, -450, 190, 290))
    local R = { startk = -1, gcache3 = {}, traces = 0 }
    assert(NV.rise_ok(R, nil, nil, { z = 45, k = 0 }, -510, 0, -640, 0, -20), "taken for a ledge")
end)

-- THE HÖHLE DER ECHSENMENSCHEN (user 2026-12-19: the purple chest "Nicht erreichbar"). The
-- low tunnel to it begins with a diagonal bend ~100 wide between two blocking volumes,
-- and on the grid its only step was a diagonal whose two straight steps beside it ended
-- inside the volumes: the corner rule shut it.
-- a solid {nx*x + ny*y <= d} (within 1500 of the origin), z0..z1
local function halfplane(flags, nx, ny, d, z0, z1)
    return { flags, -1500, 1500, -1500, 1500, z0, z1,
        { -1, 0, 0, 1500, 1, 0, 0, 1500, 0, -1, 0, 1500, 0, 1, 0, 1500, 0, 0, -1, -z0, 0, 0, 1, z1,
          nx, ny, 0, d } }
end
-- a corridor 110 wide along the diagonal y = x, its walls only the capsule's profile sees
local function diagonal_corridor()
    local s = 0.70711
    return World.load({
        box(3, -1500, 1500, -1500, 1500, -100, 0),     -- the ground
        halfplane(2, s, -s, -55, 0, 400),              -- the wall north-west of it
        halfplane(2, -s, s, -55, 0, 400),              -- ...and south-east
    })
end

test("a diagonal passage: both straight steps beside it shut, the diagonal is the way", function()
    local NV = Router.new(source, diagonal_corridor())
    local res, node, R = Router.search(NV, -500, -500, 0, 500, 500, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local cells = Router.cells(NV, R, node)
    assert(cells:find("xt"), "not as a diagonal passage's steps: " .. cells)
end)

test("a diagonal passage narrower than the body: no way", function()
    local s = 0.70711
    local NV = Router.new(source, World.load({
        box(3, -1500, 1500, -1500, 1500, -100, 0),
        halfplane(2, s, -s, -35, 0, 400),              -- 70 wide: both side lines hit
        halfplane(2, -s, s, -35, 0, 400),
    }))
    local res, _, R = Router.search(NV, -500, -500, 0, 500, 500, 0)
    assert(res ~= "found", "found a way through: pops " .. tostring(R.pops))
end)

test("a start under a low ceiling: the floor under the player, not the ceiling", function()
    -- the tunnel's roof 200..600 over the floor: traced from 160 over the capsule, the start's
    -- floor was the roof, every first step a ledge, and no shifted grid started
    local NV = Router.new(source, World.load({
        box(3, -1500, 1500, -1500, 1500, -100, 0),
        box(3, -1500, 1500, -300, 300, 200, 600),      -- the roof
    }))
    local res, _, R = Router.search(NV, 0, 0, 0, 1000, 0, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops) .. ", ledges " .. tostring(R.nledge))
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
