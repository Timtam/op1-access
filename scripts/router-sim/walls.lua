-- The wall radar on a level's real collision, without the game: what it says of each side
-- (main.lua's own code, M.wall_look: the player's body pushed that way), next to the single
-- ray it went by before 2026-12-22 and to walking there (walk.lua: the engine's walking).
-- See docs/router-sim.md.
--
-- Usage: lua walls.lua <main.lua> <world.lua> x,y[,z] [x,y[,z] ...]
--          each spot's four sides
--        lua walls.lua <main.lua> <world.lua> walk <spots> <seed> x,y[,z] [x,y[,z] ...]
--          at <spots> places walked to at random from the given ones: how often the ray and
--          the push go wrong, and the first sides the push does (environment SHOW, default 10)
--   z: a height above the floor you stand on, where floors lie above each other.
-- As a module (tests/lua/wall_push_test.lua): dofile("walls.lua")(main.lua's text, world) ->
--   M, main.lua's functions on that world: M.wall_look(nil, player, dir, x, y, z, len) and
--   what it is made of; M.calls counts the rays and pushes. M.DIRS: the four directions.
local WALL_LEN = 450

local function mod(source, world)
    local M = { tr_native = true, body_native = true, pawn_fidx = 1, calls = 0 }
    local shim = {
        Trace = function(_, sx, sy, sz, ex, ey, ez, ch)
            M.calls = M.calls + 1
            local ok, hit, oh = world.line_blocked(nil, nil, sx, sy, sz, ex, ey, ez, ch == -1 and "pawn" or ch)
            return ok, hit, oh and oh.Distance or 0
        end,
        Sweep = function(_, sx, sy, sz, ex, ey, ez, r, hh)
            M.calls = M.calls + 1
            assert(ex == ex and ey == ey and ez == ez, "a push to nowhere")   -- (the engine wouldn't say)
            local ok, hit, oh = world.sweep(sx, sy, sz, ex, ey, ez, r, hh, "pawn")
            if not hit then return ok, false end
            return ok, true, oh.Distance, oh.Normal.X, oh.Normal.Y, oh.Normal.Z, oh.Up, oh.Inside
        end,
    }
    M.shim, M.said = shim, {}
    local function cut(what, pattern) return (assert(source:match(pattern), "main.lua changed: no " .. what)) end
    local code = "local M, shim, log = ...\n"
        .. cut("WALL_DIRS", "\n(local WALL_DIRS = {.-\n}\n)")
        .. cut("M.tr_player", "\n(M%.tr_player = function%(.-\nend\n)")
        .. cut("M.BODY", "\n(M%.BODY = .-\nM%.body_sweep = function%(.-\nend\n)")
        .. cut("line_blocked", "\n(local function line_blocked%(.-\nend\n)")
        .. cut("the walls", "\n(M%.wall_at = function%(.-\nM%.wall_look = function%(.-\nend\n)")
        .. "M.DIRS = WALL_DIRS\n"
    assert(load(code, "=main.lua (cut)"))(M, shim, function(s) M.said[#M.said + 1] = s end)
    return M
end

if not (arg and arg[0] and arg[0]:match("walls%.lua$")) then return mod end

if #arg < 3 or (arg[3] == "walk" and #arg < 6) then
    io.stderr:write("usage: lua walls.lua <main.lua> <world.lua> [walk <spots> <seed>] x,y[,z] [x,y[,z] ...]\n")
    os.exit(2)
end
local here = arg[0]:match("^(.*[/\\])") or ""
local f = assert(io.open(arg[1], "rb"))
local source = f:read("a")
f:close()
local world = dofile(here .. "world.lua").load(arg[2])
local walker = dofile(here .. "walk.lua")(world)
local M = mod(source, world)
local player = { GetAddress = function() return 1 end }

-- Walking that way: where the next half second gets you on less than a fifth of its way, the
-- mod's own measure of a wall (M.WALL_SPAN, M.WALL_PACE), as the distance of a wall straight
-- ahead; nil: nothing within WALL_LEN.
local FPS = 60
local function walked(b0, d)
    local b = {}
    for k, v in pairs(b0) do b[k] = v end
    b.v = 670
    local on, k = { [0] = 0 }, math.ceil(M.WALL_SPAN / 670 * FPS)
    for i = 1, 6 * FPS do
        walker.step(b, d.dx, d.dy, 1 / FPS)
        on[i] = (b.x - b0.x) * d.dx + (b.y - b0.y) * d.dy
        if i >= k then
            local j = i - k
            if on[i] - on[j] < M.WALL_PACE * M.WALL_SPAN then
                -- (it stands where you get slow)
                while j < i and on[j + 1] - on[j] > M.WALL_PACE * 670 / FPS do j = j + 1 end
                local at = on[j] + M.BODY.r
                return at < WALL_LEN and at or nil
            end
            if on[j] + M.BODY.r >= WALL_LEN then return nil end
        end
    end
end
local function look(b, d)
    local ray = M.wall_at(nil, player, d, b.x, b.y, b.z, WALL_LEN)
    M.calls = 0
    local push = M.wall_look(nil, player, d, b.x, b.y, b.z, WALL_LEN)
    return ray, push, walked(b, d), M.calls
end
local function num(v) return v and string.format("%.0f", v) or "-" end
local function spot(s)
    local x, y, z = s:match("^([^,]+),([^,]+),?([^,]*)$")
    return assert(walker.stand(assert(tonumber(x), s), assert(tonumber(y), s), tonumber(z)), "no floor at " .. s)
end

if arg[3] ~= "walk" then
    for i = 3, #arg do
        local b = spot(arg[i])
        print(string.format("(%.0f,%.0f) floor %.0f", b.x, b.y, b.floor or -1))
        for _, d in ipairs(M.DIRS) do
            local ray, push, walk, calls = look(b, d)
            print(string.format("  %-5s  ray %-4s  body %-4s  walking %-4s  (%d calls)", d.name, num(ray), num(push), num(walk), calls))
        end
    end
    return
end

local KINDS = { "right", "both free", "elsewhere", "a wall that is none", "a wall missed" }
local function kind(got, want)
    if not got and not want then return "both free" end
    if not want then return "a wall that is none" end
    if not got then return "a wall missed" end
    return math.abs(got - want) <= 40 and "right" or "elsewhere"
end
math.randomseed(tonumber(arg[5]))
local show = tonumber(os.getenv("SHOW") or 10)
local n, calls, most, tally = 0, 0, 0, { ray = {}, body = {} }
for i = 1, tonumber(arg[4]) do
    local b = spot(arg[6 + (i - 1) % (#arg - 5)])
    for _ = 1, math.random(1, 6) do
        local d = M.DIRS[math.random(4)]
        for _ = 1, math.random(5, 45) do walker.step(b, d.dx, d.dy, 1 / 30) end
    end
    for _, d in ipairs(M.DIRS) do
        local ray, push, walk, c = look(b, d)
        n, calls, most = n + 1, calls + c, math.max(most, c)
        local kr, kb = kind(ray, walk), kind(push, walk)
        tally.ray[kr] = (tally.ray[kr] or 0) + 1
        tally.body[kb] = (tally.body[kb] or 0) + 1
        if show > 0 and kb ~= "right" and kb ~= "both free" then
            show = show - 1
            print(string.format("  %s: at %.1f,%.1f,%.0f %s: body %s, walking %s, ray %s", kb, b.x, b.y, b.z - 20, d.name,
                num(push), num(walk), num(ray)))
        end
    end
end
print(string.format("%d sides, %.1f calls a side, at most %d", n, calls / n, most))
for _, who in ipairs({ "ray", "body" }) do
    local out = {}
    for _, k in ipairs(KINDS) do out[#out + 1] = string.format("%s %d", k, tally[who][k] or 0) end
    print(string.format("  %-4s %s", who, table.concat(out, ", ")))
end
