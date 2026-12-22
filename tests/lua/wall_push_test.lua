-- Unit test of what the wall radar counts as a wall (main.lua, M.wall_push): the player's
-- body pushed to a side, along walls and up steps as the engine walks it (user 2026-12-22:
-- "a wall sounded in front of me, but I could walk on; and when I walked back, it was gone").
-- On made-up places of known shape, through scripts/router-sim (world.lua's capsule and rays,
-- walk.lua's walking).
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\wall_push_test.lua scripts\Mods\OP1Access\Scripts\main.lua <temp dir>
local main_path = assert(arg[1], "usage: wall_push_test.lua <main.lua> <temp dir>")
local dir = (arg[0]:match("^(.*)[/\\]tests[/\\]lua[/\\][^/\\]*$") or ".") .. "/scripts/router-sim/"
local W, walls, walk = dofile(dir .. "world.lua"), dofile(dir .. "walls.lua"), dofile(dir .. "walk.lua")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local fails, n = 0, 0
local function check(ok, what)
    n = n + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end

-- a box, turned by yaw (degrees) about its middle; flags 3: everybody sees it, 2: an
-- invisible wall
local function box(cx, cy, z0, z1, hx, hy, yaw, flags)
    local c, s = math.cos(math.rad(yaw or 0)), math.sin(math.rad(yaw or 0))
    local ex, ey = hx * math.abs(c) + hy * math.abs(s), hx * math.abs(s) + hy * math.abs(c)
    local pl = {}
    for _, q in ipairs({ { c, s, hx }, { -c, -s, hx }, { -s, c, hy }, { s, -c, hy } }) do
        pl[#pl + 1] = q[1]; pl[#pl + 1] = q[2]; pl[#pl + 1] = 0; pl[#pl + 1] = q[1] * cx + q[2] * cy + q[3]
    end
    for _, v in ipairs({ 0, 0, 1, z1, 0, 0, -1, -z0 }) do pl[#pl + 1] = v end
    return { flags or 3, cx - ex, cx + ex, cy - ey, cy + ey, z0, z1, pl }
end
-- a wall `far` ahead, its face turned by `deg` out of your way (0 head on), 1200 wide
local function slanted(far, deg)
    local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
    return box(far + 20 * c, 20 * s, -10, 300, 20, 600, deg)   -- (its face crosses your way at `far`)
end
local FLOOR = box(0, 0, -60, 0, 3000, 3000)
local player = { GetAddress = function() return 1 end }
local M, looks
local function place(...) M = walls(source, W.load({ FLOOR, ... })); return M end
-- one side from where you stand (0, 0): what the radar says, and what a ray in your middle does
local function side(name)
    for _, d in ipairs(M.DIRS) do
        if d.name == name then
            M.calls = 0
            local got = M.wall_look(nil, player, d, 0, 0, 82, 450)
            looks = M.calls
            return got, M.wall_at(nil, player, d, 0, 0, 82, 450)
        end
    end
end
local function is(got, want, e) return want and got and math.abs(got - want) <= (e or 2) or not want and not got end
local function said(v) return v and string.format("%.0f", v) or "none" end
local function expect(name, want, what, e)
    local got = side(name)
    check(is(got, want, e), string.format("%s: %s, not %s", what, said(want), said(got)))
end

-- straight ahead a wall is where it was
place(slanted(205, 0))
expect("up", 205, "a wall head on")
expect("down", nil, "nothing behind")
check(looks <= 4, "open ground takes few looks: " .. looks)
expect("left", nil, "nor beside")
place(slanted(445, 0)); expect("up", 445, "the farthest that sounds")
place(slanted(460, 0)); expect("up", nil, "one farther off")
place(box(100, 0, 0, 300, 20, 600, 0, 2)); expect("up", 80, "an invisible wall")

-- A SLANTED ONE YOU SLIDE ALONG IS NONE (the wilds of F_Snow_3_1, 2026-12-22: 40 degrees off,
-- 205 ahead by the ray; holding Up led on along it)
place(slanted(205, 40))
local got, ray = side("up")
check(not got and is(ray, 205), "a wall 40 degrees off: you slide along it (" .. said(got) .. "), the ray stops at it (" .. said(ray) .. ")")
place(slanted(205, -55)); expect("up", nil, "nor one 55 degrees off to the other side")
place(slanted(205, 20)); expect("up", 205, "but one only 20 degrees off, where you hardly get on, is", 6)
place(box(140, -60, 0, 300, 50, 50), box(200, 95, 0, 300, 600, 20))
expect("up", nil, "round a corner 10 into your way, into a passage of 85: you slide through")
place(box(140, -55, 0, 300, 50, 50))
expect("up", nil, "round a corner 5 into your way: slowly at first, but within half a second")
-- into a corner behind it you don't get either
place(slanted(205, 40), box(320, 0, 0, 300, 20, 600)); expect("up", 300, "a wall behind the slanted one", 3)
place(slanted(205, 40), box(0, -300, 0, 300, 600, 20))
local b = walk(W.load({ FLOOR, slanted(205, 40), box(0, -300, 0, 300, 600, 20) }))
local body = b.stand(0, 0)
for _ = 1, 120 do b.step(body, 1, 0, 1 / 60) end
expect("up", body.x + 40, "the corner it leads into, where walking ends", 4)

-- what the ray in the middle of you misses
place(box(200, 151, 0, 300, 50, 150))                    -- (its corner 1 beside the ray)
got, ray = side("up")
check(is(got, 150, 3) and not ray, "a wall that begins 1 beside your middle (Stillschnee, the same day): " .. said(got))
place(box(200, 180, 0, 300, 50, 150)); expect("up", nil, "one that begins 30 beside it: you slip past")
place(box(200, 0, 0, 60, 50, 300))
got, ray = side("up")
check(is(got, 150) and not ray, "one only 60 high: " .. said(got))
place(box(200, 0, 0, 49, 50, 300)); expect("up", 150, "one 49 high (the steps in T_Mount_L_A): too high to step on")
place(box(200, 230, 0, 300, 50, 200), box(200, -230, 0, 300, 50, 200)); expect("up", 160, "a gap of 60", 12)
place(box(200, 250, 0, 300, 50, 200), box(200, -250, 0, 300, 50, 200)); expect("up", nil, "a gap of 100")
place(box(200, 0, 0, 300, 10, 10)); expect("up", 190, "a post right ahead")
place(box(200, 30, 0, 300, 10, 10)); expect("up", nil, "a post 30 beside your middle")

-- up a step and stairs you walk; up a high one you don't
place(box(500, 0, -10, 30, 300, 600)); expect("up", nil, "a step 30 high")
place(box(500, 0, -10, 45, 300, 600)); expect("up", nil, "one of 45, the highest you take")
place(box(500, 0, -10, 30, 350, 600), box(560, 0, -10, 60, 350, 600), box(620, 0, -10, 90, 350, 600)); expect("up", nil, "stairs")
place(box(500, 0, -10, 60, 300, 600)); expect("up", 200, "a step 60 high")
place(box(500, 0, -10, 30, 350, 600), box(640, 0, -10, 300, 350, 600)); expect("up", 290, "a wall on top of the step")

-- slopes: ground 100 apart from -600 to 1400, as high as height(x)
local function hills(height, ...)
    local h = {}
    for u = 0, 20 do for _ = 0, 20 do h[#h + 1] = height(u * 100 - 600) * 128 end end
    M = walls(source, W.load({ terrain = { { -600, -1000, 0, 100, 0, 0, 100, 1 / 128, 21, 21, h } }, ... }))
end
local function rise(deg, from) return function(x) return math.max(0, x - from) * math.tan(math.rad(deg)) end end
hills(rise(35, 100))
got, ray = side("up")
check(not got and ray, "a slope of 35 degrees is walked up (" .. said(got) .. "), the ray stops at it (" .. said(ray) .. ")")
for _, deg in ipairs({ 52, 55, 60, 64, 70, 80 }) do
    hills(rise(deg, 100))
    got = side("up")
    -- (the body's round foot touches it before your middle is over its bottom, at 100)
    local want = 100 - (40 - 42 * math.cos(math.rad(deg))) / math.sin(math.rad(deg)) + 40
    check(is(got, want, 12), string.format("one of %d is a wall: %s, not %s", deg, said(want), said(got)))
end
hills(rise(47, 100)); expect("up", nil, "one of 47 is none yet")
hills(function(x) return -math.max(0, x - 100) * 0.45 end, box(320, 0, -300, 20, 20, 600))
got, ray = side("up")
check(is(got, 300, 3) and not ray, "downhill a wall that stands low: " .. said(got))
hills(function(x) return -math.max(0, x) * 0.45 end, box(200, 0, -300, -10, 20, 600))
expect("up", 180, "  one 70 high, its top below your feet", 4)
hills(function(x) return -math.min(math.max(0, x), 130) * 0.45 end, box(170, 0, -300, 10, 20, 600))
expect("up", 150, "  one 60 high where the slope ends", 4)
hills(function(x) return x > 200 and -250 or 0 end); expect("up", nil, "off a ledge you walk")
-- down stairs that end 110 above the ground (T_Mount_L_B, 2026-12-22: the body was taken to
-- stick in the edge it had just walked off, so a wall clicked on and off all the way down)
do
    local S = { box(0, 0, -300, -270, 3000, 3000), box(-300, 0, -270, 0, 300, 300) }
    for k = 1, 8 do S[#S + 1] = box(40 * k - 20, 0, -270, -20 * k, 20, 300) end
    local world = W.load(S)
    local stand = walk(world).stand
    M = walls(source, world)
    local function sides(x, d)
        local b = stand(x, 0, 200)
        return M.wall_look(nil, player, d, b.x, b.y, b.z, 450)
    end
    local up, down
    for _, d in ipairs(M.DIRS) do up, down = d.name == "up" and d or up, d.name == "down" and d or down end
    local false_walls = {}
    for x = -100, 340, 4 do
        for _, d in ipairs({ up, x < 320 and down or nil }) do
            local hd = sides(x, d)
            if hd then false_walls[#false_walls + 1] = string.format("%s from %d: %.0f", d.name, x, hd) end
        end
    end
    check(#false_walls == 0, #false_walls .. " walls on stairs without one, the first " .. tostring(false_walls[1]))
    check(is(sides(500, down), 180, 3), "from below their end is a wall: " .. said(sides(500, down)))
end

-- at a wall: it is no wall ahead
place(box(0, -60, 0, 300, 1000, 20))                     -- (its face 40 to the left)
expect("left", 40, "the wall you touch"); expect("up", nil, "  isn't in the way along it"); expect("right", nil, "  nor away from it")
place(box(0, -57, 0, 300, 1000, 20))                     -- (3 into it)
expect("left", 40, "a wall you are in by a hair", 4); expect("up", nil, "  isn't in the way along it either")
place(box(0, 0, 0, 300, 30, 30))
for _, d in ipairs(M.DIRS) do expect(d.name, nil, "in the middle of something: says nothing, " .. d.name) end

-- A PUSH THAT FAILS: the ray, in the same look, and no push for the next 30 s
place(slanted(205, 40))
M.shim.Sweep = function() return false end
got = side("up")
check(is(got, 205) and M.body_native == false, "a push that fails: the ray's " .. said(got))
check(M.body_retry_t and M.body_retry_t - os.clock() > 25, "  tried again in 30 s")
check(#M.said == 1 and M.said[1]:find("push failed"), "  and it's in the log once")

-- THE CHECK BEFORE THE FIRST PUSH: pushed down, the body rests on the floor under you
local function setup(sweep, p)
    place()
    M.body_native, M.shim.Sweep = nil, sweep or M.shim.Sweep
    M.tr_player(player)
    M.body_setup(p or {}, 0, 0, 82)
    return M.body_native, M.said[#M.said]
end
local ok, line = setup()
check(ok == true and line:find("BODY ready"), "on a floor it works: " .. tostring(line))
check(M.BODY.r == 40 and M.BODY.hh == 80 and M.BODY.step == 45, "  with the usual body where the character doesn't say")
ok, line = setup(nil, { CapsuleComponent = { CapsuleRadius = 34, CapsuleHalfHeight = 88 },
    CharacterMovement = { MaxStepHeight = 30, WalkableFloorZ = 0.71, MaxWalkSpeed = 670 } })
check(M.BODY.r == 34 and M.BODY.hh == 88 and M.BODY.step == 30 and M.BODY.walk == 0.71, "  else with the character's own")
setup(nil, { CapsuleComponent = { CapsuleRadius = 0, CapsuleHalfHeight = 1e9 }, CharacterMovement = { MaxStepHeight = -1, WalkableFloorZ = "x" } })
check(M.BODY.r == 40 and M.BODY.hh == 80 and M.BODY.step == 45 and M.BODY.walk == 0.64, "  but no nonsense")
ok = setup(function() return true, false end)
check(ok == false and M.body_retry_t - os.clock() > 25, "nothing under you: not ready, tried again in 30 s")
ok = setup(function() return true, true, 0, 0, 0, 1, 1, 5 end)
check(ok == false, "always in something: not ready")
ok = setup(function() return false end)
check(ok == false, "a call that fails: not ready")
M = walls(source, W.load({ FLOOR, box(0, 0, 180, 300, 500, 500) }))   -- (180 high: no room for a push from 50 above you)
M.body_native = nil
M.tr_player(player); M.body_setup({}, 0, 0, 82)
check(M.body_native == true, "under a low ceiling: ready (" .. tostring(M.said[#M.said]) .. ")")

-- AGAINST WALKING: 60 places among random boxes, posts, steps and slanted walls, all four
-- sides: what the body says, and where half a second of walking gets you on less than a
-- fifth of its way. (On real levels: scripts/router-sim/walls.lua.)
do
    math.randomseed(3)
    local wrong, sides, most, ray_wrong = 0, 0, 0, 0
    for _ = 1, 15 do
        local S = { FLOOR }
        for _ = 1, 26 do
            S[#S + 1] = box(math.random(-900, 900), math.random(-900, 900), -10, ({ 30, 60, 300 })[math.random(3)],
                math.random(10, 150), math.random(10, 150), math.random(0, 89))
        end
        local world = W.load(S)
        M = walls(source, world)
        local w = walk(world)
        for _ = 1, 4 do
            local at, tries = nil, 0
            repeat
                local x, y = math.random(-500, 500), math.random(-500, 500)
                at, tries = w.stand(x, y), tries + 1
                if at and (at.floor or 99) > 1 then at = nil end
                if at and select(2, world.sweep(x, y, at.z, x, y + 0.01, at.z, 42, 80, "pawn")) then at = nil end
            until at or tries > 50
            for _, d in ipairs(at and M.DIRS or {}) do
                M.calls = 0
                local g = M.wall_look(nil, player, d, at.x, at.y, at.z, 450)
                most = math.max(most, M.calls)
                local r = M.wall_at(nil, player, d, at.x, at.y, at.z, 450)
                local c = {}
                for k, v in pairs(at) do c[k] = v end
                c.v = 670
                local on, want = { [0] = 0 }, nil
                for i = 1, 300 do
                    w.step(c, d.dx, d.dy, 1 / 60)
                    on[i] = (c.x - at.x) * d.dx + (c.y - at.y) * d.dy
                    if i >= 30 and on[i] - on[i - 30] < 67 then
                        local j = i - 30
                        while j < i and on[j + 1] - on[j] > 2.2 do j = j + 1 end
                        want = on[j] + 40 < 450 and on[j] + 40 or nil
                        break
                    end
                    if i >= 30 and on[i - 30] > 410 then break end
                end
                sides = sides + 1
                if not is(g, want, 40) then wrong = wrong + 1 end
                if not is(r, want, 40) then ray_wrong = ray_wrong + 1 end
            end
        end
    end
    check(sides >= 200, "enough places: " .. sides .. " sides")
    check(wrong <= 0.05 * sides, string.format("%d of %d sides not as walked (the ray: %d)", wrong, sides, ray_wrong))
    check(ray_wrong > 3 * wrong, "far fewer than the ray's " .. ray_wrong)
    check(most <= 40, "at most " .. most .. " looks for a side")
    print(string.format("  among random boxes: %d of %d sides not as walked, the ray %d; at most %d looks a side", wrong, sides, ray_wrong, most))
end

if fails > 0 then print(fails .. " of " .. n .. " FAILED"); os.exit(1) end
print("wall_push_test: all " .. n .. " passed")
