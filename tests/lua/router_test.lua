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

-- EVENTS ON THE WAY (user 2026-12-21, the Weißwald: walked into the boss fight on the way to
-- a chest behind it). A box whose event would start (M.evt_box_fires' result) costs a lot
-- to step into: the route goes around it where it can, through it only where nothing else
-- leads on -- and then the node says which event (node.ev).
local function event_box(cx, cy, ex, ey, label)
    local ev = { a = 0xE0, kind = "main", label = label or "SC_MS_TEST_000100", slot = "A", type = 0 }
    ev.box = { cx = cx, cy = cy, cz = 90, ex = ex, ey = ey, ez = 100, fx = 1, fy = 0, name = ev.label, ev = ev }
    return { ev = ev }
end
-- does a leg of the route touch the box?
local function into(pts, b)
    for i = 2, #pts do
        local a, c = pts[i - 1], pts[i]
        for k = 0, 10 do
            local x, y = a.x + (c.x - a.x) * k / 10, a.y + (c.y - a.y) * k / 10
            if math.abs(x - b.cx) <= b.ex and math.abs(y - b.cy) <= b.ey then
                return string.format("(%.0f,%.0f)", x, y)
            end
        end
    end
end
local function field()
    return World.load({ box(3, -1500, 1500, -1500, 1500, -100, 0) })
end
-- a corridor |y| < 200 the whole field long: no way around anything across it
local function corridor()
    return World.load({
        box(3, -1500, 1500, -1500, 1500, -100, 0),
        box(3, -1500, 1500, 200, 260, 0, 400),
        box(3, -1500, 1500, -260, -200, 0, 400),
    })
end

test("an event on the straight way: around it, the node names no event", function()
    local E = event_box(0, 0, 100, 300)
    local NV = Router.new(source, field(), { events = { E } })
    local res, node, R = Router.search(NV, -800, 0, 0, 800, 0, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local cells, pts = Router.cells(NV, R, node)
    assert(node.ev == nil, "through the event: " .. cells)
    local hit = into(pts, E.ev.box)
    assert(not hit, "into the box at " .. tostring(hit) .. ": " .. cells)
end)

test("an event across the only way: through it, and the node says which", function()
    local E = event_box(0, 0, 100, 300)
    local NV = Router.new(source, corridor(), { events = { E } })
    local res, node, R = Router.search(NV, -800, 0, 0, 800, 0, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    assert(node.ev == E.ev, "no event named")
    assert((R.evt_hit or 0) > 0)
    assert(R.whole, "no way round looked for in the whole area")
end)

-- a wall across the field (x 0..60) with two gaps: the event in the near one, the other
-- 3000 off the straight way -- outside the first box (+9 cells) and the second (+20)
local function two_gaps()
    return World.load({
        box(3, -4000, 4000, -4000, 4000, -100, 0),
        box(3, 0, 60, -4000, -150, 0, 400),
        box(3, 0, 60, 150, 3000, 0, 400),
        box(3, 0, 60, 3300, 4000, 0, 400),
    })
end

test("the way round leaves the first box: the whole area finds it (NV.evt_widen)", function()
    local E = event_box(30, 0, 100, 150)
    local NV = Router.new(source, two_gaps(), { events = { E } })
    local res, node, R = Router.search(NV, -800, 0, 0, 800, 0, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local cells, pts = Router.cells(NV, R, node)
    assert(node.ev == nil, "through the event: " .. cells)
    assert(not into(pts, E.ev.box), "into the box: " .. cells)
    assert(R.whole, "not the whole area")
end)

test("the whole area runs out (of traces or time): the way through stands (NV.evt_fallback)", function()
    local E = event_box(0, 0, 100, 300)
    local NV = Router.new(source, corridor(), { events = { E } })
    NV.whole_time = function() return -1 end   -- (out of time at once: its cells are all cached)
    local res, node, R = Router.search(NV, -800, 0, 0, 800, 0, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    assert(node.ev == E.ev, "the way through lost")
    assert(not R.whole, "not the first box's job")
    local cells = Router.cells(NV, R, node)
    assert(cells:find("^%-?%d"), "no cells from the first job: " .. cells)
end)

test("the event itself as the target (its marker): walked into, no event named", function()
    local E = event_box(0, 0, 100, 300)
    local NV = Router.new(source, corridor(), { events = { E } })
    local res, node, R = Router.search(NV, -800, 0, 0, 0, 0, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    assert(node.ev == nil, "the target's own box counted")
end)

test("standing in an event's box: it doesn't count (it starts as you step IN)", function()
    local E = event_box(-700, 0, 300, 300)
    local NV = Router.new(source, corridor(), { events = { E } })
    local res, node, R = Router.search(NV, -800, 0, 0, 800, 0, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    assert(node.ev == nil, "the box around you counted")
end)

test("no events: the same route as before (nothing dear)", function()
    local NV = Router.new(source, corridor())
    local res, node, R = Router.search(NV, -800, 0, 0, 800, 0, 0)
    assert(res == "found" and node.ev == nil and (R.evt_hit or 0) == 0)
end)

test("a walk's points through an event: NV.path_event names it; into its middle: not", function()
    local E = event_box(0, 0, 100, 300)
    local NV = Router.new(source, corridor(), { events = { E } })
    local through = { { x = -800, y = 0 }, { x = 0, y = 600 }, { x = 800, y = 0 } }
    assert(NV.path_event(through, -800, 0, 82, 0) == nil, "past its end (and its margin)")
    through = { { x = -800, y = 0 }, { x = 800, y = 0 } }
    assert(NV.path_event(through, -800, 0, 82, 0) == E.ev, "straight through")
    assert(NV.path_event({ { x = -800, y = 0 }, { x = 0, y = 0 } }, -800, 0, 82, 0) == nil, "to the event itself")
    assert(NV.path_event({ { x = -800, y = 0, z = 600 }, { x = 800, y = 0, z = 600 } }, -800, 0, 682, 600) == nil,
        "a floor above it")
end)

-- (user 2026-12-21, Susanna's house: the goal's event box lies right behind her door, and
-- the door's spot is in its margin -- the walk to the door must not ask about the goal itself)
test("a leg to a door: the walk's own target behind it is no event on the way", function()
    local E = event_box(300, 0, 100, 100)
    local NV = Router.new(source, corridor(), { events = { E } })
    local leg = { { x = -800, y = 0 }, { x = 110, y = 0 }, { x = 195, y = 0 } }
    assert(NV.path_event(leg, -800, 0, 82, 0) == E.ev, "the door's spot is in the box's margin")
    assert(NV.path_event(leg, -800, 0, 82, 0, 300, 0) == nil, "the target's own box")
    assert(NV.path_event(leg, -800, 0, 82, 0, 900, 0) == E.ev, "another target: that event is on the way")
    -- the walk's door goal carries its target (NV.goal.fx/fy): the search's job knows it
    NV.goal = { x = 195, y = 0, z = 0, cat = "door", fx = 300, fy = 0 }
    local res, node, R = Router.search(NV, -800, 0, 0, 195, 0, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    assert(R.fx == 300 and R.fy == 0, "the job's final target " .. tostring(R.fx))
    assert(node.ev == nil, "the target's own box counted")
    assert(NV.goal_final("walk", 195, 0) == 300, "the walk's leg")
    assert(NV.goal_final("path", 195, 0) == nil and NV.goal_final("walk", 196, 0) == nil, "not another job")
    NV.goal = nil
end)

test("the walk asks first; pressed again (or later in this area) it goes", function()
    local NV = Router.new(source, corridor())
    local ev = { a = 0xE0 }
    NV.evt_ask, NV.evt_ok = nil, nil
    assert(NV.evt_gate(ev, 77, 149, 100) == "ask", "first")
    assert(NV.evt_gate(ev, 78, 149, 101) == "ask", "another target: asks for that one")
    assert(NV.evt_gate(ev, 77, 149, 102) == "ask", "the first target's ask was replaced")
    local how, why = NV.evt_gate(ev, 77, 149, 110)
    assert(how == "go" and why == "pressed again", "again within the time")
    how, why = NV.evt_gate(ev, 77, 149, 900)
    assert(how == "go" and why == "as you said", "after a battle, much later")
    assert(NV.evt_gate(ev, 77, 150, 901) == "ask", "another area")
    assert(NV.evt_gate(ev, 77, 150, 901 + NV.EVT_ASK_TIME + 1) == "ask", "too late: asks again")
end)

-- A PERSON BEHIND A WALL (user 2026-12-21, Goldstade: the old man in a house's side wing,
-- 100 inside its outer wall, which only the capsule's profile sees). A wall along y = 0 with
-- an opening at x 600..800; the person 150 behind it. The street cell in front of the wall
-- was within one cell of them: "Arrived" with the wall between.
local function walled(extra)
    local s = {
        box(3, -1500, 1500, -1500, 1500, -100, 0),     -- the ground
        box(2, -1500, 600, -20, 20, 0, 400),           -- the wall, west of the opening
        box(2, 800, 1500, -20, 20, 0, 400),            -- ...and east of it
    }
    for _, b in ipairs(extra or {}) do s[#s + 1] = b end
    return World.load(s)
end
local function last_pt(pts) return pts[#pts] end

test("a person behind a wall: not from the street cell in front of it, round through the opening", function()
    local NV = Router.new(source, walled())
    -- without the person's leg (as before): the cell in front of the wall
    local res, node, R = Router.search(NV, 0, -300, 0, 0, 150, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local _, pts = Router.cells(NV, R, node)
    assert(last_pt(pts).y < 0, "the old goal was in front of the wall")
    -- with it (NV.leg_target: "person"): on their side, and never through the wall
    res, node, R = Router.search(NV, 0, -300, 0, 0, 150, 0, nil, "person")
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local cells
    cells, pts = Router.cells(NV, R, node)
    assert(last_pt(pts).y > 20, "still in front of the wall: " .. cells)
    assert(not cells:find("S"), "through the wall: " .. cells)
    local via = false
    for _, q in ipairs(pts) do if q.x > 560 and q.x < 840 then via = true end end
    assert(via, "not through the opening: " .. cells)
end)

test("a person behind a counter: across it, from the front", function()
    -- the counter (both channels, 100 high) where the wall was: the leg at head height
    -- passes over it, as the game's pick does
    local W = World.load({
        box(3, -1500, 1500, -1500, 1500, -100, 0),
        box(3, -300, 300, -20, 20, 0, 100),
    })
    local NV = Router.new(source, W)
    local res, node, R = Router.search(NV, 0, -300, 0, 0, 150, 0, nil, "person")
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local cells, pts = Router.cells(NV, R, node)
    assert(last_pt(pts).y < 0, "went round the counter: " .. cells)
    assert((R.nleg or 0) == 0, "a leg refused at the counter")
end)

test("a step through a wall costs as much near the target too: round through the opening", function()
    -- (a target 250 behind the wall: every cell within one of it lies behind the wall;
    -- until 2026-12-21 a step through it within 250 of the target cost 8, and won)
    local NV = Router.new(source, walled())
    local res, node, R = Router.search(NV, 0, -300, 0, 0, 250, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local cells = Router.cells(NV, R, node)
    assert(not cells:find("S"), "through the wall: " .. cells)
end)

test("NV.leg_target: a person's leg is \"person\", a chest's true, a door's \"door\"", function()
    local NV = Router.new(source, walled())
    assert(NV.leg_target({ actor = { cls = "KSFieldNPCCharacter_C" } }, "npc") == "person", "a person")
    assert(NV.leg_target({ actor = { cls = "KSFieldNPCCharacter_C" } }, "marker") == "person", "a marked person")
    assert(NV.leg_target({ actor = { cls = "TreasureBoxBP_C" } }, "chest") == true, "a chest")
    assert(NV.leg_target({ actor = { cls = "HouseEnterTriggerBP_C" } }, "building") == "door", "a door")
    assert(NV.leg_target({ actor = { cls = "KSFieldNPCCharacter_C" } }, "spot") == false, "another side")
    assert(NV.leg_target({ actor = { cls = "LevelTrigger_C" } }, "exit") == false, "an exit")
end)

-- Yvon's room upstairs (D_Mount_2_2, 2026-12-21): its doorway is 100 wide in a wall 100
-- thick, the body 84, and from some spots no line of any of the 4 grids, slid by 22 or 44 or
-- not, passes it: they lie 9 to 12 off its middle. Its house door says where the middle is
-- (NV.door_slide).
test("a doorway hardly wider than the body: along its middle, by its house door", function()
    local function room(shut)
        return World.load({
            box(3, -1500, 1500, -1500, 1500, -100, 0),     -- the ground
            box(3, 0, 100, -1500, -50, 0, 400),            -- the wall, 100 thick
            box(3, 0, 100, 50, 1500, 0, 400),
            shut and box(3, 25, 45, -50, 50, 0, 300) or nil,   -- the door itself
        })
    end
    local function doors(open)
        return { doors = { { name = "door", x = 25, y = 0, z = 50, cx = 35, cy = 0, cz = 50, nx = 1, ny = 0, open = open } } }
    end
    for _, x in ipairs({ -650, -605, -585 }) do   -- (each lies otherwise to the wall)
        local NV = Router.new(source, room())
        assert(Router.search(NV, x, 12, 0, 700, 12, 0) ~= "found", "the grid alone misses the doorway")
        -- open: both ways through, on its middle line
        for _, way in ipairs({ 1, -1 }) do
            NV = Router.new(source, room(), doors(true))
            local res, node, R = Router.search(NV, x * way, 12, 0, 700 * way, 12, 0)
            assert(res == "found", x .. ": no route, pops " .. tostring(R.pops))
            local cells, pts = Router.cells(NV, R, node)
            for i = 2, #pts do
                local a, b = pts[i - 1], pts[i]
                for t = 0, 1, 0.1 do
                    local px, py = a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t
                    assert(px < 0 or px > 100 or math.abs(py) <= 12, string.format("(%.0f,%.0f): %s", px, py, cells))
                end
            end
        end
        -- shut: a door step (the walk opens it)
        NV = Router.new(source, room(true), doors(false))
        local res, node, R = Router.search(NV, x, 12, 0, 700, 12, 0)
        assert(res == "found", x .. ", shut: no route, pops " .. tostring(R.pops))
        local cells = Router.cells(NV, R, node)
        assert(cells:find("D"), "no door step: " .. cells)
    end
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
