-- Unit test of the walk through a level's own passages (NV.pass_pair, NV.via_bfs, NV.via_tick,
-- NV.via_search: cut from main.lua with the router, scripts/router-sim). The user
-- (2026-12-14, Orlicks Anwesen): "Truhe 3" not reachable. The manor is one level in four
-- parts that only its passages join; the router searched the part you stood in. Now a walk
-- it failed on plans a way through the passages, fewest first.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\via_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: via_test.lua <main.lua>")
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
local function eq(a, b, what)
    if a ~= b then error(string.format("%s: expected %s, got %s", what or "value", tostring(b), tostring(a)), 2) end
end
local function names(path)
    if not path then return "nil" end
    local t = {}
    for i, P in ipairs(path) do t[i] = P.name end
    return table.concat(t, ",")
end

-- the router's NV on an empty world (the pure parts need no traces)
local NV0 = Router.new(source, World.load({}))

-- ===== the pairing =====
-- the manor's exits as the game logs them ("EXIT ... my=6 next=7 map=86"): level 86
local function manor_exits()
    local function ex(name, my, nx, map, sx, sy)
        return { a = name, name = name, nmap = map, my = my, nx = nx, sx = sx, sy = sy, sz = 0 }
    end
    return {
        ex("B0", 4, 5, 86, -850, -3600), ex("B2", 5, 4, 86, 4500, -3550),
        ex("B1", 6, 7, 86, -830, -795), ex("C1", 7, 6, 86, 5150, -1750),
        ex("D0", 8, 9, 86, -300, -100), ex("D1", 9, 8, 86, 4500, -300),
        ex("Edelhof", 1, 3, 83, -2100, -1450),
    }
end

test("pairing: the passages into this level, each to its partner's spawn point", function()
    local ps = NV0.pass_pair(manor_exits(), 86)
    eq(#ps, 6, "passages (not the way out to Edelhof)")
    local by = {}
    for _, P in ipairs(ps) do by[P.name] = P end
    eq(by.B0.to, "B2", "B0's partner")
    eq(by.B0.arr.x, 4500, "B0 puts you at B2's spawn x")
    eq(by.C1.toname, "B1", "C1's partner")
    eq(by.C1.arr.y, -795, "C1 puts you at B1's spawn y")
    eq(by.Edelhof, nil, "the way out is no passage")
end)

test("pairing: no partner, no passage; two partners are flagged", function()
    local exits = manor_exits()
    exits[2].my = 42                      -- B2 renumbered: B0 has no partner now
    exits[#exits + 1] = { a = "X", name = "X", nmap = 83, my = 6, nx = 0, sx = 1, sy = 2, sz = 0 }   -- a second "6"
    local ps = NV0.pass_pair(exits, 86)
    local by = {}
    for _, P in ipairs(ps) do by[P.name] = P end
    eq(by.B0, nil, "B0 without its partner")
    eq(by.C1 and by.C1.dup, true, "C1: two exits with my = 6")
    eq(by.C1.toname, "B1", "the first of them")
    eq(#NV0.pass_pair(manor_exits(), nil), 0, "no level known: none")
end)

-- ===== the plan (a made-up search: which part a point lies in) =====
-- the manor's parts: the hall (B0, B1, the way out), the wing's north (C1, D1) and south
-- (B2) parts, the save point's rooms (D0). A passage's goal lies in its own part, it puts
-- you in its partner's.
local PART = { B0 = "hall", B1 = "hall", C1 = "north", D1 = "north", B2 = "south", D0 = "rooms" }
local ARRIVE = { B0 = "south", B1 = "north", C1 = "hall", D1 = "rooms", B2 = "hall", D0 = "north" }
local TO = { B0 = "B2", B2 = "B0", B1 = "C1", C1 = "B1", D0 = "D1", D1 = "D0" }
local function manor_passages(order)
    local ps = {}
    for i, n in ipairs(order or { "B0", "B1", "B2", "C1", "D0", "D1" }) do
        -- (x = the part's name as a stand-in for a position, y = what it is, for the log)
        ps[i] = { a = n, name = n, to = TO[n], x = PART[n], y = n, z = 0, arr = { x = ARRIVE[n], y = 0, z = 0 } }
    end
    return ps
end
local function part_search(log)
    return function(s, x, y)
        if log then log[#log + 1] = s.x .. ">" .. tostring(y) end
        return s.x == x
    end
end

test("plan: from the north part to a chest in the south part, through C1 then B0", function()
    local path = NV0.via_bfs({ x = "north", y = 0, z = 0, notarget = true }, { x = "south", y = 0, z = 0 },
        manor_passages(), part_search())
    eq(names(path), "C1,B0", "plan")
end)

test("plan: from the save point's rooms, three passages", function()
    local path = NV0.via_bfs({ x = "rooms", y = 0, z = 0 }, { x = "south", y = 0, z = 0 }, manor_passages(), part_search())
    eq(names(path), "D0,C1,B0", "plan")
end)

test("plan: the fewest passages, whatever the list's order", function()
    -- north -> rooms: D1 straight, not C1 / B1 round through the hall
    local path = NV0.via_bfs({ x = "north", y = 0, z = 0, notarget = true }, { x = "rooms", y = 0, z = 0 },
        manor_passages({ "D0", "C1", "B1", "B2", "B0", "D1" }), part_search())
    eq(names(path), "D1", "plan")
end)

test("plan: the target where you stand: an empty plan (unless it was searched already)", function()
    local path, n = NV0.via_bfs({ x = "hall", y = 0, z = 0 }, { x = "hall", y = 0, z = 0 }, manor_passages(), part_search())
    eq(path and #path, 0, "an empty plan")
    eq(n, 1, "one search")
end)

test("plan: the way back through a passage's partner is never tried", function()
    local log = {}
    NV0.via_bfs({ x = "north", y = "target", z = 0, notarget = true }, { x = "south", y = "target", z = 0 },
        manor_passages(), part_search(log))
    -- from the north part all six; from the hall (reached through C1) the target and B0 --
    -- not B1 (C1's partner: back north), nor D0 / D1 (taken from the north part), nor B2
    -- (B0's partner, taken with it)
    eq(table.concat(log, " "), "north>B0 north>B1 north>B2 north>C1 north>D0 north>D1 hall>target hall>B0 "
        .. "rooms>target south>target", "searches")
end)

test("plan: none when no passage leads to the target's part; none past maxn", function()
    local path, n = NV0.via_bfs({ x = "north", y = 0, z = 0 }, { x = "island", y = 0, z = 0 }, manor_passages(),
        part_search())
    eq(path, nil, "no plan")
    eq(n > 0, true, "searches made")
    eq(NV0.via_bfs({ x = "rooms", y = 0, z = 0 }, { x = "south", y = 0, z = 0 }, manor_passages(), part_search(), 2),
        nil, "three needed, two allowed")
end)

test("plan: out of time stops it", function()
    local calls = 0
    local path, n, why = NV0.via_bfs({ x = "north", y = 0, z = 0 }, { x = "south", y = 0, z = 0 }, manor_passages(),
        function() calls = calls + 1; if calls >= 3 then return nil end return false end)
    eq(path, nil, "no plan")
    eq(why, "time", "why")
    eq(n, 3, "searches")
end)

-- ===== the real search (NV.via_search) on a made-up level =====
-- three rooms in a row, x -1500..-520 (A), -480..480 (B), 520..1500 (C), parted by walls
-- with no way through; the floor at 0. P1 in A puts you in B, P2 in B puts you in C; their
-- partners lead back.
local function box(flags, x0, x1, y0, y1, z0, z1)
    return { flags, x0, x1, y0, y1, z0, z1,
        { -1, 0, 0, -x0, 1, 0, 0, x1, 0, -1, 0, -y0, 0, 1, 0, y1, 0, 0, -1, -z0, 0, 0, 1, z1 } }
end
local function rooms()
    return World.load({
        box(3, -1500, 1500, -500, 500, -100, 0),      -- the floor
        box(3, -520, -480, -500, 500, 0, 400),        -- the wall between A and B
        box(3, 480, 520, -500, 500, 0, 400),          -- ...between B and C
    })
end
local function rooms_passages()
    local function P(name, x, y, to, ax, ay)
        return { a = name, name = name, to = to, x = x, y = y, z = 0, arr = { x = ax, y = ay, z = 82 } }
    end
    return {
        P("P1back", -300, 300, "P1", -1100, 0),      -- in B, back to A
        P("P2back", 1100, 300, "P2", 300, -100),     -- in C, back to B
        P("P1", -1300, 0, "P1back", 0, 300),         -- in A, to B
        P("P2", 300, -300, "P2back", 1300, 0),       -- in B, to C
    }
end

test("search: from room A to a target in room C, through P1 then P2 (the level's traces)", function()
    local W = rooms()
    local NV = Router.new(source, W)
    NV.walls = { key = nil, list = {} }
    local n = 0
    local path = NV.via_bfs({ x = -1000, y = -200, z = 82 }, { x = 1300, y = -300, z = 0 }, rooms_passages(),
        function(s, x, y, z, lc)
            n = n + 1
            return (NV.via_search(s, x, y, z, lc, nil, nil))
        end)
    eq(names(path), "P1,P2", "plan")
end)

test("search: a spot's traces are shared by its searches", function()
    local W = rooms()
    local NV = Router.new(source, W)
    NV.walls = { key = nil, list = {} }
    local s = { x = -1000, y = -200, z = 82 }
    local ok1 = NV.via_search(s, 1300, -300, 0, nil, nil, nil)     -- room C: not from A
    local t1 = W.ntraces
    local ok2 = NV.via_search(s, 1000, 300, 0, nil, nil, nil)      -- room C again
    local t2 = W.ntraces - t1
    local ok3 = NV.via_search(s, -1300, 0, 0, nil, nil, nil)       -- P1, in A
    eq(ok1, false, "C from A")
    eq(ok2, false, "C from A again")
    eq(ok3, true, "P1 from A")
    eq(t2 < t1 / 10, true, string.format("the second search's traces (%d) against the first's (%d)", t2, t1))
end)

-- (2026-12-23: the last try goes over all four grids at once, NV.route_halves)
test("search: a narrow way on another grid, found over all four; its traces are the spot's too", function()
    -- a wall across room A with a way 100 wide, 65 beside the columns through the spot
    local W = World.load({
        box(3, -1500, 1500, -500, 1500, -100, 0),
        box(3, -1500, 145, 400, 600, 0, 400), box(3, 245, 1500, 400, 600, 0, 400),
        box(3, -1500, 1500, 1500, 1540, -100, 400), box(3, -1500, 1500, -540, -500, -100, 400),
        box(3, -1540, -1500, -540, 1540, -100, 400), box(3, 1500, 1540, -540, 1540, -100, 400),
    })
    local NV = Router.new(source, W)
    NV.walls = { key = nil, list = {} }
    local s = { x = 0, y = 0, z = 82 }
    local ok1, R1 = NV.via_search(s, 200, 1000, 0, nil, nil, nil)
    eq(ok1, true, "through the way")
    eq(R1.halves and R1.gcache == s.cache.g and R1.ecache == s.cache.e, true, "over all four grids, with the spot's traces")
    local t1 = W.ntraces
    local ok2, R2 = NV.via_search(s, 200, 1000, 0, nil, nil, nil)
    eq(ok2 and R2.halves, true, "again")
    eq(W.ntraces - t1 < t1 / 10, true, string.format("the second search's traces (%d) against the first's (%d)", W.ntraces - t1, t1))
end)

test("search: a chest no cell has a clear last leg to, but near it: a way", function()
    local W = World.load({   -- (behind a wall right across the room, 100 from it)
        box(3, -1500, 1500, -500, 1500, -100, 0), box(3, -1500, 1500, 680, 700, 0, 400),
        box(3, -1500, 1500, 1500, 1540, -100, 400), box(3, -1500, 1500, -540, -500, -100, 400),
        box(3, -1540, -1500, -540, 1540, -100, 400), box(3, 1500, 1540, -540, 1540, -100, 400),
    })
    local NV = Router.new(source, W)
    NV.walls = { key = nil, list = {} }
    eq(NV.via_search({ x = 0, y = 0, z = 82 }, 0, 780, 0, true, nil, nil), true, "the chest")
    eq(NV.via_search({ x = 0, y = 0, z = 82 }, 0, 780, 0, "spot", nil, nil), false, "a side of someone")
    eq(NV.via_search({ x = 0, y = 0, z = 82 }, 0, 1200, 0, true, nil, nil), false, "a chest far behind it")
end)

test("search: out of time gives nil", function()
    local W = rooms()
    local NV = Router.new(source, W)
    NV.walls = { key = nil, list = {} }
    local pauses = 0
    local ok = NV.via_search({ x = -1000, y = -200, z = 82 }, 1300, -300, 0, nil, function() pauses = pauses + 1 end,
        os.clock() - 1)
    eq(ok, nil, "out of time")
end)

-- ===== the game's stepper (NV.via_tick): no coroutine =====
-- In the game the first plan died at once: UE4SS's functions (print, every UObject call)
-- fail in a coroutine's Lua thread (2026-12-14). nav_tick now moves the plan a slice a tick.

test("stepper: the same plan as in one go, a slice a tick, each search heard", function()
    local W = rooms()
    local NV = Router.new(source, W)
    NV.walls = { key = nil, list = {} }
    local heard = {}
    local J = { P = NV.via_plan({ x = -1000, y = -200, z = 82 }, { x = 1300, y = -300, z = 0 }, rooms_passages()),
        on_search = function(S, ok) heard[#heard + 1] = string.format("%s>%d,%d", ok and "+" or "-", S.gx, S.gy) end }
    local ticks = 0
    repeat
        ticks = ticks + 1
        local done = NV.via_tick(J, os.clock() + 0.0002)
    until done or ticks > 100000
    eq(names(J.P.path), "P1,P2", "plan")
    eq(J.P.why, nil, "why")
    eq(#heard, J.P.n, "searches heard: " .. table.concat(heard, " "))
    eq(ticks > J.P.n, true, string.format("ticks (%d) against searches (%d)", ticks, J.P.n))
    -- the plan in one go asks the same searches
    local W2 = rooms()
    local NV2 = Router.new(source, W2)
    NV2.walls = { key = nil, list = {} }
    local asked = {}
    NV2.via_bfs({ x = -1000, y = -200, z = 82 }, { x = 1300, y = -300, z = 0 }, rooms_passages(),
        function(s, x, y, z, lc)
            local ok = NV2.via_search(s, x, y, z, lc, nil, nil)
            asked[#asked + 1] = string.format("%s>%d,%d", ok and "+" or "-", x, y)
            return ok
        end)
    eq(table.concat(heard, " "), table.concat(asked, " "), "the same searches")
end)

test("main.lua calls no coroutine function (they break every UE4SS call)", function()
    local hits, ln = {}, 0
    for line in (source .. "\n"):gmatch("([^\n]*)\n") do
        ln = ln + 1
        local code = line:gsub("%-%-.*$", "")
        if code:find("coroutine%s*%.%s*%a+") then hits[#hits + 1] = ln .. ": " .. line end
    end
    eq(table.concat(hits, " | "), "", "coroutine calls")
end)

test("stepper: out of time ends the plan with why = time", function()
    local W = rooms()
    local NV = Router.new(source, W)
    NV.walls = { key = nil, list = {} }
    local J = { P = NV.via_plan({ x = -1000, y = -200, z = 82 }, { x = 1300, y = -300, z = 0 }, rooms_passages()),
        deadline = os.clock() - 1 }
    local done = NV.via_tick(J, os.clock() - 1)
    eq(done, true, "done")
    eq(J.P.path, nil, "no plan")
    eq(J.P.why, "time", "why")
end)

test("stepper: no plan when the target's part has no passage", function()
    local W = rooms()
    local NV = Router.new(source, W)
    NV.walls = { key = nil, list = {} }
    local ps = rooms_passages()
    table.remove(ps, 4)   -- (no P2: room C cut off)
    local J = { P = NV.via_plan({ x = -1000, y = -200, z = 82 }, { x = 1300, y = -300, z = 0 }, ps) }
    local ticks = 0
    repeat ticks = ticks + 1 until NV.via_tick(J, os.clock() + 0.040) or ticks > 100000
    eq(J.P.done, true, "done")
    eq(J.P.path, nil, "no plan")
    eq(J.P.why, nil, "why")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
