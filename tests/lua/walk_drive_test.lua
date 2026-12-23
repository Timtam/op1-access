-- Unit test of a whole walk, frame by frame, with the mod's own code (main.lua: nav_route_begin,
-- nav_route_step, nav_route_finish, nav_walk_begin_path, nav_drive, nav_walk_watch, nav_tick and
-- what they call; scripts/router-sim/drive.lua): in a made-up level a body walks by the arrow
-- keys the mod holds, gets stuck, a wall is learned there, it steps aside, searches again,
-- arrives, turns to its chest and waits for "Open" as the game shows it.
-- Until 2026-12-23 these ran in the game only. "Stuck near enough: arrived" had stood behind the
-- step aside for a month, where nothing ever came by; "the straight way is free" looked over
-- every table and hedge (user, Leismühl: no way found, "Walking, direct, total 3798", and into a
-- wall); and a step of the mod's own, looking for a chest's "Open", counted as you walking off.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\walk_drive_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: walk_drive_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local repo = main_path:match("^(.-)[/\\]?scripts[/\\]Mods[/\\]OP1Access[/\\]Scripts[/\\]main%.lua$")
repo = (repo == nil or repo == "") and "." or repo
local World = dofile(repo .. "/scripts/router-sim/world.lua")
local Router = dofile(repo .. "/scripts/router-sim/router.lua")
local Drive = dofile(repo .. "/scripts/router-sim/drive.lua")

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
-- a box solid for channel 0 and the capsule's profile
local function box(x0, x1, y0, y1, z0, z1)
    return { 3, x0, x1, y0, y1, z0, z1,
        { -1, 0, 0, -x0, 1, 0, 0, x1, 0, -1, 0, -y0, 0, 1, 0, y1, 0, 0, -1, -z0, 0, 0, 1, z1 } }
end

-- a level of these solids on a wide ground, the target at (0, 0): kind "chest", "item" (a hidden
-- one), "person" or nil, a mark; you at (x, y), the walk there begun. unseen: solids only your
-- body meets, no trace
local function walk(kind, x, y, solids, unseen, floor)
    local t = { box(-2000, 2000, -2000, 2000, -100, 0) }
    if kind == "chest" then t[2] = Router.chest(0, 0, 0) end
    for _, s in ipairs(solids or {}) do t[#t + 1] = s end
    local W = World.load(t)
    for _, s in ipairs(unseen or {}) do t[#t + 1] = s end
    local S = Drive.new(source, W, { body = unseen and World.load(t) })
    assert(S.place(x, y, floor or 0), "no room to begin")
    S.to({ x = 0, y = 0, z = kind == "person" and 90 or 0, kind = kind })
    return S, S.NV, S.env, S.M
end
local function report(S, what)
    return string.format("%s; at (%.0f,%.0f), %d searches, said: %s; errors: %s%s", what, S.me.x, S.me.y, S.searches,
        table.concat(S.said, " | "), table.concat(S.errs, " | "), os.getenv("LOGS") and "\n" .. table.concat(S.logged, "\n") or "")
end
-- it comes to its end, and nothing broke on the way
local function ends(S, secs, what)
    assert(S.run(secs), report(S, what .. ": no end"))
    assert(#S.errs == 0, report(S, what .. ": an error"))
end

test("to a chest from behind: arrived where it opens, turned to it, Open", function()
    local S, NV = walk("chest", 700, 10, {
        box(-70, -50, -1500, 1500, 0, 400),        -- its niche, open behind it only
        box(-50, 200, 60, 80, 0, 400), box(-50, 200, -80, -60, 0, 400) })
    ends(S, 30, "the niche")
    assert(S.up and S.heard("Arrived") and S.searches == 1, report(S, "not open"))
    assert(NV.goal.opens and S.me.x > 160 and S.me.x < 230, report(S, "elsewhere"))
    -- (the way ends there, not in the chest: the guide leads to its last point)
    S = walk("chest", 0, 700)
    local last
    S.each = function() last = last or S.NV.path and S.NV.path[#S.NV.path] end
    ends(S, 30, "from its side")
    local need = last and select(3, S.NV.open_face(S.NV.CHEST_BOXES, last.x, last.y, 0))
    assert(need == 0 and last.y >= 90, "the way's end: " .. (last and string.format("(%.0f,%.0f)", last.x, last.y) or "none"))
end)
test("a hidden item behind a hedge: around it, not Arrived across it", function()
    local S = walk("item", 600, 0, { box(60, 150, -500, 700, 0, 90) })
    ends(S, 30, "the hedge")
    assert(S.up and S.me.x < 60 and S.searches == 1, report(S, "not picked up"))
end)

test("the straight way: free only where the body gets, over the ground, on one level", function()
    -- nothing in the way: straight on
    local S = walk(nil, -900, 310)
    ends(S, 30, "free")
    assert(S.said[1]:find("direct", 1, true) and S.searches == 1, report(S, "not the straight way"))
    for name, s in pairs({
        ["a table, 90 high"] = { box(-420, -300, -300, 500, 0, 90) },
        ["a post between the lines"] = { box(-420, -414, 160, 166, 0, 300) },
        ["a beam at the head's height"] = { box(-420, -400, -300, 500, 120, 300) },
        ["a wall as high as the hill you stand on"] = { box(-1500, -700, -900, 900, 0, 40), box(-500, -480, -300, 700, 0, 115) },
    }) do
        S = walk(nil, -900, 310, s)
        assert(not S.said[1] or not S.said[1]:find("direct", 1, true), report(S, name .. ": the straight way"))
        ends(S, 40, name)
        -- (the search looks for beams at the middle of its cells only: this one is learned)
        assert(S.heard("Arrived") and (S.searches == 1 or name:find("beam")), report(S, name))
    end
    -- without the shim's pushes, by lines: a table, and a wall 39 beside the way
    for name, s in pairs({ ["a table"] = box(-420, -300, -300, 500, 0, 90), ["a wall's end"] = box(-420, -300, 38, 400, 0, 300),
        ["nothing"] = box(-420, -300, 60, 400, 0, 300) }) do
        local NV = Drive.new(source, World.load({ box(-2000, 2000, -2000, 2000, -100, 0), s })).NV
        assert((NV.corridor_clear(nil, {}, -900, 0, 82, 0, 0) and "nothing" or name) == name, name .. ", pushed")
        NV.mod.body_native = false
        assert((NV.corridor_clear(nil, {}, -900, 0, 82, 0, 0) and "nothing" or name) == name, name .. ", by lines")
        -- a push that faults (M.body_sweep turns them off): not free
        NV.mod.body_native, NV.mod.body_sweep = true, function() NV.mod.body_native = false; return false end
        assert(not NV.corridor_clear(nil, {}, -900, 0, 82, 0, 0), "a push that faults")
    end
    -- (a ledge 60 high, a trench: not up there, not down there)
    local L = Drive.new(source, World.load({ box(-2000, 2000, -2000, 2000, -100, 0), box(-2000, -500, -2000, 2000, 0, 60) })).NV
    assert(not L.corridor_clear(nil, {}, -900, 0, 142, 0, 0) and not L.corridor_clear(nil, {}, 0, 0, 82, -900, 0), "a ledge")
    local t = { box(-2000, -500, -2000, 2000, -100, 200), box(-380, 2000, -2000, 2000, -100, 200) }
    local NV = Drive.new(source, World.load({ box(-2000, 2000, -2000, 2000, -100, 0), t[1], t[2] })).NV
    assert(not NV.corridor_clear(nil, {}, -900, 0, 282, 0, 0), "over the trench")
    assert(not NV.corridor_clear(nil, {}, -900, 0, 282, -440, 0), "down into it")
    assert(NV.corridor_clear(nil, {}, -900, 0, 282, -560, 0), "before it")
    local _, fe = NV.corridor_clear(nil, {}, -900, 0, 282, -560, 0)
    assert(math.abs(fe - 200) < 1, "its floor there: " .. tostring(fe))
end)
test("no way to a target: no straight one either, over the wall between (Leismühl)", function()
    -- you on a hill 60 high, the target walled in; level with your middle nothing is in the way
    local S = walk(nil, -900, 0, { box(-2000, -700, -2000, 2000, 0, 40), box(-300, -280, -300, 300, 0, 115), box(280, 300, -300, 300, 0, 115),
        box(-300, 300, -300, -280, 0, 115), box(-300, 300, 280, 300, 0, 115) }, nil, 40)
    ends(S, 60, "walled in")
    assert(not S.heard("direct") and S.heard("Not reachable, no route found"), report(S, "a way"))
end)

test("the whole area out of traces: on over all four grids; those out too: nothing proven", function()
    -- (the 18 largest fields: more ground than the search's traces reach. A wall across the
    -- level, its gap 100 wide, 65 beside your grid's lines)
    local function go(gap, traces)
        local t = { box(-2000, 2000, -4000, 4000, -100, 0), box(-420, -400, -4000, gap and 245 or 0, 0, 300),
            box(-420, -400, gap and 345 or 0, 4000, 0, 300) }
        local S = Drive.new(source, World.load(t))
        assert(S.place(-900, 100, 0), "no room to begin")
        S.NV.whole_traces = function() return traces end
        S.to({ x = 0, y = 100, z = 0 })
        ends(S, 90, "with " .. traces)
        return S, table.concat(S.logged, "\n")
    end
    local S, log = go(true, 3000)
    assert(S.heard("Arrived") and S.searches == 1, report(S, "no way through the gap"))
    assert(log:find("all four grids at once", 1, true), "not over all four grids:\n" .. log)
    for traces, says in pairs({ [3000] = "No route found, search limit reached", [300000] = "Not reachable, no route found" }) do
        S, log = go(false, traces)
        assert(S.heard(says) and log:find("all four grids at once", 1, true), report(S, traces .. " traces"))
    end
end)
test("a search that found nothing: straight on where the body gets, but on its floor, past no learned wall and no exit", function()
    local function failed(set)
        local S, NV, env = walk("chest", 900, 900)
        S.target = { cat = "marker", actor = { x = 0, y = 310, z = 0, cls = "marker" } }
        S.place(-900, 310, 0)
        S.said, NV.goal = {}, { x = 0, y = 310, z = 0, cat = "marker", key = "goal" }
        NV.route = NV.route_job("walk", 0, 310, 0, -900, 310, 82)
        if set then set(NV, NV.route) end
        env.nav_route_finish(nil)
        return S.heard("direct") ~= nil, S
    end
    local ok, S = failed()
    assert(ok, report(S, "not straight on"))
    assert(failed(function(_, R) R.ofl = 60 end), "its floor 60 up")
    for name, set in pairs({
        ["its floor 150 up"] = function(_, R) R.ofl = 150 end,
        ["nothing known of its floor, 300 up"] = function(_, R) R.oz = 300 end,
        ["a learned wall"] = function(NV) NV.wall_add(-500, 200, -500, 400, 82) end,
        ["another exit"] = function(NV)
            NV.route_exit_boxes = function() return { { b = { name = "exit", cx = -500, cy = 310, cz = 50, ex = 50, ey = 200, ez = 100,
                fx = 1, fy = 0, rx = 0, ry = 1 }, m = 0 } } end
        end,
    }) do
        ok, S = failed(set)
        assert(not ok, report(S, name .. ": straight on"))
    end
end)
test("a waypoint is pushed off a wall only as far as your body gets", function()
    -- (2026-12-23, Stillschnee: the point on the landing before the pub's door was pushed 60 on
    -- toward the door, and the way there, slanted now, ran into the post of the stairs)
    local function nudged(post)
        local _, NV = walk(nil, -1000, 0, { box(260, 400, 15, 60, 0, 300), post })
        local wp = { x = 260, y = 0, z = 0 }
        NV.nudge_wp(wp, -60, 0, 82, { x = 260, y = -600 })
        return wp.y
    end
    local y = nudged(nil)
    assert(y < -50, "nothing in the way: " .. y)
    for _, x in ipairs({ 170, 190, 200 }) do           -- (straight on past a post, slanted into it)
        y = nudged(box(x, x + 20, -400, -41, 0, 300))
        assert(y > -32, "into the post at " .. x .. ": " .. y)
    end
end)
test("a step aside before a narrow place: close to its spot, then on", function()
    -- (two walls only your body's profile sees, 84 apart, their middle 28 beside the way)
    local function pawn(y0, y1)
        local b = box(280, 320, y0, y1, 0, 400)
        b[1] = 2
        return b
    end
    local S, NV = walk(nil, 650, 0, { pawn(-2000, -14), pawn(70, 2000) })
    local near
    S.each = function(b)
        for i, q in ipairs(NV.path or {}) do
            if q.close then
                assert(q.reach == 12, "its reach " .. tostring(q.reach))
                if NV.wp > i and not near then near = math.sqrt((b.x - q.x) ^ 2 + (b.y - q.y) ^ 2) end
            end
        end
    end
    ends(S, 40, "the gap")
    assert(S.heard("Arrived") and S.searches == 1, report(S, "stuck"))
    assert(near and near < 16, "how near it came: " .. tostring(near))
end)
test("a wall the search didn't have: learned where it stops you, a step aside, another way", function()
    -- (the way leads straight through it, as one over cells a gate had left open before)
    local S, NV, env = walk("chest", -900, 0, { box(-420, -400, -300, 300, 0, 300) })
    NV.route = nil
    env.nav_walk_begin_path({ { x = -900, y = 0 }, { x = -260, y = 0 }, { x = 0, y = 0 } }, "straight")
    ends(S, 60, "the wall")
    assert(S.up and S.heard("Rerouting") and S.heard("Arrived"), report(S, "not open"))
    assert(#NV.walls.list == 1 and S.searches == 2, report(S, #NV.walls.list .. " walls learned"))
end)
test("to someone behind a counter: as near as it gets is there, no new way", function()
    local S, NV, env, M = walk("person", -900, 0, { box(-190, -100, -1900, 1900, 0, 110) })
    S.each = function(b) M.talk_pick = b.x > -300 and 0x1000 or 0 end
    ends(S, 30, "the counter")
    assert(S.heard("Arrived") and S.searches == 1, report(S, "again the same way"))
end)
test("something no trace sees: four new ways, then interrupted", function()
    local S = walk("chest", -900, 0, nil, { box(-600, -580, -1900, 1900, 0, 300) })
    ends(S, 60, "the unseen wall")
    assert(S.searches == 5 and S.heard("Walk interrupted, backspace to resume") and not S.heard("Arrived"), report(S, "how it ended"))
end)
test("stuck where no check sees why: the second time a wall is learned there all the same", function()
    -- (D_Sea_2_1's low passage, 2026-12-23: nothing learned, no room to step aside, the same way
    -- five times. Here a passage 100 wide, shut by something no trace sees)
    local S, NV = walk(nil, -900, 0, { box(-800, -300, -600, -50, 0, 300), box(-800, -300, 50, 600, 0, 300) },
        { box(-560, -540, -50, 50, 0, 300) })
    ends(S, 60, "the shut passage")
    assert(S.heard("Arrived") and S.searches == 3 and #NV.walls.list == 1, report(S, #NV.walls.list .. " walls learned"))
    -- (another place, or a while later: a first time again)
    for name, q in pairs({ ["60 on"] = { 60, 1 }, ["40 s later"] = { 0, 40 }, ["the same"] = { 5, 2 } }) do
        S, NV = walk(nil, -900, 0, nil, nil)
        local env = S.env
        env.nav_walk_begin_path({ { x = -900, y = 0 }, { x = 0, y = 0 } }, "straight")
        assert(not NV.learn_wall(S.me, -500, 0, 82), "learned at once")
        S.clock = S.clock + q[2]
        local again = NV.learn_wall(S.me, -500 + q[1], 0, 82)
        assert((again == true) == (name == "the same"), name .. ": " .. tostring(again))
    end
end)
test("a step aside goes to the side with more room", function()
    -- (stuck in front of something unseen, between a wall that touches you and one 100 off)
    for _, m in ipairs({ 1, -1 }) do
        local S, NV = walk(nil, -900, 0, { box(-800, -500, m * 55 - 10, m * 55 + 10, 0, 300), box(-800, -500, -m * 160 - 10, -m * 160 + 10, 0, 300) },
            { box(-600, -580, -400, 400, 0, 300) })
        NV.route = nil
        S.env.nav_walk_begin_path({ { x = -900, y = 0 }, { x = 0, y = 0 } }, "straight")
        local far = 0
        S.each = function(b) if NV.unwedge then far = math.max(far, -m * b.y) end end
        S.run(4)
        assert(far > 60, report(S, string.format("the near wall at %d: %.0f to the other side", m * 45, far)))
    end
end)
test("stuck beside its chest, on the way round to its front: it opens from there, a step ahead", function()
    local S, NV, env = walk("chest", 400, 190, { box(-60, -40, 120, 400, 0, 300) })
    NV.route = nil
    env.nav_walk_begin_path({ { x = 400, y = 190 }, { x = -300, y = 190 }, { x = -300, y = 0 }, { x = -200, y = 0 } }, "round")
    ends(S, 30, "beside it")
    assert(S.up and S.heard("Arrived") and not S.heard("Rerouting"), report(S, "on to its front"))
end)

test("Open went away as a touch ended: away from the chest and back", function()
    local S = walk("chest", 0, 600)
    local gone = false
    S.each = function() if S.up and not gone then gone, S.up = true, false; S.show() end end
    ends(S, 30, "the prompt gone")
    assert(gone and S.up and not S.heard("No prompt here, trying another side"), report(S, "no Open"))
end)
test("no Open on this side: around to its other sides, one after the other", function()
    for name, from in pairs({
        ["its front"] = function(b) return b.x < -70 and math.abs(b.y) < 45 end,
        ["the far side"] = function(b) return b.y < -80 end,
        ["its back"] = function(b) return b.x > 150 end,
    }) do
        local S = walk("chest", 0, 600)
        S.only = from
        ends(S, 90, name)
        assert(S.up and S.heard("No prompt here, trying another side"), report(S, name .. ": no Open"))
    end
    -- nowhere: said so
    local S = walk("chest", 0, 600)
    S.only = function() return false end
    ends(S, 120, "nowhere")
    assert(S.heard("No prompt at this item") or S.heard("No prompt here, and no other side found"), report(S, "not a word"))
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
