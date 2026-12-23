-- Unit test of how a walk ends (main.lua: NV.at_goal, NV.stuck_there, NV.walk_gaveup, the step
-- after "Arrived" NV.face_goal, another side of a chest NV.item_spot, NV.learn_wall before a
-- chest). 2026-12-23: every chest of the game checked offline (scripts/router-sim/chests.lua).
-- Behind one in the Verfallene Mine the step after "Arrived" had you look along its back, past
-- it, and "another side" never found one: its line ended inside the chest itself. The rule
-- "stuck, but near enough: arrived" came after the sidestep, so never: four more routes along
-- the same leg and then "Walk interrupted".
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\walk_end_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: walk_end_test.lua <main.lua>")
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
-- a box solid for channel 0 and the capsule's profile
local function box(x0, x1, y0, y1, z0, z1)
    return { 3, x0, x1, y0, y1, z0, z1,
        { -1, 0, 0, -x0, 1, 0, 0, x1, 0, -1, 0, -y0, 0, 1, 0, y1, 0, 0, -1, -z0, 0, 0, 1, z1 } }
end

-- the mod's functions on a made-up level: the ground, a chest at (0, 0) and what is given
local CHEST = { cls = "TreasureBoxBP_C", x = 0, y = 0, z = 0, GetAddress = function() return 0x1000 end }
local function mod(solids, kind)
    local t = { box(-1500, 1500, -1500, 1500, -100, 0) }
    if kind ~= 4 then t[2] = Router.chest(0, 0, 0) end
    for _, s in ipairs(solids or {}) do t[#t + 1] = s end
    local W = World.load(t)
    local NV = Router.new(source, W)
    local M = NV.mod
    local S = { said = {}, logged = {}, me = { x = 0, y = 0, z = 82 }, clock = 100 }
    M.chest_state = function() return false, kind or 2 end
    local env = setmetatable({ NV = NV, M = M, line_blocked = W.line_blocked, NV_TRACE = "pawn", LEVEL_THRESH = 250,
        StaticFindObject = function() return {} end, get_player_obj = function() return S.me end,
        read_actor_pos = function(o) return o.x, o.y, o.z end, class_name_of = function(o) return o.cls end,
        nav_target = function() return S.target end, tr = function(s) return s end,
        speak = function(s) S.said[#S.said + 1] = s end, log = function(s) S.logged[#S.logged + 1] = s end,
        os = { clock = function() return S.clock end } }, { __index = _G })
    for _, n in ipairs({ "wall_line", "body_stop", "goals_own", "learn_wall", "goal_level", "at_goal", "stuck_there", "stuck_near",
        "walk_gaveup", "face_goal", "face_keys", "item_places", "item_spot", "item_prompt_up", "prompt_is_item" }) do
        if not NV[n] then
            local a = assert(source:find("\nNV." .. n .. " = function(", 1, true), "no NV." .. n .. " in main.lua")
            assert(load(source:sub(a, assert(source:find("\nend\n", a, true)) + 4), "=" .. n, "t", env))()
        end
    end
    NV.tkey = function() return "chest" end
    NV.tpos = function(t) return t.actor.x, t.actor.y, t.actor.z end
    S.target = { cat = "chest", actor = CHEST }
    NV.goal = { x = 0, y = 0, z = 0, cat = "chest", key = "chest", chest = kind == 4 and "item" or true }
    return NV, S
end
local function at(S, x, y, z) S.me = { x = x, y = y, z = (z or 0) + 82 }; return S.me, x, y, (z or 0) + 82 end
local function keys(k) return k and ((k.u and "U" or "") .. (k.d and "D" or "") .. (k.l and "L" or "") .. (k.r and "R" or "")) or "none" end

test("the step after Arrived: one key, straight at the chest; still no prompt: away from it and back", function()
    for _, q in ipairs({
        { 170, 45, "D", "U" },        -- behind it and beside its middle (was down-left, looking left)
        { -150, 60, "U", "D" },       -- before it, a little aside
        { 40, -120, "R", "L" },       -- from its side
        { -110, -130, "R", "L" } }) do
        local NV, S = mod()
        at(S, q[1], q[2])
        NV.face_goal()
        assert(keys(NV.face) == q[3] and not NV.face.on, string.format("at (%d,%d): %s", q[1], q[2], keys(NV.face)))
        assert(NV.iapproach and NV.iapproach.boxes == NV.CHEST_BOXES, "it doesn't wait for the prompt")
        NV.face_goal(2)
        assert(keys(NV.face) == q[4] and NV.face.on and keys(NV.face.on) == q[3],
            string.format("at (%d,%d), the second: %s then %s", q[1], q[2], keys(NV.face), keys(NV.face.on)))
        assert(NV.face.till - S.clock <= 0.11 and NV.face.on.held, "away for too long")
    end
end)
test("the step after Arrived too far off, or at a hidden item's corner: closer, as before", function()
    local NV, S = mod()
    at(S, -270, 20)
    NV.face_goal()
    NV.face_goal(2)
    assert(keys(NV.face) == "U" and not NV.face.on, "turned away before it was near: " .. keys(NV.face))
    NV, S = mod(nil, 4)
    at(S, 100, 100)
    NV.face_goal()
    assert(NV.iapproach.boxes == NV.ITEM_BOXES and keys(NV.face) == "DL", "hidden item: " .. keys(NV.face))
    at(S, 100, 10)
    NV.face_goal(2)
    assert(keys(NV.face) == "U" and keys(NV.face.on) == "D", "hidden item, near: " .. keys(NV.face))
end)

test("Arrived: within 170 on its floor, or where the game opens the chest", function()
    local NV, S = mod({ box(-1500, -160, -1500, 1500, 0, 200) })   -- (a terrace before it)
    for _, q in ipairs({ { 200, 0, 0, true }, { 240, 0, 0, false }, { 0, 146, 0, true }, { 0, 165, 0, true },
        { 160, 160, 0, false }, { -165, 0, 200, false }, { -420, 0, 200, false } }) do
        local p, x, y, z = at(S, q[1], q[2], q[3])
        assert(NV.at_goal(p, x, y, z, math.sqrt(x * x + y * y)) == q[4], string.format("at (%d,%d,%d)", q[1], q[2], q[3]))
    end
    -- (a lower one: near enough by its height alone, but a floor up)
    NV, S = mod({ box(-1500, -160, -1500, 1500, 0, 150) })
    local p, x, y, z = at(S, -165, 0, 150)
    assert(not NV.at_goal(p, x, y, z, 165), "on a terrace 150 over it")
    -- the way ends where it opens (NV.chest_cell): on to there, not 160 off past its corner
    NV, S = mod(nil, 4)
    p, x, y, z = at(S, 110, 110)
    assert(NV.at_goal(p, x, y, z, 156), "a hidden item 156 off")
    NV.goal.opens = true
    assert(not NV.at_goal(p, x, y, z, 156), "156 off, but it can't be picked up from there")
    p, x, y, z = at(S, 125, 50)
    assert(NV.at_goal(p, x, y, z, 135), "where it can")
    -- a table before it: across that, not through a wall as high as a house
    for _, q in ipairs({ { 90, true }, { 400, false } }) do
        NV, S = mod({ box(160, 170, -300, 300, 0, q[1]) })
        local p, x, y, z = at(S, 212, 0)
        assert(NV.at_goal(p, x, y, z, 212) == q[2], q[1] .. " high between")
    end
end)
test("stuck: there where the chest opens a step ahead, and at the end of the way to a person", function()
    local NV, S = mod({ box(-300, 300, 260, 270, 0, 90) })
    local p, x, y, z = at(S, 0, 190)
    assert(not NV.at_goal(p, x, y, z, 190) and NV.stuck_there(p, x, y, z, false), "a step before the chest")
    p, x, y, z = at(S, 0, 311)
    assert(not NV.stuck_there(p, x, y, z, true), "behind the fence")
    NV, S = mod({ box(-300, 300, 130, 140, 0, 90) })
    p, x, y, z = at(S, 0, 190)
    assert(not NV.stuck_there(p, x, y, z, true), "a fence before that step")
    p, x, y, z = at(S, 150, 150)
    assert(not NV.stuck_there(p, x, y, z, true), "past the chest's corner: first another way")
    NV.goal = { x = 0, y = 0, z = 0, cat = "npc", chest = "person" }
    p, x, y, z = at(S, 150, 150)
    assert(NV.stuck_there(p, x, y, z, true) and not NV.stuck_there(p, x, y, z, false), "a person, on the last leg only")
    p, x, y, z = at(S, 200, 200)
    assert(not NV.stuck_there(p, x, y, z, true), "a person 283 off")
    NV, S = mod({ box(-60, 60, -60, 60, 180, 200) }, 4)
    NV.goal = { x = 0, y = 0, z = 290, cat = "npc", chest = "person" }
    p, x, y, z = at(S, 150, 0)
    assert(not NV.stuck_there(p, x, y, z, true), "a person on a gallery 200 up")
    for _, c in ipairs({ "spot", "exit", "door", "building", "through", "event" }) do
        NV.goal = { x = 0, y = 0, z = 0, cat = c }
        p, x, y, z = at(S, 100, 100)
        assert(not NV.stuck_there(p, x, y, z, true), c .. ": you go into that")
    end
end)
test("the new routes used up: the next side, the honest word, there after all, or interrupted", function()
    local NV, S = mod()
    local failed_spot, faced = nil, 0
    NV.spot_failed = function(g) failed_spot = g end
    NV.face_goal = function() faced = faced + 1 end
    NV.stepin_prompt = function() return false end
    NV.stepin_fail = function() return "Entrance not reached" end
    local function gaveup(goal, x, y)
        NV.goal, S.said = goal, {}
        at(S, x, y)
        NV.walk_gaveup()
        return table.concat(S.said, "|")
    end
    local spot = { x = 0, y = 0, z = 0, cat = "spot" }
    assert(gaveup(spot, 100, 0) == "" and failed_spot == spot, "another side of a chest")
    assert(gaveup({ x = 0, y = 0, z = 0, cat = "shop", stepin = true }, 200, 0) == "Entrance not reached")
    assert(gaveup({ x = 0, y = 0, z = 0, cat = "npc", chest = "person" }, 200, 0) == "Arrived" and faced == 1)
    assert(gaveup({ x = 0, y = 0, z = 0, cat = "npc", chest = "person" }, 400, 0) == "Walk interrupted, backspace to resume")
    assert(gaveup({ x = 0, y = 0, z = 0, cat = "exit" }, 100, 0) == "Walk interrupted, backspace to resume")
    assert(gaveup(nil, 100, 0) == "Walk interrupted, backspace to resume" and faced == 1)
end)

test("another side of a chest: one it opens from, not into a wall, not where you were", function()
    -- open behind it and to its left only (y > 0); you before it
    local walls = { box(-160, -140, -400, 400, 0, 400), box(-140, 400, -80, -60, 0, 400) }
    local NV, S = mod(walls)
    local ia = { addr = 0x1000, x = 0, y = 0, z = 0, spots = {}, boxes = NV.CHEST_BOXES }
    local seen = {}
    for i = 1, 4 do
        local spot = NV.item_spot(ia, S.me, -230, 0)
        if not spot then break end
        seen[i] = spot
        assert(spot.x > -100 and spot.y > -30, string.format("behind a wall: (%.0f,%.0f)", spot.x, spot.y))
        assert(NV.open_face(NV.CHEST_BOXES, spot.x, spot.y, 0), string.format("it doesn't open at (%.0f,%.0f)", spot.x, spot.y))
        for j = 1, i - 1 do
            assert((spot.x - seen[j].x) ^ 2 + (spot.y - seen[j].y) ^ 2 >= 3600, "tried before")
        end
        ia.spots[#ia.spots + 1] = spot
    end
    assert(#seen >= 2, #seen .. " sides found")
    -- walls right beside and behind it, a cupboard before it: none, and why
    NV, S = mod({ box(-160, -45, -400, 400, 0, 400), box(122, 130, -400, 400, 0, 400), box(-42, 122, -58, -52, 0, 400),
        box(-42, 122, 52, 58, 0, 400) })
    at(S, -230, 0)
    local spot, _, why = NV.item_spot({ x = 0, y = 0, z = 0, spots = {}, boxes = NV.CHEST_BOXES }, S.me, -230, 0)
    assert(not spot and why, "a side behind the wall")
    -- room for the body there? (posts beside its front and its back; the way to its sides shut)
    NV, S = mod({ box(-120, -60, 60, 70, 0, 400), box(-120, -60, -70, -60, 0, 400), box(-40, 400, 52, 58, 0, 400),
        box(-40, 400, -58, -52, 0, 400), box(150, 190, 20, 30, 0, 400) })
    assert(NV.body_fits(-90, 0, 0) and not NV.body_fits(-90, 50, 0), "room before it, none beside the post")
    at(S, 0, 400)
    spot = NV.item_spot({ x = 0, y = 0, z = 0, spots = {}, boxes = NV.CHEST_BOXES }, S.me, 0, 400)
    assert(spot and spot.x == -90 and spot.y == 0, "no room there: " .. (spot and spot.x .. "," .. spot.y or "none"))
end)
test("another side of a chest: one you haven't stood at before the next place along the same", function()
    local NV, S = mod()
    local ia = { x = 0, y = 0, z = 0, spots = {}, boxes = NV.CHEST_BOXES }
    local seen = {}
    at(S, 0, 90)
    for i = 1, 4 do
        local fx, fy = NV.open_face(NV.CHEST_BOXES, S.me.x, S.me.y, 0)
        assert(not seen[fx .. "," .. fy], i .. ": that side again")
        seen[fx .. "," .. fy] = true
        local spot = NV.item_spot(ia, S.me, S.me.x, S.me.y)
        ia.spots[i] = spot
        at(S, spot.x, spot.y)
    end
end)
test("another side of a hidden item: all round it, as before", function()
    local NV, S = mod({ box(-20, 20, -300, -60, 0, 400) }, 4)   -- (a wall on its right side)
    local ia = { x = 0, y = 0, z = 0, spots = {}, boxes = NV.ITEM_BOXES }
    at(S, 0, -400)
    local spot = NV.item_spot(ia, S.me, 0, -400)
    assert(spot and math.abs(spot.y) < 135 and math.abs(spot.x) > 40, "through the wall")
    -- (not from a block beside it: the box you carry begins 18 over your feet)
    NV, S = mod({ box(-300, -60, -300, 300, 0, 100) }, 4)
    at(S, -300, 0, 100)
    spot = NV.item_spot({ x = 0, y = 0, z = 0, spots = {}, boxes = NV.ITEM_BOXES }, S.me, -300, 0)
    assert(spot and spot.x > -60, "from the block")
end)

test("a wall is learned a step before a chest, the chest itself is none", function()
    local NV, S = mod({ box(-1500, -160, -1500, 1500, 0, 200), box(-170, -160, -1500, 1500, 200, 320) })
    NV.walls = { key = nil, list = {} }
    NV.people_scan = function() return {} end
    NV.path, NV.wp = { { x = -500, y = 0 }, { x = 0, y = 0 } }, 2
    assert(NV.learn_wall(at(S, -210, 0, 200)) and #NV.walls.list == 1, "the terrace's railing, 165 from its middle")
    local NV2, S2 = mod()
    NV2.walls = { key = nil, list = {} }
    NV2.people_scan = function() return {} end
    NV2.path, NV2.wp = { { x = 500, y = 0 }, { x = 0, y = 0 } }, 2
    assert(not NV2.learn_wall(at(S2, 161, 0)) and #NV2.walls.list == 0, "the chest's own back")
    -- (nothing is learned where the walk is there: only who stands in the way)
    local p, x, y, z = at(S, -210, 0, 200)
    NV.walls.list = {}
    assert(not NV.learn_wall(p, x, y, z, true) and #NV.walls.list == 0, "learned while looking")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
