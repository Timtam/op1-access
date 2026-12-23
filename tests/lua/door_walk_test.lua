-- Unit test of where a house's door is (main.lua: M.house_spot, M.doorway_z, M.door_pos,
-- M.door_list) and of the walks that go to one (NV.goal's height in nav_walk_start and
-- nav_route_finish). The router takes a cell as the goal only within 300 of its height.
-- The user (2026-12-02, Victorskuhl): the walk to the inn said "Nicht erreichbar, kein Weg
-- gefunden", 432 from its door on the same street. The inn's trigger stands at z 1240, its
-- door at 800, on the street. The user (2026-12-23, Leismühl): "die Wegsuche klemmt wieder" --
-- no way to the pub's door from anywhere: its height had been measured 60 toward the player,
-- who stood along the house, so in the wall beside it, then under the street: -99 for 301.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\door_walk_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: door_walk_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()

local DOORS = {}     -- trigger address -> { x, y, z } of its door mesh (DoorObj)
local solids = {}    -- { x0, x1, y0, y1, z0, z1 }: what a trace straight down meets
local traces, logged, said = {}, {}, {}
local clock = 100
local found = {}     -- M.find_all's door list
local house = nil    -- M.house_door_for's answer: { door, how, pdoor }
local begun, walked = nil, nil      -- what the router was asked for, the path to walk
local me = { x = 0, y = 0, z = 82 }

local NV, M = { STEP = 130, ATDOOR = 120, noroute = {} }, { pfoot = 82, tr_native = true }
local env = {
    NV = NV, M = M, NV_TRACE = "pawn", math = math, string = string, table = table, ipairs = ipairs,
    pairs = pairs, type = type, tostring = tostring, pcall = pcall, os = { clock = function() return clock end },
    world_susp = false, nav_walking = false, NAV_CLASSES = { { name = "npc" } },
    shim = {
        Peek = function(a, kind)
            for t in pairs(DOORS) do if a == t + 0x450 and kind == "ptr" then return t + 0x1000 end end
            return 0
        end,
        ActorLoc = function(a) for t, d in pairs(DOORS) do if a == t + 0x1000 then return d[1], d[2], d[3] end end end,
        KeyEvent = function() end,
    },
    log = function(s) logged[#logged + 1] = s end,
    speak = function(s) said[#said + 1] = s end,
    tr = function(s) return s end,
    trf = function(fmt, ...) return string.format(fmt, ...) end,
    trn = function(one, many, n, ...) return string.format(n == 1 and one or many, n, ...) end,
    get_player_obj = function() return me end,
    read_actor_pos = function(o) return o.x, o.y, o.z end,
    class_name_of = function() return "HouseEnterTriggerBP_C" end,
    StaticFindObject = function() return {} end,
    -- a trace straight down: the first top under its start; one that begins in something
    -- solid ends where it begins. Any other way is blocked
    line_blocked = function(_, _, sx, sy, sz, ex, ey, ez)
        if sx ~= ex or sy ~= ey then return true, true, { Distance = 0 } end
        traces[#traces + 1] = { x = sx, y = sy, z = sz }
        local best = nil
        for _, s in ipairs(solids) do
            if sx >= s[1] and sx <= s[2] and sy >= s[3] and sy <= s[4] and s[5] < sz then
                best = math.max(best or -1e9, math.min(sz, s[6]))
            end
        end
        if not best or best < ez then return true, false, nil end
        return true, true, { Distance = sz - best }
    end,
    nav_target = function() return NV.list[NV.idx] end,
    nav_route_begin = function(mode, x, y, z) begun = { mode = mode, x = x, y = y, z = z } end,
    nav_walk_begin_path = function(pts, label) walked = { pts = pts, label = label } end,
    nav_walk_stop = function() end, nav_announce = function() end,
}
local function run(code, name) assert(load(code, "=" .. name, "t", env))() end
local function grab(name)
    local islocal = not name:find(".", 1, true)
    local pat = islocal and ("local (function " .. name .. "%(.-\nend)\n")
        or ("\n(" .. name:gsub("%.", "%%.") .. " = function%(.-\nend)\n")
    run(assert(source:match(pat), "no " .. name .. " in main.lua"), name)
end
run(assert(source:match("\n(M%.DOOR_OBJ = 0x%x+)\n")), "DOOR_OBJ")
run(assert(source:match("\n(M%.DOORWAY_DEEP, M%.doorways = [^\n]+)\n"), "no M.doorways in main.lua"), "doorways")
for _, n in ipairs({ "M.door_mesh_pos", "M.plane_at_door", "M.house_spot", "M.doorway_z", "M.door_pos", "M.house_plane",
    "M.door_list", "NV.floor_at", "NV.route_first_door", "NV.through_open_doors", "NV.tpos", "NV.near_leg", "nav_route_finish",
    "nav_walk_start" }) do grab(n) end
local tpos = NV.tpos   -- (a listed target's place; the walks below take their own)

-- what the walk's start and the route's end ask around them
M.find_all = function() return found end
M.house_is_zone, M.house_has_door = function() return false end, function(a) return DOORS[a] ~= nil end
M.house_door_for = function() if house then return house.door, house.how, house.pdoor end end
M.map_id, M.cat_word = function() return "area" end, function(n) return n end
NV.tpos = function(t) return t.x, t.y, t.z end
NV.tkey = function(t) return t.key end
NV.final_of = function(g) return g.fx or g.x, g.fy or g.y end
NV.route_begin = env.nav_route_begin
for _, n in ipairs({ "leg_target", "target_in_house", "path_blocker", "nudge_wp", "trail_retry", "through_door" }) do
    NV[n] = function() return nil end
end
for _, n in ipairs({ "is_stepin", "list_stale", "walked_in_here", "door_leg_near", "walk_in_first", "is_noroute",
    "corridor_clear" }) do
    NV[n] = function() return false end
end

-- a house's trigger, its BorderBox 10.25 along its forward, dz over or under it
local function trigger(addr, x, y, z, yaw, dz)
    local fx, fy = math.cos(math.rad(yaw or 0)), math.sin(math.rad(yaw or 0))
    return { x = x, y = y, z = z, addr = addr,
        GetAddress = function() return addr end, IsValid = function() return true end,
        GetFName = function() return { ToString = function() return "door" end } end,
        BorderBox = {
            K2_GetComponentLocation = function() return { X = x + 10.25 * fx, Y = y + 10.25 * fy, Z = z + (dz or 0) } end,
            GetScaledBoxExtent = function() return { X = 3, Y = 70, Z = 40 } end,
            GetForwardVector = function() return { X = fx, Y = fy, Z = 0 } end,
        } }
end

local failed, passed = 0, 0
local function test(name, fn)
    DOORS, solids, traces, logged, said, found = {}, {}, {}, {}, {}, {}
    house, begun, walked = nil, nil, nil
    me.x, me.y, me.z = 0, 0, 82
    M.tr_native, M.fade_now, M.doorways, M.plane_cache, M.house_cache = true, nil, {}, {}, {}
    M.door_list_cache, M.door_list_src, M.house_cache_src = nil, nil, nil
    NV.goal, NV.route, NV.noroute, NV.list, NV.idx = nil, nil, {}, {}, 1
    clock = clock + 100
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function is(x, y, z, wx, wy, wz, what)
    if not (x == wx and y == wy and z == wz) then
        error(string.format("%s: (%s,%s,%s), expected (%s,%s,%s)", what, x, y, z, wx, wy, wz), 2)
    end
end

-- Victorskuhl's inn (T_Forest_L_A): its trigger at (-2137.4,-1396.9,1240), its BorderBox 10.25
-- into the house (+x), its door MrmMD_Anim_Door_A_Inn at (-2081.25,-1393.75,800); the inn's
-- counter, a shop trigger at the door, at (-2120,-1395,840)
local INN = 0x7000
local function inn()
    DOORS[INN] = { -2081.25, -1393.75, 800 }
    return trigger(INN, -2137.375, -1396.875, 1240)
end
-- Leismühl's pub (T_Plain_S): the trigger at (-1213,-1430,340), its door at (-1200,-1430,300);
-- the street before it at 301, the room behind at 306, the house's front up to 500, and the
-- ground under the whole town at -99
local PUB = 0x8000
local function pub()
    DOORS[PUB] = { -1200, -1430, 300 }
    solids = { { -5000, 1000, -5700, 5000, -200, -99 }, { -5000, -1210, -5700, 5000, 200, 301 },
               { -1190, -900, -1700, -1100, 200, 306 }, { -1210, -1190, -1700, -1100, 200, 500 } }
    return trigger(PUB, -1213, -1430, 340)
end
-- The academy (T_Plain_L_B): Room2, a doorway without a door, its trigger 399 over the floor
local ROOM2 = 0x9000
local function room2()
    solids = { { 0, 3000, 15000, 18000, 900, 1001 } }
    return trigger(ROOM2, 1300, 16515, 1400, 90)
end

test("the inn's doorway plane goes through its door, at the door's height", function()
    inn()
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

test("a house with a door: the door itself, 40 over its floor, and nothing measured", function()
    local t = inn()
    local x, y, z, own = M.house_spot(INN, t.x, t.y, t.z)
    is(x, y, z, -2081.25, -1393.75, 840, "the inn")
    assert(own == true, "its own door")
    t = pub()
    x, y, z = M.door_pos(t)
    is(x, y, z, -1200, -1430, 340, "the pub")
    assert(#traces == 0, #traces .. " traces")
end)

test("a building in the list is where its door is; other things where they are", function()
    local x, y, z = tpos({ cat = "building", actor = pub() })
    is(x, y, z, -1200, -1430, 340, "the pub")
    x, y, z = tpos({ cat = "building", actor = room2() })
    is(x, y, z, 1300, 16515, 1041, "Room2 (its trigger at 1400)")
    x, y, z = tpos({ cat = "chest", actor = trigger(0xE000, 1300, 16515, 1400) })
    is(x, y, z, 1300, 16515, 1400, "no building")
end)

-- a target behind a door: the walk's start asks which (M.house_door_for)
local function press(target)
    NV.list, NV.idx = { target }, 1
    clock = clock + 10
    env.nav_walk_start(true, nil)
    return begun
end
local HOST = { cat = "npc", key = "host", name = "Wirtshaus-Wirt", x = -860, y = -1560, z = 382 }

test("the walk to someone in Leismühl's pub: to its door's height from wherever you stand", function()
    house = { door = pub(), how = "room" }
    -- (from the log: up the street at the start, at the save point -- both along the house, on
    -- the inner side of the doorway's plane or 50 before it; and before it, behind it)
    for _, at in ipairs({ { -803, 2347, 783 }, { -1250, 1079, 683 }, { -1200, 500, 583 }, { -3000, -1430, 383 },
                          { -1200, -3000, 383 }, { 200, -1430, 383 } }) do
        me.x, me.y, me.z = at[1], at[2], at[3]
        begun = nil
        local b = assert(press(HOST), "no way asked for")
        is(b.x, b.y, b.z, -1200, -1430, 340, "from " .. at[1] .. "," .. at[2])
        assert(NV.goal.cat == "door" and NV.goal.z == 340 and NV.goal.key == "host", "the walk's goal")
    end
end)

test("out of the house you are in, and into Victorskuhl's inn: the door, not its floating trigger", function()
    house = { pdoor = inn() }
    me.x, me.y, me.z = -1700, -1200, 883
    local b = assert(press(HOST), "no way asked for")
    is(b.x, b.y, b.z, -2081.25, -1393.75, 840, "leaving")
    assert(said[1]:find("Leaving the building first", 1, true), said[1])
    assert(NV.goal.cat == "door" and NV.goal.z == 840, "the walk's goal")
    house, begun = { door = inn(), how = "room" }, nil
    me.x, me.y, me.z = -2257, -982, 883
    b = assert(press(HOST), "no way asked for")
    is(b.x, b.y, b.z, -2081.25, -1393.75, 840, "to it")
end)

-- a search's end: R as nav_route_finish finds it
local function job(over)
    local R = { mode = "walk", px = -2000, py = -1430, pz = 383, ox = HOST.x, oy = HOST.y, oz = HOST.z, traces = 0,
        pops = 50, started = clock, startk = "0:0", came = {}, ecache = {}, doors = M.door_list() }
    for k, v in pairs(over or {}) do R[k] = v end
    NV.route = R
    NV.goal = { x = HOST.x, y = HOST.y, z = HOST.z, cat = "npc", key = "host" }
    return R
end

test("no way found to someone: to the door of the house they are probably in, at its height", function()
    house = { door = inn(), how = "plane" }
    job({ px = -2600, py = -980, pz = 883 })
    env.nav_route_finish(nil)
    assert(begun, "the door is tried: " .. tostring(said[#said]))
    is(begun.x, begun.y, begun.z, -2081.25, -1393.75, 840, "the inn's door")
    assert(NV.goal.cat == "door" and NV.goal.z == 840, "the walk's goal")
    assert(NV.noroute.host and NV.noroute.host.door == house.door, "remembered")
end)

test("no way past the people: again without them, and the walk ends at the nearest last leg of all", function()
    NV.route_job = function(mode, ox, oy, oz, px, py, pz)
        return { mode = mode, ox = ox, oy = oy, oz = oz, px = px, py = py, pz = pz, pops = 40, traces = 0, started = clock,
            startk = "0:0", came = {}, ecache = {}, doors = {} }
    end
    NV.route_widen = function(W) W.whole = true; return W end
    local n1 = { k = "1:0", x = 1, y = 0, z = 301 }
    local near = job({ px = -1100, py = -1560, legchk = "person", legbest = n1, legbest_d = 130,
        came = { ["1:0"] = { k = "0:0", x = 0, y = 0, z = 301 } } })
    local people, done = { { x = -970, y = -1560, z = 383 } }, { {} }
    job({ whole = true, legchk = "person", people = people, ppl_hit = 3, done = done, near = near })
    env.nav_route_finish(nil)
    local W = NV.route
    assert(W and W.nopeople and W.blame == people and W.whole, "not without the people")
    assert(W.done == done and W.near == near, "the searches before are forgotten")
    walked = nil
    env.nav_route_finish(nil)   -- (none that way either)
    assert(walked, "no walk: " .. tostring(said[#said]))
    assert(walked.pts[1].x == -1100, "not the way of the nearest one, from " .. walked.pts[1].x)
end)

test("a shut door on the way found: the walk ends at it, at its height, from any side", function()
    local t = pub()
    found = { t }
    for _, from in ipairs({ { -1330, -1430 }, { -1330, -1330 }, { -1330, -1530 } }) do
        local R = job({ px = from[1] - 130, py = from[2] })
        local n1 = { k = "1:0", x = 1, y = 0, z = 301 }
        local n2 = { k = "2:0", x = 2, y = 0, z = 306 }
        R.came = { ["1:0"] = { k = "0:0", x = 0, y = 0, z = 301 }, ["2:0"] = n1 }
        R.via = { ["2:0"] = 1 }
        traces, walked = {}, nil
        env.nav_route_finish(n2)
        assert(walked, "no walk: " .. tostring(said[#said]))
        is(NV.goal.x, NV.goal.y, NV.goal.z, -1200, -1430, 340, "the goal")
        local last = walked.pts[#walked.pts]
        assert(last.x == -1200 and last.y == -1430, "the walk's last point")
        assert(walked.label == "to the door", walked.label)
        assert(#traces == 0, "measured again")
    end
end)

test("a doorway without a door: its trigger floats, the floor in it counts, traced once", function()
    local t = room2()
    local x, y, z, own = M.house_spot(ROOM2, t.x, t.y, t.z)
    is(x, y, z, 1300, 16515, 1041, "Room2 (its trigger at 1400)")
    assert(not own, "no door of its own")
    assert(#traces == 1 and traces[1].x == 1300 and traces[1].y == 16515, #traces .. " traces")
    assert(#logged == 1 and logged[1]:find("its trigger at 1400, its floor at 1001", 1, true), tostring(logged[1]))
    x, y, z = M.door_pos(t)
    is(x, y, z, 1300, 16515, 1041, "asked again")
    assert(#traces == 1, "traced again")
    -- the walk to someone in there goes for that height
    house = { door = t, how = "room" }
    me.x, me.y, me.z = 1300, 15500, 1083
    local b = assert(press(HOST), "no way asked for")
    is(b.x, b.y, b.z, 1300, 16515, 1041, "the walk")
    -- another area's doorway at the same address: measured anew
    solids = { { 0, 3000, 15000, 18000, -100, 1 } }
    t = trigger(ROOM2, 400, 16000, 340)
    x, y, z = M.door_pos(t)
    is(x, y, z, 400, 16000, 41, "another doorway")
end)

test("a doorway's trigger near its floor keeps its height", function()
    solids = { { -5000, 5000, -5000, 5000, -100, 0 } }
    for _, h in ipairs({ 40, 100, 150 }) do
        local _, _, z = M.door_pos(trigger(0xA000 + h, 0, 0, h))
        assert(z == h, h .. " over the floor: " .. tostring(z))
    end
    local _, _, z = M.door_pos(trigger(0xB000, 0, 0, 151))
    assert(z == 40, "151 over it: " .. tostring(z))
    -- as deep as 800 under it, no deeper
    _, _, z = M.door_pos(trigger(0xB100, 0, 0, 800))
    assert(z == 40, "800 over it: " .. tostring(z))
    _, _, z = M.door_pos(trigger(0xB200, 0, 0, 801))
    assert(z == 801, "801 over it: " .. tostring(z))
end)

test("nothing measured: the trigger's height, and asked again", function()
    local t = trigger(0xC000, 0, 0, 440)
    local function z() local _, _, v = M.door_pos(t); return v end
    -- no floor there yet; then the trace begins in something solid; before the traces are set
    -- up; in a fade
    assert(z() == 440 and #traces == 1, "no floor")
    solids = { { -100, 100, -100, 100, 0, 1000 } }
    assert(z() == 440 and #traces == 2, "in a wall")
    solids = { { -100, 100, -100, 100, -100, 0 } }
    for _, state in ipairs({ "retry", false }) do
        M.tr_native = state
        assert(z() == 440 and #traces == 2, "no traces: " .. tostring(state))
    end
    M.tr_native, M.fade_now = true, true
    assert(z() == 440 and #traces == 2, "a fade")
    M.fade_now = nil
    assert(z() == 40 and #traces == 3, "measured at last: " .. z())
    -- a door that is gone
    t.x = nil
    assert(M.door_pos(t) == nil, "gone")
    assert(M.house_spot(nil, 5, 6, 7) == 5 and M.house_spot(0xC100, 5, 6, nil) == 5, "no address, no height")
end)

test("the router's doors: each at its own height, whatever its trigger and its box say", function()
    -- the pub; the academy's front door (its box 300 over the trigger); Room3 (its box 300 under
    -- a trigger 340 over the floor); Room2 (both 399 over it)
    local shool = trigger(0xD000, 875, 1750, 945, 0, 300)
    DOORS[0xD000] = { 900, 1750, 900 }
    local room3 = trigger(0xD100, -175, 16925, 740, 0, -300)
    local p, r2 = pub(), room2()
    solids = { { -5000, 5000, 15000, 16700, 900, 1001 }, { -5000, 5000, 16800, 18000, 300, 400 } }
    found = { p, shool, room3, r2 }
    M.tr_native = "retry"
    local L = M.door_list()
    assert(L[3].z == 740 and M.door_list_src == nil, "before the traces are there: not kept")
    M.tr_native = true
    L = M.door_list()
    for i, w in ipairs({ { 340, false }, { 940, false }, { 440, true }, { 1041, true } }) do
        assert(L[i].z == w[1] and L[i].cz == w[1], string.format("%d: z %s cz %s, expected %d", i, L[i].z, L[i].cz, w[1]))
        assert(L[i].open == w[2], i .. ": open " .. tostring(L[i].open))
    end
    assert(L[1].x == -1200 and L[1].cx == -1200 and L[1].nx == 1, "the pub's plane through its door")
    assert(M.door_list() == L, "kept with the door list")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
