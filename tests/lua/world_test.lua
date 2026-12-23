-- Unit test of scripts/router-sim/world.lua: the rays and the pushed capsule on shapes whose
-- answers are known -- the offline tools (route, compare, ring, walls) stand on them. The
-- terrain (the snow hills) and the capsule since 2026-12-22.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\world_test.lua scripts\Mods\OP1Access\Scripts\main.lua <temp dir>
local dir = (arg[0]:match("^(.*)[/\\]tests[/\\]lua[/\\][^/\\]*$") or ".")
local W = dofile(dir .. "/scripts/router-sim/world.lua")
local fails, n = 0, 0
local function check(ok, what)
    n = n + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end
local function near(a, b, e) return type(a) == "number" and math.abs(a - b) < (e or 0.05) end

-- a box, turned by yaw (degrees) about its middle; flags as level-collision.py's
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
local R, HH = 40, 80
local function push(w, sx, sy, sz, ex, ey, ez, ch) return w.sweep(sx, sy, sz, ex, ey, ez, R, HH, ch or "pawn") end

-- a wall across the way: the capsule stops a radius before it
do
    local w = W.load({ box(200, 0, 0, 300, 50, 400) })
    local _, hit, oh = push(w, 0, 0, 82, 450, 0, 82)
    check(hit and near(oh.Distance, 110), "a wall 150 ahead stops the capsule after 110: " .. tostring(oh and oh.Distance))
    check(near(oh.Normal.X, -1) and near(oh.Normal.Y, 0) and near(oh.Up, 0) and not oh.Inside, "its face looks at you, upright")
    check(select(2, push(w, 0, 0, 82, 100, 0, 82)) == false, "a push of 100 doesn't reach it")
    check(select(2, push(w, 0, 0, 82, -450, 0, 82)) == false, "nor does one away from it")
    check(select(2, push(w, 100, 0, 82, 100, 300, 82)) == false, "nor one along it, 10 off")
    check(select(2, push(w, 110, 0, 82, 110, 300, 82)) == false, "nor one along it, touching it")
    _, hit, oh = push(w, 110, 0, 82, 111, 300, 82)
    check(hit and not oh.Inside and near(oh.Distance, 0), "but one into it does, at once")
    _, hit, oh = push(w, 130, 0, 82, 230, 0, 82)
    check(hit and oh.Inside and oh.Distance == 0 and near(oh.Normal.X, -1), "started 20 into it: inside, the way out is back")
    local _, h2, o2 = w.line_blocked(nil, nil, 0, 0, 82, 450, 0, 82, "pawn")
    check(h2 and near(o2.Distance, 150), "a ray reaches its face")
end
-- a slanted wall: the radius counts across it
do
    local w = W.load({ box(400, 0, 0, 300, 50, 600, 40) })
    local _, hit, oh = push(w, 0, 0, 82, 450, 0, 82)
    local c = math.cos(math.rad(40))
    check(hit and near(oh.Distance, 400 - (50 + R) / c, 0.1), "a wall turned by 40 degrees: " .. tostring(oh and oh.Distance))
    check(near(oh.Normal.X, -c, 0.001) and near(oh.Normal.Y, -math.sin(math.rad(40)), 0.001), "its face, turned")
end
-- past a corner: a circle against a point
do
    local w = W.load({ box(200, 100, 0, 300, 50, 80) })   -- its corner at (150, 20)
    local _, hit, oh = push(w, 0, 0, 82, 450, 0, 82)
    check(hit and near(oh.Distance, 150 - math.sqrt(R * R - 20 * 20), 0.1), "a corner 20 beside the way: " .. tostring(oh and oh.Distance))
    check(near(oh.Normal.Y, -0.5, 0.01), "pushed away from the corner")
    check(select(2, push(w, 0, -21, 82, 450, -21, 82)) == false, "a corner 41 beside the way is passed")
    check(select(2, w.line_blocked(nil, nil, 0, 0, 82, 450, 0, 82, "pawn")) == false, "the ray in the middle misses it")
end
-- a step: the round end meets its edge
do
    local w = W.load({ box(300, 0, -50, 30, 150, 400) })   -- 30 high, from x = 150
    local _, hit, oh = push(w, 0, 0, HH, 450, 0, HH)
    check(hit and near(oh.Distance, 150 - math.sqrt(R * R - (R - 30) ^ 2), 0.1), "a step 30 high: " .. tostring(oh and oh.Distance))
    check(near(oh.Normal.Z, 10 / 40, 0.01) and near(oh.Up, 0), "touched at its edge, its face upright")
    check(select(2, push(w, 0, 0, HH + 31, 450, 0, HH + 31)) == false, "lifted over it: free")
    _, hit, oh = push(w, 300, 0, 200, 300, 0, 0)
    check(hit and near(oh.Distance, 200 - HH - 30) and near(oh.Up, 1), "down on it")
end
-- who sees what: an invisible wall (2) only by the capsule's profile
do
    local w = W.load({ box(200, 0, 0, 300, 50, 400, 0, 2) })
    check(select(2, push(w, 0, 0, 82, 450, 0, 82)) and not select(2, push(w, 0, 0, 82, 450, 0, 82, 0)), "invisible walls: the profile only")
end

-- the terrain: 5 x 4 points, 100 apart, 128 units of height a unit; origin (1000, 2000, 50),
-- turned by yaw
local function terrain(yaw, height)
    local c, s = math.cos(math.rad(yaw)), math.sin(math.rad(yaw))
    local h = {}
    for u = 0, 4 do for v = 0, 3 do h[#h + 1] = height(u, v) * 128 end end
    return { terrain = { { 1000, 2000, 50, 100 * c, 100 * s, -100 * s, 100 * c, 1 / 128, 5, 4, h } } }
end
for _, yaw in ipairs({ 0, 90, -55 }) do
    local c, s = math.cos(math.rad(yaw)), math.sin(math.rad(yaw))
    local function at(u, v) return 1000 + 100 * (u * c - v * s), 2000 + 100 * (u * s + v * c) end
    local flat = W.load(terrain(yaw, function() return 7 end))
    for _, q in ipairs({ { 0.5, 0.5 }, { 2, 1 }, { 3.9, 2.9 }, { 1.3, 2.6 } }) do
        local x, y = at(q[1], q[2])
        check(near(flat.floor(x, y, 500), 57), string.format("flat ground, turned by %d, at %.1f, %.1f: %s", yaw, q[1], q[2], tostring(flat.floor(x, y, 500))))
    end
    local x, y = at(4.2, 1)
    check(flat.floor(x, y, 500) == nil, "none beside it")
    x, y = at(2, 1)
    check(select(2, flat.line_blocked(nil, nil, x, y, 0, x, y, 500, "pawn")) == false, "a ray from below goes through")
    check(select(2, flat.line_blocked(nil, nil, x, y, 500, x, y, 0, 0)), "channel 0 sees it too")
    -- a slope of 60 a quad along u, 20 along v
    local slope = W.load(terrain(yaw, function(u, v) return 60 * u + 20 * v end))
    for _, q in ipairs({ { 0.5, 0.5 }, { 1.2, 2.7 }, { 3.3, 0.1 } }) do
        x, y = at(q[1], q[2])
        check(near(slope.floor(x, y, 900), 50 + 60 * q[1] + 20 * q[2]), "a slope: " .. tostring(slope.floor(x, y, 900)))
    end
    -- a level ray up it, from over the foot: into the slope where that is as high
    local x0, y0 = at(0.1, 1.5)
    local x1, y1 = at(4, 1.5)
    local _, hit, oh = slope.line_blocked(nil, nil, x0, y0, 50 + 150, x1, y1, 50 + 150, "pawn")
    check(hit and near(oh.Distance, ((150 - 30) / 60 - 0.1) * 100, 0.1), "a level ray meets the slope: " .. tostring(oh and oh.Distance))
    local nl = math.sqrt(0.6 ^ 2 + 0.2 ^ 2 + 1)
    check(near(oh.Normal.Z, 1 / nl, 0.001) and near(oh.Normal.X, -(0.6 * c - 0.2 * s) / nl, 0.001), "its face")
    -- the capsule on it: its round end rests on the slope, and a level push is stopped by it
    x, y = at(2, 1.5)
    local _, h2, o2 = push(slope, x, y, 900, x, y, 0)
    check(h2 and near(o2.Up, 1 / nl, 0.001) and near(900 - o2.Distance - HH, 50 + 150 + R * (nl - 1), 0.2), "down on the slope: " .. tostring(o2 and 900 - o2.Distance - HH))
end
-- ground split along the diagonal from (u, v) to (u + 1, v + 1)
do
    local w = W.load(terrain(0, function(u, v) return (u == 1 and v == 0) and 100 or 0 end))
    check(near(w.floor(1075, 2025, 900), 50 + 50) and near(w.floor(1025, 2075, 900), 50), "the raised corner lifts one triangle")
    check(near(w.floor(1110, 2020, 900), 50 + 80) and near(w.floor(1120, 2010, 900), 50 + 80), "and both of the next quad, on either side of its diagonal")
end

-- a ray along a terrain's edge, which comes out a hair outside its first row (2026-12-23,
-- D_Snow_2_1: an error in the middle of a search)
do
    local w = W.load({ terrain = { { 1333 / 7, -290, 0, -53.523042237362148, 8.394012063191628, -8.394012063191628,
        -53.523042237362148, 1, 3, 2, { 25, 33, 19, 49, 25, 25 }, 1 } } })
    local ok, err = pcall(w.line_blocked, nil, nil, 187.9721107615735, -305.66321885700944, 200, 185.47498150630682,
        -321.58575430199346, -200, "pawn")
    check(ok, "along its edge: " .. tostring(err))
end

-- what a ray hit has its names, a terrain and a solid (the nearer one's); an older file has none
do
    local t = terrain(0, function() return 0 end)
    t.terrain[1][12], t.names = 1, { { "", "Landscape_0", "MlsMI_Snow_Grd_Snow_01" }, { "ObjMD_Rock_A", "ObjMD_Rock_A_3", "FootStep_Rock", 50, 150, 20, 20 } }
    t[1] = box(1200, 2150, 50, 150, 20, 20)
    t[1][9] = 2
    local w = W.load(t)
    local function down(x, y, ch)
        local _, hit, oh = w.line_blocked(nil, nil, x, y, 500, x, y, 0, ch)
        return hit and oh.Who and oh.Who[3]
    end
    check(down(1100, 2150, 0) == "MlsMI_Snow_Grd_Snow_01", "the terrain: " .. tostring(down(1100, 2150, 0)))
    check(down(1200, 2150, 0) == "FootStep_Rock", "the rock on it: " .. tostring(down(1200, 2150, 0)))
    t.names = nil
    local _, hit, oh = W.load(t).line_blocked(nil, nil, 1200, 2150, 500, 1200, 2150, 0, 0)
    check(hit and oh.Who == nil, "a file without names")
end

-- every hit found is a hit, and the first: random solids and ways
do
    math.randomseed(7)
    local bad = 0
    for _ = 1, 60 do
        local w = W.load({ box(200, math.random(-150, 150), math.random(-100, 60), math.random(80, 300),
            math.random(5, 80), math.random(5, 80), math.random(0, 90)) })
        local _, hit, oh = push(w, 0, 0, 82, 450, 0, 82)
        local full = hit and oh.Distance or 450
        for x = 0, math.floor(full) - 1, 10 do   -- nothing touched before it
            local _, h2, o2 = push(w, x, 0, 82, x + 0.01, 0, 82)
            if h2 and o2.Inside then bad = bad + 1; break end
        end
        if hit then                              -- and just past it the capsule is in
            local _, h2, o2 = push(w, full + 1, 0, 82, full + 1.01, 0, 82)
            if not (h2 and o2.Distance == 0) then bad = bad + 1 end
        end
    end
    check(bad == 0, bad .. " of 60 random boxes met too early or too late")
end

print(string.format("world: %d checks, %d failed", n, fails))
os.exit(fails == 0 and 0 or 1)
