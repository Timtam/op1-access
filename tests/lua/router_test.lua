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
        local NV = Router.new(source, room(), { nobody = true })
        assert(Router.search(NV, x, 12, 0, 700, 12, 0) ~= "found", "the grid alone misses the doorway")
        -- (with the player's own body it is found without the door: NV.body_step)
        NV = Router.new(source, room())
        assert(Router.search(NV, x, 12, 0, 700, 12, 0) == "found", x .. ": the body doesn't find the doorway")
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

-- THE CORNER BESIDE THE CHURCH'S DOOR (user 2026-12-23, the Verlassene Kathedrale: "he finds
-- no way from here, why not?"). You at (0, 0), in a corner between a chest just opened, a
-- torch and the church's door. Out of it leads only the gap toward -y between torch and door,
-- 85 wide, the body 80. The step's lines lie 84 apart: the grid misses it unless you stand
-- within half a unit of its middle. Between torch and chest are 77, too little for the body,
-- but one thin line went through, to a shifted grid's start: the walk stood there and
-- planned the same way again, five times over.
local Follow = dofile(repo .. "/scripts/router-sim/follow.lua")
local function corner(gap)
    return World.load({
        box(3, -1500, 1500, -1500, 1500, -100, 0),     -- the ground
        box(3, -116, -44, -75, -3, 0, 300),            -- the torch
        box(3, gap - 44, 300, -1500, -22, 0, 400),     -- the door and the church's front
        box(3, 90, 300, -22, 300, 0, 400),
        box(3, -40, 90, 74, 200, 0, 300),              -- the chest
    })
end
local function walked(W, NV, node, R)
    local how, x, y, t = Follow.walk(W, NV, Follow.points(NV, R, node), 30)
    return how == "there", string.format("%s at (%.0f,%.0f) after %.1f s", how, x, y, t)
end

test("a gap just wide enough for the body, off the grid's lines: found, and walked", function()
    for _, t in ipairs({ { -600, -300 }, { -100, -900 }, { -900, 400 } }) do
        local W = corner(85)
        local NV = Router.new(source, W)
        local res, node, R = Router.search(NV, 0, 0, 0, t[1], t[2], 0)
        assert(res == "found", "no route: pops " .. tostring(R.pops))
        assert(not R.shifted, "over a shifted grid")
        local cells, pts = Router.cells(NV, R, node)
        assert(pts[2] and pts[2].y < -75 and math.abs(pts[2].x) < 5, "not out through the gap: " .. cells)
        assert((R.nbody or 0) > 0, "not by the body")
        local ok, how = walked(W, NV, node, R)
        assert(ok, how .. ": " .. cells)
    end
end)

test("a gap narrower than the body: no way, not over a shifted grid either", function()
    for _, gap in ipairs({ 78, 85 }) do   -- (85: a shim that can't push the body)
        local NV = Router.new(source, corner(gap), { nobody = gap == 85 })
        local res, _, R = Router.search(NV, 0, 0, 0, -600, -300, 0)
        assert(res ~= "found", gap .. " wide: found a way out, pops " .. tostring(R.pops))
        assert(gap == 85 or not R.shifted, gap .. " wide: a shifted grid's start past the chest's corner")
    end
end)

test("a step through a narrow gap costs more: the wide way round wins if it is as short", function()
    -- a wall with a gap 85 wide where the lines miss it by 10 and one 300 wide, both as far off
    local NV = Router.new(source, World.load({
        box(3, -1500, 1500, -1500, 1500, -100, 0),
        box(3, -1500, -250 - 32, 300, 340, 0, 400),
        box(3, -250 + 53, 110, 300, 340, 0, 400),
        box(3, 410, 1500, 300, 340, 0, 400),
    }))
    local res, node, R = Router.search(NV, 0, 0, 0, 0, 800, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local cells, pts = Router.cells(NV, R, node)
    for _, q in ipairs(pts) do assert(q.x > -100, "through the narrow gap: " .. cells) end
end)

test("the way to a shifted grid's start: as wide as the body, and on your floor", function()
    local function leg(solids, ax, ay, az, nobody)
        local t = { box(3, -1500, 1500, -1500, 1500, -100, 0) }
        for _, b in ipairs(solids) do t[#t + 1] = b end
        local NV = Router.new(source, World.load(t), { nobody = nobody })
        NV.walls = { key = nil, list = {} }
        return NV.shift_leg_ok({ traces = 0 }, nil, nil, { x = 0, y = 0, z = 82 }, 0, ax, ay, az)
    end
    local down = World.load({ { 3, -1500, 1500, -1500, 1500, -900, 900,   -- a slope: 30 lower at (65, 65)
        { -1, 0, 0, 1500, 1, 0, 0, 1500, 0, -1, 0, 1500, 0, 1, 0, 1500, 0, 0, -1, 900,
          0.29424, 0, 0.95573, 0 } } })
    assert(leg({}, 65, 65, 0), "free ground")
    for _, nobody in ipairs({ false, true }) do
        assert(leg({ box(3, 20, 200, 20, 200, 0, 100) }, 65, 65, 100, nobody) == false, "on top of a crate")
        -- (two corners 77 apart, the way between them)
        assert(leg({ box(3, -30, 2.8, 57.2, 300, 0, 300), box(3, 57.2, 300, -30, 2.8, 0, 300) }, 65, 65, 0, nobody) == false,
            "through a gap narrower than the body")
        assert(leg({ box(3, -30, 0, 60, 300, 0, 300), box(3, 60, 300, -30, 0, 0, 300) }, 65, 65, 0, nobody) == true,
            "a gap 85 wide")
        local NV = Router.new(source, down, { nobody = nobody })
        NV.walls = { key = nil, list = {} }
        assert(NV.shift_leg_ok({ traces = 0 }, nil, nil, { x = 0, y = 0, z = 82 }, 0, 65, 65, -20), "a little downhill")
    end
end)

-- THE BODY DECIDES where the lines leave a doubt (2026-12-23; NV.route_slice). Until then a
-- straight step through a wall only the character's own profile sees was a step, dear, and most
-- of the walks to the game's chests that got stuck on their way did so at one.
local function level(...)
    return World.load({ box(3, -1500, 1500, -1500, 1500, -100, 0), ... })
end
local function way(W, x, y, tx, ty, tf, opts)
    local NV = Router.new(source, W, opts)
    local res, node, R = Router.search(NV, x, y, 0, tx, ty, tf or 0)
    local cells, pts
    if res == "found" then cells, pts = Router.cells(NV, R, node) end
    return cells, pts, R, NV, node
end

test("no straight step through a wall only the character's own profile sees", function()
    -- (the pub's wall closed, no doorway, the target behind it)
    local W = level(box(2, 0, 40, -1500, 1500, 0, 400))
    local cells, _, R = way(W, -300, 0, 400, 0)
    assert(not cells, "through the wall: " .. tostring(cells))
    assert((R.nthru or 0) > 0, "the body not asked")
    -- (a shim that can't push the body: a dear step, as before)
    cells = way(W, -300, 0, 400, 0, 0, { nobody = true })
    assert(cells and cells:find("S"), "without pushes: " .. tostring(cells))
end)

test("the profile's line blocked, but the body gets over: a step, a dear one", function()
    -- a stile right across: two steps of 40 up and two down; the line at the knee meets its top
    local cells = way(level(box(2, -40, 80, -1500, 1500, 0, 40), box(2, 0, 40, -1500, 1500, 0, 80)), -300, 0, 400, 0)
    assert(cells and cells:find("S"), "no way over the stile, or not marked S: " .. tostring(cells))
end)

test("a step grazing a post: beside the grid's line, where the body goes straight through", function()
    -- two walls only the profile sees, 86 apart, their middle 28 off the grid's line: along
    -- that the body, 80 wide, runs into the first one's corner
    local W = level(box(2, 0, 40, -1500, -15, 0, 400), box(2, 0, 40, 71, 1500, 0, 400))
    local cells, _, R, NV, node = way(W, -300, 0, 400, 0)
    assert(cells, "no way through the gap")
    local pts = Follow.points(NV, R, node)
    for i = 2, #pts do
        local a, b = pts[i - 1], pts[i]
        if (a.x - 20) * (b.x - 20) < 0 then
            local y = a.y + (b.y - a.y) * (20 - a.x) / (b.x - a.x)
            assert(math.abs(y - 28) <= 4, string.format("through the gap at y %.0f: %s", y, cells))
        end
    end
    local ok, how = walked(W, NV, node, R)
    assert(ok, how .. ": " .. cells)
end)

test("past a post it would slide round: a line it goes straight along first", function()
    -- a post on its edge, up to 2 beside the grid's line, between two walls: pushed along that
    -- line the body slides 42 aside round it, and so through
    local post = { 2, -20, 60, -78, 2, 0, 400, { 0.70711, 0.70711, 0, 15.556, -0.70711, 0.70711, 0, -12.728,
        0.70711, -0.70711, 0, 69.296, -0.70711, -0.70711, 0, 41.012, 0, 0, -1, 0, 0, 0, 1, 400 } }
    local W = level(post, box(3, 0, 40, -1500, -60, 0, 400), box(3, 0, 40, 100, 1500, 0, 400))
    local cells, pts, R, NV, node = way(W, -300, 0, 400, 0)
    assert(cells, "no way past the post")
    local aside
    local n = node
    while n and n.k ~= R.startk do
        if n.body then aside = n end
        n = R.came[n.k]
    end
    assert(aside and aside.pre and math.abs(aside.oy - 44) < 8, "not straight past it, after a step aside: " .. cells)
end)

test("a step aside goes through the middle of a gap, as far as 20 to each side show it", function()
    -- a gap 134 wide between two walls only the profile sees: 44 aside the body fits, 8 beside
    -- the first one's end
    local W = level(box(2, 0, 40, -1500, -4, 0, 400), box(2, 0, 40, 130, 1500, 0, 400))
    local cells, _, R, NV, node = way(W, -300, 0, 400, 0)
    assert(cells, "no way through the gap")
    local pts = Follow.points(NV, R, node)
    for i = 2, #pts do
        local a, b = pts[i - 1], pts[i]
        if (a.x - 20) * (b.x - 20) < 0 then
            local y = a.y + (b.y - a.y) * (20 - a.x) / (b.x - a.x)
            assert(y > 48 and y < 78, string.format("through the gap at y %.0f: %s", y, cells))
        end
    end
    assert(walked(W, NV, node, R), "stuck: " .. cells)
end)

-- D_Sea_2_1's low passage (2026-12-23): up a ramp under a slanted rock. At the ramp's top 162
-- are left over the grid's line, for a body 160 high that rests on the ramp by its round foot's
-- side; 44 beside it, 14 more
local function passage(more)
    local a, b, c = 0.226, 0.32, 217 + (more or 0)
    local l = math.sqrt(a * a + b * b + 1)
    return level({ 3, 0, 200, -110, 110, -100, 100, { -0.44721, 0, 0.89443, 0, 1, 0, 0, 200, 0, 1, 0, 110, 0, -1, 0, 110, 0, 0, -1, 100 } },
        box(3, 200, 1500, -1500, 1500, -100, 100),
        box(3, 0, 200, -1500, -110, 0, 500), box(3, 0, 200, 110, 1500, 0, 500),
        { 3, 0, 200, -110, 110, 0, 500, { a / l, b / l, -1 / l, -c / l, 0, 0, 1, 500, -1, 0, 0, 0, 1, 0, 0, 200, 0, 1, 0, 110, 0, -1, 0, 110 } })
end
test("up a slope under a low rock: where there is room for the head", function()
    local W = passage()
    local cells, pts, R, NV, node = way(W, -190, 0, 700, 0, 100)
    assert(cells, "no way through")
    local ok, how = walked(W, NV, node, R)
    assert(ok, how .. ": " .. cells)
    -- (the body by itself: stopped on the line, free beside it and under a higher rock; down
    -- again it is free too)
    assert(not NV.body_way(nil, {}, 70, 0, 35, 1, 0, 130), "under the rock")
    assert(NV.body_way(nil, {}, 70, 50, 35, 1, 0, 130), "beside it")
    NV = Router.new(source, passage(20))
    assert(NV.body_way(nil, {}, 70, 0, 35, 1, 0, 130), "under a higher one")
end)

-- a terrace 99 up behind a railing 74 high (Goldstade's: T_Sea_M_B): the floor over the
-- railing lies between the two, as a stair's does
local function terrace(...)
    return level(box(3, 0, 40, -1500, 1500, 0, 74), box(3, 40, 1500, -1500, 1500, 0, 99), ...)
end
test("a railing before a terrace is no stair: up the stairs beside it", function()
    local cells, pts = way(terrace(box(3, -80, 40, 500, 800, 0, 33), box(3, -40, 40, 500, 800, 0, 66)), -300, 0, 400, 0, 99)
    assert(cells, "no way up")
    for i = 2, #pts do
        local a, b = pts[i - 1], pts[i]
        assert((a.x - 20) * (b.x - 20) >= 0 or (a.y > 460 and b.y > 460), "over the railing: " .. cells)
    end
end)
test("...but where there is no other way, a dear step after all: better stuck once than none", function()
    local cells, _, R = way(terrace(), -300, 0, 400, 0, 99)
    assert(cells and cells:find("S"), "no way, or not marked S: " .. tostring(cells))
    assert((R.nthru or 0) > 0, "the body not asked")
    -- (the same at a step slid aside: the railing in a gap 86 wide, 22 off the grid's line)
    cells = way(terrace(box(3, -20, 60, -1500, -21, 0, 400), box(3, -20, 60, 65, 1500, 0, 400)), -300, 0, 400, 0, 99)
    assert(cells and cells:find("S~22"), "slid: " .. tostring(cells))
end)

-- ALL FOUR GRIDS AT ONCE (2026-12-23, Flammhuld: from in front of a house's door to the
-- tavern's no way, though the way back was found). A grid's columns lie 130 apart, shifted
-- ones 65 beside them; a passage 100 wide lets the body (80) through on one of the four only.
-- Each grid was searched by itself: a way over two of them was never found.
local function barrier(t, y0, y1, gaps)   -- a wall across the field, open 100 wide at these x
    local x = -1500
    for _, g in ipairs(gaps) do
        t[#t + 1] = box(3, x, g - 50, y0, y1, 0, 400)
        x = g + 50
    end
    t[#t + 1] = box(3, x, 1500, y0, y1, 0, 400)
end
local function field_with(add)
    local t = { box(3, -1500, 1500, -1500, 2500, -100, 0),
        box(3, -1540, -1500, -1500, 2500, -100, 400), box(3, 1500, 1540, -1500, 2500, -100, 400),
        box(3, -1500, 1500, -1540, -1500, -100, 400), box(3, -1500, 1500, 2500, 2540, -100, 400) }
    add(t)
    return World.load(t)
end
local function search_said(W, ...)
    local said = {}
    local NV = Router.new(source, W, { log = function(s) said[#said + 1] = s end })
    local res, node, R = Router.search(NV, ...)
    return res, node, R, NV, table.concat(said, "\n")
end

test("two narrow ways, each on another grid: found over all four at once, and walked", function()
    -- (the first fits the columns through the start, the second the ones 65 beside them)
    local W = field_with(function(t) barrier(t, 400, 600, { 0 }); barrier(t, 1000, 1200, { 195 }) end)
    local res, node, R, NV = search_said(W, 0, 0, 0, 200, 1700, 0)
    assert(res == "found" and R.halves, "no route: pops " .. tostring(R.pops))
    local cells, pts = Router.cells(NV, R, node)
    assert(cells:find("1.5,8", 1, true), "not over the second grid: " .. cells)
    for _, q in ipairs(pts) do
        assert(not (q.y > 380 and q.y < 620 and math.abs(q.x) > 11), "not through the first way: " .. cells)
        assert(not (q.y > 980 and q.y < 1220 and math.abs(q.x - 195) > 11), "not through the second way: " .. cells)
    end
    for _, n in pairs(R.came) do   -- (3, not 3.0: the kept traces' keys are texts)
        assert(n.x % 1 ~= 0 or math.type(n.x) == "integer", "cell " .. tostring(n.x) .. "," .. tostring(n.y))
        assert(n.y % 1 ~= 0 or math.type(n.y) == "integer", "cell " .. tostring(n.x) .. "," .. tostring(n.y))
    end
    local ok, how = walked(W, NV, node, R)
    assert(ok, how .. ": " .. cells)
end)

test("room beside you for one shifted grid only, the narrow way on another: found all the same", function()
    local W = field_with(function(t)
        t[#t + 1] = box(3, -200, -60, -200, 200, 0, 400)   -- (you between two walls 120 apart)
        t[#t + 1] = box(3, 60, 200, -200, 200, 0, 400)
        t[#t + 1] = box(3, -200, 200, -240, -200, 0, 400)
        barrier(t, 700, 900, { 195 })
    end)
    local res, node, R, NV, said = search_said(W, 0, 0, 0, 200, 1500, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops) .. "\n" .. said)
    local ok, how = walked(W, NV, node, R)
    assert(ok, how .. ": " .. Router.cells(NV, R, node))
end)

test("no way: one search over all four grids, none again from beside you", function()
    for _, gap in ipairs({ 78, false }) do   -- (narrower than the body; a wall without a way)
        local W = field_with(function(t)
            if gap then
                t[#t + 1] = box(3, -1500, 195 - gap / 2, 700, 900, 0, 400)
                t[#t + 1] = box(3, 195 + gap / 2, 1500, 700, 900, 0, 400)
            else
                t[#t + 1] = box(3, -1500, 1500, 700, 900, 0, 400)
            end
        end)
        local res, _, R, _, said = search_said(W, 0, 0, 0, 200, 1500, 0)
        assert(res ~= "found", tostring(gap) .. ": found")
        local _, all4 = said:gsub("all four grids at once", "")
        assert(all4 == 1 and not said:find("shifted grid #", 1, true), tostring(gap) .. ":\n" .. said)
        assert(R.halves and #R.done == 1, "not over all four")
    end
end)

test("over all four grids: as near to the target as each of them by itself", function()
    -- (a chest in a wall: the way ends at a cell beside it, and one 175 away counts on its own
    -- grid -- the goal's cell there is another one than on the grid you stand on)
    local W = field_with(function(t) t[#t + 1] = box(3, -1500, 1500, 380, 700, 0, 400) end)
    local res, node, R = search_said(W, 0, 0, 0, 0, 500, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    assert(node.y == 2.5, "from row " .. tostring(node.y))
    assert(search_said(W, 0, 0, 0, 0, 540, 0) ~= "found", "from further than a cell and a half")
end)

test("half a step only where it is clear: not past a post, not over an edge", function()
    -- (a post between the grids' columns, an edge 60 down between their rows)
    local W = field_with(function(t)
        t[#t + 1] = box(3, 45, 85, 45, 85, 0, 300)
        barrier(t, 400, 600, { 195 }); barrier(t, 1000, 1200, { 0 })
    end)
    local res, node, R, NV = search_said(W, 0, 0, 0, 0, 1700, 0)
    assert(res == "found", "no route: pops " .. tostring(R.pops))
    local ok, how = walked(W, NV, node, R)
    assert(ok, how .. ": " .. Router.cells(NV, R, node))
    -- from a platform 98 high: no way down, whichever grid begins beyond its edge
    local P = field_with(function(t) t[#t + 1] = box(3, -300, 300, -300, 300, 0, 98) end)
    for _, sx in ipairs({ 0, 240 }) do
        assert(search_said(P, sx, 0, 98, 900, 0, 0) ~= "found", "off the platform from " .. sx)
    end
    assert(search_said(P, 900, 0, 0, 0, 0, 98) ~= "found", "up onto the platform")
    -- a trench 150 deep between two rows, a step over it clear: half a step leads into it
    local T = World.load({
        box(3, -1500, 1500, -1500, 20, -200, 0), box(3, -1500, 1500, 20, 110, -200, -150),
        box(3, -1500, 1500, 110, 1500, -200, 0),
        box(3, -1540, -1500, -1500, 1500, -200, 400), box(3, 1500, 1540, -1500, 1500, -200, 400),
        box(3, -1500, 1500, -1540, -1500, -200, 400), box(3, -1500, 1500, 1500, 1540, -200, 400),
    })
    assert(search_said(T, 0, 0, 0, 900, 65, -150) ~= "found", "down into the trench")
end)

-- (2026-12-23, House A in Stillschnee: between its door, a table and the wall not one whole step
-- is clear; the hidden item behind the table was reached through the house's outer wall)
test("two lanes half a step apart, no whole step across: half a step by itself", function()
    for _, off in ipairs({ 50, 65, 75 }) do
        for _, ab in ipairs({ { 280, 380 }, { 345, 435 } }) do   -- (both 100 wide; they overlap in x there)
            local a, b = ab[1], ab[2]
            local W = World.load({ box(3, -1500, 1500, -1500, 1500, -100, 0), box(3, -1000, -60, -1000, 1000, 0, 400),
                box(3, -60, b, -1000, -50, 0, 400), box(3, -60, a, 50, 1000, 0, 400),
                box(3, b, 1000, -1000, off - 50, 0, 400), box(3, a, 1000, off + 50, 1000, 0, 400),
                box(3, 1000, 1100, -1000, 1000, 0, 400) })
            local what = string.format("%d aside at %d-%d: ", off, a, b)
            local res, node, R, NV = search_said(W, 0, 0, 0, 900, off, 0)
            assert(res == "found" and R.halves, what .. "no route, pops " .. tostring(R.pops))
            local ok, how = walked(W, NV, node, R)
            assert(ok, what .. how .. ": " .. Router.cells(NV, R, node))
        end
    end
end)

test("NV.covered: a search over all four grids came by there, on that floor", function()
    local W = field_with(function() end)
    local _, _, R, NV = search_said(W, 0, 0, 0, 5000, 5000, 0)   -- (outside: no way, all of it searched)
    assert(R.halves and R.done and R.done[1] == R, "not over all four")
    for _, q in ipairs({ { 65, 65 }, { -65, 0 }, { 0, 65 }, { 130, 130 }, { 325, -195 }, { 0, 0 } }) do
        assert(NV.covered(R, q[1], q[2], 0), "not at " .. q[1] .. "," .. q[2])
        assert(not NV.covered(R, q[1], q[2], 400), "a floor up at " .. q[1] .. "," .. q[2])
        assert(not NV.covered({}, q[1], q[2], 0), "none searched yet")
    end
    assert(not NV.covered(R, 30, 30, 0), "between the grids' points")
    assert(NV.covered(R, 30, 30, 0, true) and NV.covered(R, 1010, -777, 0, true), "a spot of the trail")
    assert(not NV.covered(R, 1700, 0, 0, true), "beyond the wall")
end)

test("after all four grids: on from a start they didn't come by", function()
    local W = field_with(function() end)
    local NV = Router.new(source, W)
    NV.walls = { key = nil, list = {} }
    local function job(cells)
        local R = NV.route_job("walk", 900, 900, 0, 0, 0, 82)
        R.halves, R.whole, R.pops = true, true, 50
        for _, c in ipairs(cells) do R.closed[(c[1] * 8192 + c[2]) * 131] = true end
        return R
    end
    local N = NV.route_shift(job({ { 0, 0 } }), "box")
    assert(N and N.shift_i == 1 and not N.halves and N.px == 65 and N.py == 65 and #N.done == 1, "not the first start")
    N = NV.route_shift(job({ { 0, 0 }, { 0.5, 0.5 }, { -0.5, -0.5 } }), "box")
    assert(N and N.shift_i == 3, "not the first one it didn't come by: " .. tostring(N and N.shift_i))
    -- (the search without people, one from your trail: no further start)
    for _, k in ipairs({ "nopeople", "trailpre" }) do
        local R = job({ { 0, 0 } })
        R[k] = true
        assert(NV.route_shift(R, "box") == nil and #R.done == 1, k)
        R = job({ { 0, 0 } })
        R[k], R.halves = true, nil
        N = NV.route_shift(R, "box")
        assert(N and N.halves and N[k] == true, k .. ": not over all four grids")
    end
    -- (out of traces: nothing proven, no more tries)
    local R = job({ { 0, 0 } })
    assert(NV.route_shift(R, "cap") == nil and R.done == nil, "out of traces")
    -- what the tries before found goes along: the searches done, the nearest refused last leg
    local old = { closed = {}, px = 0, py = 0, pz = 82, legbest = {}, legbest_d = 150, legchk = true }
    R = job({ { 0, 0 } })
    R.done, R.near = { old }, old
    N = NV.route_shift(R, "box")
    assert(#N.done == 2 and N.done[1] == R and N.done[2] == old and N.near == old, "the former search is forgotten")
    R = job({ { 0, 0 } })
    R.near, R.legbest, R.legbest_d, R.legchk = old, {}, 140, true
    assert(NV.route_shift(R, "box").near == R, "its own nearest leg is forgotten")
    -- a shifted grid that got anywhere: over all four from its start, you still where you are
    R = job({ { 0, 0 } })
    R.halves, R.shifted, R.shift_i, R.near = nil, { x = -65, y = -65, z = 82 }, 1, old
    N = NV.route_shift(R, "box")
    assert(N.halves and N.shifted == R.shifted and N.shift_i == 1 and N.near == old, "where you are is forgotten")
end)

test("again from your trail: not from where the search came by; with the people again", function()
    local W = field_with(function() end)
    local NV = Router.new(source, W)
    NV.walls = { key = nil, list = {} }
    for i = 9, 0, -1 do NV.trail_add(-100 * i, 0, 82) end   -- (you came from (-900, 0))
    local function job()
        local R = NV.route_job("walk", 900, 900, 0, 0, 0, 82)
        R.whole, R.halves, R.pops = true, true, 50
        return R
    end
    local R = job()
    local N = NV.trail_retry(R)
    assert(N and N.trail_n == 1 and N.px == -300 and N.whole and N.trailpre, "not 250 back")
    local people = { { x = 500, y = 0, z = 82 } }
    R.blame, R.nopeople = people, true
    R.done, R.near = {}, { legbest = {}, legbest_d = 150, legchk = true }
    N = NV.trail_retry(R)
    assert(N.people == people and not N.nopeople, "without the people")
    assert(N.done == R.done and N.near == R.near, "the former searches are forgotten")
    -- the search came by at 250 back: from 700 back
    R = job()
    R.done = { R }
    R.closed[(-2.5 * 8192 + 0) * 131] = true
    N = NV.trail_retry(R)
    assert(N and N.trail_n == 2 and N.px == -700, "not 700 back: " .. tostring(N and N.px))
    -- ...and there too: no more
    R.closed[(-5.5 * 8192 + 0) * 131] = true
    assert(NV.trail_retry(R) == nil, "again from where it had been")
end)

test("no clear last leg anywhere: the nearest one of all the searches", function()
    local NV = Router.new(source, field_with(function() end))
    local a, b = { legbest = {}, legbest_d = 160, legchk = true }, { legbest = {}, legbest_d = 120, legchk = true }
    assert(NV.near_leg(a) == a and NV.near_leg({ legchk = true }) == nil, "its own")
    b.near = a
    assert(NV.near_leg(b) == b, "the nearer one")
    a.near = b
    b.near = nil
    assert(NV.near_leg(a) == b and NV.near_leg({ near = a, legchk = true }) == a, "the former one")
    b.legbest_d, a.near = 160, nil
    b.near = a
    assert(NV.near_leg(b) == a, "as near: the earlier one")
    assert(NV.near_leg({ legbest = {}, legbest_d = 90, legchk = "spot" }) == nil, "a side of a person or a chest")
    -- a chest behind a wall: the end keeps the nearest leg, from a cell of any grid
    local W = field_with(function(t) t[#t + 1] = box(3, -1500, 1500, 700, 720, 0, 400) end)
    local res, _, R, NV2, said = search_said(W, 30, 0, 0, 0, 800, 0, nil, true)
    assert(res ~= "found" and NV2.near_leg(R), "no nearest leg: " .. said)
    assert(NV2.near_leg(R).legbest_d < 160, "not the nearest: " .. NV2.near_leg(R).legbest_d)
end)

-- A CHEST FROM BEHIND (2026-12-23, Zeph's house in Klarach): it stands in a niche that is open
-- at its back only. Its own solid reaches 120 that way, so the leg to 80 short of its spot ran
-- into the chest itself: "a wall", and the way over the whole town went in through the house's
-- outer wall
local function niche(fence)
    local t = {
        box(3, -1500, 1500, -1500, 1500, -100, 0),
        box(3, -70, -50, -1500, 1500, 0, 400),         -- the house's front, before the chest
        box(3, -50, 200, 60, 80, 0, 400),              -- the niche's two sides
        box(3, -50, 200, -80, -60, 0, 400),
        Router.chest(0, 0, 0),
    }
    if fence then t[#t + 1] = box(3, 140, 150, -60, 60, 0, fence) end
    return World.load(t)
end
test("a chest from behind: its own box is no wall, a fence it opens across neither, a wall is", function()
    for _, y in ipairs({ -10, 0, 15 }) do
        for _, h in ipairs({ 0, 120 }) do
            local NV = Router.new(source, niche(h > 0 and h))
            local res, node, R = Router.search(NV, 700, y, 0, 0, 0, 0, nil, true)
            assert(res == "found" and (h > 0 or not R.nleg), string.format("from y %d, fence %d: %s, %s legs refused", y, h, res, tostring(R.nleg)))
            assert(R.px + node.x * NV.STEP + (node.ox or 0) > 150 and R.pops < 20, "another way: pops " .. R.pops)
        end
        local NV = Router.new(source, niche(400))
        local res, node, R = Router.search(NV, 700, y, 0, 0, 0, 0, nil, true)
        assert(res ~= "found" and NV.near_leg(R), string.format("from y %d: through the wall", y))
    end
end)
test("NV.chest_edge: how far a chest's own box reaches, toward each side", function()
    local NV = Router.new(source, niche())
    local d = 1 / math.sqrt(2)
    for _, q in ipairs({ { -1, 0, 40 }, { 1, 0, 120 }, { 0, 1, 50 }, { 0, -1, 50 }, { d, d, 50 / d }, { -d, -d, 40 / d },
        { 12 / 13, 5 / 13, 130 }, { 12 / 13, -5 / 13, 130 } }) do
        local r = NV.chest_edge(q[1], q[2])
        assert(math.abs(r - q[3]) < 1e-6, string.format("(%.2f,%.2f): %.1f, not %.1f", q[1], q[2], r, q[3]))
        -- (and so the solid itself has it: a ray from that side)
        local W = niche()
        local _, hit, oh = W.line_blocked(nil, nil, q[1] * (r + 5), q[2] * (r + 5), 250, 0, 0, 250, "pawn")
        assert(hit and math.abs(oh.Distance - 5) < 0.01, string.format("(%.2f,%.2f): the solid begins elsewhere", q[1], q[2]))
    end
end)

-- WHERE THE GAME OFFERS TO OPEN A CHEST (2026-12-23, its Blueprints): your box, 100 ahead, 32 to
-- each side, 18 to 146 over your feet, turned to one of four sides, touches the chest's solid or
-- the box before its lid
test("NV.open_face: which side to face for a chest, and how far on first", function()
    local NV = Router.new(source, niche())
    local C, I = NV.CHEST_BOXES, NV.ITEM_BOXES
    for _, q in ipairs({
        { C, -226, 0, 0, "1,0 0" }, { C, -240, 0, 0, "1,0 14" },       -- from the front: the box before its lid
        { C, 216, 0, 0, "-1,0 0" }, { C, 260, 40, 0, "-1,0 44" },      -- from behind
        { C, 0, 146, 0, "0,-1 0" }, { C, 60, -190, 0, "0,1 44" },      -- from its sides
        { C, -120, -120, 0, "0,1 0" }, { C, -120, 100, 0, "0,-1 0" },  -- off its front corners
        { C, 170, 100, 0, "nil" }, { C, -230, 90, 0, "nil" },          -- past a corner: no side helps
        { C, -130, 0, 200, "1,0 0" }, { C, -170, 0, 200, "1,0 34" },   -- from a ledge over it: its solid is 300 high
        { C, -90, 0, 285, "nil" }, { C, -90, 0, -130, "1,0 0" }, { C, -90, 0, -145, "nil" },
        { I, -130, 0, 0, "1,0 0" }, { I, 0, 160, 0, "0,-1 24" }, { I, 100, 100, 0, "nil" }, { I, -100, 0, 70, "nil" } }) do
        local fx, fy, need = NV.open_face(q[1], q[2], q[3], q[4])
        local got = fx and string.format("%d,%d %d", fx, fy, need) or "nil"
        assert(got == q[5], string.format("at (%d,%d), %d over it: %s, not %s", q[2], q[3], q[4], got, q[5]))
    end
end)
-- (a chest's spot in the corner of a room, "x" the body's way: behind a table that reaches over
-- its whole front, Goldstade's tavern -- no cell within one of its middle is free but outside)
local function tavern()
    return World.load({
        box(3, -1500, 1500, -1500, 1500, -100, 0),
        box(3, 125, 145, -600, 400, 0, 400),           -- the back wall, right behind the chest
        box(3, -600, 145, 60, 80, 0, 400),             -- the wall to its left
        box(3, -600, -580, -600, 80, 0, 400),          -- the room's other two, a doorway in the far one
        box(3, -600, -400, -620, -600, 0, 400), box(3, -240, 145, -620, -600, 0, 400),
        box(3, -170, -50, -200, 60, 0, 90),            -- the table before the chest
        box(3, -50, 125, -200, -110, 0, 90),           -- and one beside it
        Router.chest(0, 0, 0),
    })
end
test("a chest behind tables: the way ends where the game opens it, not at its middle", function()
    for _, s in ipairs({ { -350, -900 }, { -320, -350 }, { -480, -200 } }) do
        local W = tavern()
        local NV = Router.new(source, W)
        local res, node, R = Router.search(NV, s[1], s[2], 0, 0, 0, 0, nil, true)
        assert(res == "found", string.format("from (%d,%d): %s", s[1], s[2], res))
        local o = R.opens
        assert(o and o.x < -205 and o.y > -200, "it opens somewhere else: " .. (o and string.format("(%.0f,%.0f)", o.x, o.y) or "at its middle"))
        local pts = Follow.points(NV, R, node)
        assert(pts[#pts] == o, "the walk goes on to its middle")
        local how, x, y = Follow.walk(W, NV, pts, 60)
        assert(how == "there" and NV.open_face(NV.CHEST_BOXES, x, y, 0), string.format("%s at (%.0f,%.0f)", how, x, y))
    end
    -- without the game's rule (a person there, say): no way, only the nearest refused leg
    local res = Router.search(Router.new(source, tavern()), -350, -900, 0, 0, 0, 0, nil, "item")
    assert(res ~= "found", "a hidden item is not opened across a table")
end)
-- the way ends where "Open" comes up, not a step before it; and from where you stand, if it
-- opens there
test("the way to a chest: on to where it opens; none when it opens from the start", function()
    local W = World.load({ box(3, -1500, 1500, -1500, 1500, -100, 0), Router.chest(0, 0, 0) })
    for _, x in ipairs({ -765, -790, -820 }) do   -- (cells 245 to 300 before it)
        local NV = Router.new(source, W)
        local res, node, R = Router.search(NV, x, 0, 0, 0, 0, 0, nil, true)
        local o = res == "found" and R.opens
        local need = o and select(3, NV.open_face(NV.CHEST_BOXES, o.x, o.y, 0))
        assert(need == 0, string.format("from %d: %s, %s to go", x, o and string.format("(%.0f,%.0f)", o.x, o.y) or res, tostring(need)))
    end
    local NV = Router.new(source, World.load({ box(3, -1500, 1500, -1500, 1500, -100, 0) }))
    local res, node, R = Router.search(NV, 125, 0, 0, 0, 0, 0, nil, "item")
    assert(res == "found" and node.k == R.startk and R.opens and R.opens.x == 125, "a hidden item right before you: " .. res)
end)
-- (a hidden item in Klarach lies behind a hedge: "Arrived" 168 from it, on the wrong side)
test("a hidden item behind a hedge: the way ends on the side it can be picked up from", function()
    local NV = Router.new(source, World.load({
        box(3, -1500, 1500, -1500, 1500, -100, 0),
        box(3, 60, 150, -500, 700, 0, 90),             -- the hedge
    }))
    for _, y in ipairs({ -40, 0, 200 }) do
        local res, node, R = Router.search(NV, 600, y, 0, 0, 0, 0, nil, "item")
        assert(res == "found", res)
        local o = R.opens
        assert(o and NV.open_face(NV.ITEM_BOXES, o.x, o.y, 0) and o.x < 60, string.format("from y %d: %s", y,
            o and string.format("ends at (%.0f,%.0f)", o.x, o.y) or "ends at its middle"))
    end
end)
-- A CHEST UNDER A TERRACE (2026-12-23, Goldstade): its own height is its floor; the trace from
-- over it began inside it and told nothing
test("a chest 200 under a terrace: its own floor is the goal, not the terrace over it", function()
    local t = {
        box(3, -1500, 1500, -1500, 1500, -100, 0),
        box(3, -1500, -200, -1500, 1500, 0, 200),      -- the terrace before it, steps down at one end
        box(3, -200, -190, -1500, 900, 200, 320),      -- its railing
        Router.chest(0, 0, 0),
    }
    for i = 1, 4 do t[#t + 1] = box(3, -300 + i * 100, -200 + i * 100, 900, 1500, 0, 200 - 40 * i) end
    local W = World.load(t)
    local NV = Router.new(source, W)
    assert(NV.target_floor(nil, {}, 0, 0, 0, true) == 0 and not NV.floor_at(nil, {}, 0, 0, 0), "the chest's floor")
    local res, node, R = Router.search(NV, -600, 0, 200, 0, 0, 0, nil, true)
    assert(res == "found" and node.z < 100, "it ends on the terrace: " .. tostring(node and node.z))
end)

test("a chest behind a wall: a cell where the body has no room is none it opens from", function()
    -- (D_Cliff_3_2: a cell 5 from the wall on a ledge over the chest; the body stops 40 from the
    -- wall, and from there nothing opens. The walk stood there, against it)
    local t = { box(3, 0, 1500, -1500, 1500, -300, 0), box(3, -1500, 0, -1500, 1500, -300, -200),
        box(3, -40, -5, -1500, 1500, -200, 200), Router.chest(-140, -80, -200) }
    local NV = Router.new(source, World.load(t))
    local R = NV.route_job("walk", -140, -80, -200, 520, 0, 82)
    R.legchk = true
    local function cell(x) return NV.chest_cell(R, nil, nil, { x = (x - 520) / 130, y = 0, z = 0, k = "c" }) end
    assert(select(1, NV.opens_from(nil, nil, NV.CHEST_BOXES, 0, 0, 0, -140, -80, -200, 60)), "it doesn't reach over the wall")
    assert(not cell(0), "5 from the wall")
    -- (25 from a table that is in the way of nothing: there, only a little aside)
    t = { box(3, -1500, 1500, -1500, 1500, -300, 0), box(3, 225, 300, -1500, 1500, 0, 100), Router.chest(0, 0, 0) }
    NV = Router.new(source, World.load(t))
    R = NV.route_job("walk", 0, 0, 0, 1000, 0, 82)
    R.legchk = true
    assert(NV.chest_cell(R, nil, nil, { x = -800 / 130, y = 0, z = 0, k = "c" }) and math.abs(R.opens.x - 185) < 4,
        "beside the table: " .. tostring(R.opens and R.opens.x))
end)

-- (the offline world: D_Plain_3_Job lies on a volume two million wide, a minute to load)
test("a volume far wider than the level: loaded at once, there in every column", function()
    local t0 = os.clock()
    local W = World.load({ box(3, -500, 500, -500, 500, 0, 20), box(2, -1e6, 1e6, -1e6, 1e6, -200, -100) })
    assert(os.clock() - t0 < 1, string.format("%.1f s to load", os.clock() - t0))
    for _, q in ipairs({ { 0, 0, 20 }, { 5000, -5000, -100 }, { -900000, 900000, -100 } }) do
        local _, hit, oh = W.line_blocked(nil, nil, q[1], q[2], 300, q[1], q[2], -300, "pawn")
        assert(hit and math.abs(300 - oh.Distance - q[3]) < 0.01, q[1] .. "," .. q[2] .. ": " .. tostring(hit and 300 - oh.Distance))
    end
    local _, hit = W.line_blocked(nil, nil, 0, 0, -50, 0, 0, -300)
    assert(not hit, "seen on channel 0")
    local _, push = W.sweep(100000, 0, 100, 100000, 0, -300, 40, 80, "pawn")
    assert(push, "nothing under the body out there")
end)

test("a cell between the grids in the log's lines", function()
    local W = field_with(function(t) t[#t + 1] = box(3, -1500, 1500, 700, 720, 0, 400) end)
    local said = {}
    local NV = Router.new(source, W, { log = function(s) said[#said + 1] = s end })
    local R = NV.route_job("walk", 0, 850, 0, 0, 0, 82)
    local c = { x = 0.5, y = 4.5, z = 0, k = "none" }
    R.legchk = true
    assert(NV.goal_leg_ok(R, nil, nil, c) == false, "through the wall")
    R.ofl = 500
    assert(NV.goal_floor_ok(R, nil, nil, c) == false, "a floor up")
    assert(#said == 2 and said[1]:find("cell 0.5,4.5", 1, true) and said[2]:find("cell 0.5,4.5", 1, true), table.concat(said, "\n"))
end)

-- THE RAMP AT A HOUSE'S DOOR (user 2026-12-23, Nordkamp: from the door every shop without a
-- keeper "not reachable"). From where you stand the ground stays level for 50, then falls by
-- 98 within 100: halfway to the next cell it is still 24 off the middle height, which the
-- shops' own rule took for a ledge.
local function door_ramp(edge)
    local k = 1 / math.sqrt(1 + 0.98 * 0.98)
    local s = {
        box(3, -50, 200, -300, 300, 0, 100),           -- before the door
        box(3, -1500, -50, -300, 300, -100, 2),        -- the street
        box(3, 200, 260, -300, 300, 0, 500),           -- the house
        box(3, -1500, 260, 300, 340, -100, 500),       -- (no way round)
        box(3, -1500, 260, -340, -300, -100, 500),
    }
    if not edge then   -- the ramp: z = 100 + 0.98 (x + 50), x -150..-50
        s[#s + 1] = { 3, -150, -50, -300, 300, 0, 100,
            { -1, 0, 0, 150, 1, 0, 0, -50, 0, -1, 0, 300, 0, 1, 0, 300, 0, 0, -1, 0, -0.98 * k, 0, k, 149 * k } }
    end
    return World.load(s)
end
test("to a shop without a keeper: down the ramp at a house's door, but not off a ledge", function()
    local NV = Router.new(source, door_ramp())
    local res, node, R = Router.search(NV, 0, 0, 100, -900, 0, 2, nil, "stepin")
    assert(res == "found", "the ramp: no route, pops " .. tostring(R.pops))
    -- (and up again, from the street)
    res, node, R = Router.search(NV, -910, 0, 2, 100, 0, 100, nil, "stepin")
    assert(res == "found", "up the ramp: no route, pops " .. tostring(R.pops))
    NV = Router.new(source, door_ramp(true))
    res, node, R = Router.search(NV, 0, 0, 100, -900, 0, 2, nil, "stepin")
    assert(res ~= "found", "off the ledge")
    res, node, R = Router.search(NV, -910, 0, 2, 100, 0, 100, nil, "stepin")
    assert(res ~= "found", "up the ledge")
end)

-- STUCK WHERE THE RAY SEES NOTHING: the body says what is in the way (NV.body_stop), and
-- NV.learn_wall keeps the next route out of there
local function stuck(W, nobody)
    local NV = Router.new(source, W, { nobody = nobody })
    local code = assert(source:match("(NV%.wall_line = function%(.-\nNV%.learn_wall = function%(.-\nend)\n"), "no NV.learn_wall")
    NV.mod.actor_people = nil
    assert(load(code, "=learn_wall", "t", setmetatable({ NV = NV, M = NV.mod, line_blocked = W.line_blocked, NV_TRACE = "pawn",
        StaticFindObject = function() return {} end, log = function() end }, { __index = _G })))()
    NV.walls = { key = nil, list = {} }
    return NV
end
test("stuck with nothing before the ray: a gap narrower than the body, a low fence", function()
    local ground = box(3, -1500, 1500, -1500, 1500, -100, 0)
    local gap = { ground, box(3, 60, 130, 38.5, 400, 0, 300), box(3, 60, 130, -400, -38.5, 0, 300) }   -- 77 wide
    local fence = { ground, box(2, 60, 70, -400, 400, 0, 60) }
    for name, s in pairs({ gap = gap, fence = fence }) do
        local NV = stuck(World.load(s))
        local d = NV.body_stop(nil, 0, 0, 82, 1, 0, 90)
        assert(d and d >= 0 and d < 60, name .. ": " .. tostring(d))
        -- walking on to a point behind it: a wall is learned there, across the way
        NV.path, NV.wp, NV.goal = { { x = 0, y = 0 }, { x = 300, y = 0 }, { x = 700, y = 0 } }, 2, { x = 700, y = 0, z = 0 }
        assert(NV.learn_wall(nil, 0, 0, 82), name .. ": nothing learned")
        assert(NV.walls_cross(NV.walls.list, 0, 0, 200, 0), name .. ": the wall isn't across the way")
        assert(not NV.walls_cross(NV.walls.list, -20, -200, -20, 200), name .. ": nor in the place you stand in")
        -- a shim that can't push: as before, nothing
        NV = stuck(World.load(s), true)
        NV.path, NV.wp, NV.goal = { { x = 0, y = 0 }, { x = 300, y = 0 }, { x = 700, y = 0 } }, 2, { x = 700, y = 0, z = 0 }
        assert(not NV.learn_wall(nil, 0, 0, 82), name .. ": learned without pushes")
    end
end)
test("askew before a doorway: no wall across it", function()
    local W = World.load({ box(3, -1500, 1500, -1500, 1500, -100, 0),
        box(3, 60, 130, 72, 400, 0, 300), box(3, 60, 130, -400, -28, 0, 300) })   -- 100 wide, its middle 22 aside
    local NV = stuck(W)
    assert(NV.body_stop(nil, 0, 0, 82, 1, 0, 90) == nil, "the body gets through from 15 or 30 beside")
end)

-- AT THE CHEST, "OPEN, ENTER" ALREADY SAID: no step toward it (it pushed the user into that corner)
test("arrived with the item's prompt up: no step", function()
    local code = assert(source:match("(NV%.item_prompt_up = function%(.-\nend)\n"), "no NV.item_prompt_up")
    local NV, M = {}, {}
    assert(load(code, "=item_prompt_up", "t", setmetatable({ NV = NV, M = M }, { __index = _G })))()
    NV.prompt_is_item = function(ia) return ia.item end
    local ia = { addr = 0x1234, item = true }
    assert(not NV.item_prompt_up(ia), "no prompt")
    M.popup_said = "Open, Enter"
    M.popup_target_cls, M.popup_target_addr = "TreasureBoxBP_C", 0x1234
    assert(NV.item_prompt_up(ia), "this chest's prompt")
    M.popup_target_addr = 0x9999
    assert(not NV.item_prompt_up(ia), "another chest's")
    M.popup_target_cls = "HouseEnterTriggerBP_C"
    ia.item = false
    assert(not NV.item_prompt_up(ia), "a door's")
    assert(not NV.item_prompt_up(nil), "no item")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
