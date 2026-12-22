-- The radar's echo ring and room model (main.lua, "The room and the walls") on a level's
-- real collision, without the game: what the mod measures at a spot -- the ring's walls,
-- the room's shape, its reverb -- for tuning by numbers. Written 2026-11-29 for the
-- cathedral of Heiligenbrueck (T_River_L_C), which rang 1.5 s, measured as a corridor
-- between its pews. See docs/router-sim.md.
--
-- Usage: lua ring.lua <main.lua> <world.lua> <context> x,y[,z] [x,y[,z] ...]
--   context: out (a town, a field), house, cave (the game's reverb flag), hall (a level of
--   M.ROOM_HALLS; RING_LEVEL names it, default T_River_L_C). The floor under x,y is found by
--   a ray down (from z, where floors lie above each other); you stand 82 over it, as the
--   capsule's center does.
--        lua ring.lua <main.lua> <world.lua> <context> walk <spots> <seed> x,y[,z] [x,y[,z] ...]
--   the same at <spots> places walked to at random from the given ones (walk.lua), as one
--   summary: what the ring's rays meet there, and the room's numbers from low to high.
-- As a module: dofile("ring.lua")(main.lua's text, world) -> M, main.lua's rooms and walls on
--   that world, and M.ring_at(x, y, floor, context), the ring there until it is settled.
-- Environment: RING_MAT=stone|wall|wood|light (the walls' material: without it what the world
--   file's names say, as in the game; "wall" in a file written before 2026-12-22, without
--   them), RING_FLOOR (the floor's footstep material: without it the one under the spot, or
--   stone in such a file), RING_HIGHPER=0 (without the high ring), RING_SPACE=1 (also the
--   spaces beside the spot: main.lua's M.space_scan, each with its mouth and its sound, and
--   the traces the scan took; RING_SPACE=2 also the fronts it swept and every ray of each
--   space's own ring).
-- Per spot: the ring's free distances on channel 0, its bounds (in enclosed contexts what
-- stops the player, the invisible walls too, and the house box), the room's shape (with the
-- high ring), the room's numbers.
local function mod(source, world)
    local block = assert(source:match("(%-%- ===== The room and the walls.-)\n%-%- ===== Pillar B v1"),
        "main.lua changed: no room/walls block")
    local function lb(sx, sy, sz, ex, ey, ez, ch) return world.line_blocked(nil, nil, sx, sy, sz, ex, ey, ez, ch) end
    local shim = {
        Trace = function(_, sx, sy, sz, ex, ey, ez, ch)
            local ok, hit, oh = lb(sx, sy, sz, ex, ey, ez, ch == -1 and "pawn" or 0)
            return ok, hit, oh and oh.Distance or 0
        end,
        TraceHit = function(_, sx, sy, sz, ex, ey, ez, _, bounds)
            local ok, hit, oh = lb(sx, sy, sz, ex, ey, ez, 0)
            local n, w = oh and oh.Normal, oh and oh.Who or {}
            local function name(k) if w[k] and w[k] ~= "" then return w[k], 0 end end   -- (a name stands for its FName)
            local mc, mn = name(1)
            local ac, an = name(2)
            local pc, pn = name(3)
            if not bounds then w = {} end
            return ok, hit, oh and oh.Distance or 0, mc, mn, ac, an, n and n.X, n and n.Y, n and n.Z, pc, pn, w[4], w[5], w[6], w[7]
        end,
        AudioSetEcho = function() end, AudioSetRoomWalls = function() end, AudioSetOcclusion = function() end,
        ObjArraySetup = function() return 1, true, true end, Peek = function() return nil end,
    }
    -- the shim's network energy (src/Reverb.h's table x REV_CAL^2): the level by the critical distance
    do
        local RT, SZ = { 0.3, 0.6, 1.0, 2.0, 4.0, 8.0 }, { 0.2, 0.4, 0.8, 1.6 }
        local TAB = { { 4.155, 6.318, 8.736, 13.586, 20.988, 32.080 }, { 2.965, 4.207, 5.691, 8.809, 13.744, 21.331 },
                      { 2.156, 2.744, 3.534, 5.309, 8.266, 12.966 }, { 1.924, 2.151, 2.537, 3.534, 5.338, 8.335 } }
        local function locate(xs, x)
            if x <= xs[1] then return 1, 0 end
            if x >= xs[#xs] then return #xs - 1, 1 end
            local i = 1
            while i < #xs - 1 and x > xs[i + 1] do i = i + 1 end
            return i, (math.log(x) - math.log(xs[i])) / (math.log(xs[i + 1]) - math.log(xs[i]))
        end
        shim.AudioRoomEnergy = function(rt, size)
            local ir, tr = locate(RT, rt)
            local is, ts = locate(SZ, size)
            local function at(a, b) return math.log(TAB[a][b]) end
            local x = at(is, ir) + (at(is, ir + 1) - at(is, ir)) * tr
            local y = at(is + 1, ir) + (at(is + 1, ir + 1) - at(is + 1, ir)) * tr
            return 0.4891 * 0.4891 * math.exp(x + (y - x) * ts)
        end
    end
    local env = setmetatable({ shim = shim, log = function() end, speak = function() end, tr = function(s) return s end,
        N_ = function(s) return s end, read_actor_pos = function(o) return o.x, o.y, o.z end,
        RegisterKeyBind = function() return true end, Key = { R = 1, T = 2 }, ModifierKey = { SHIFT = 1 },
        StaticFindObject = function() return { GetAddress = function() return 1 end } end }, { __index = _G })
    local M = { level_id = function() return 1 end, area_said = "x", find_all = function() return {} end,
        house_is_zone = function() return false end, house_entered = function() return false end,
        dt_addr = function() return 1 end, fname_of = function() return 1, 0 end, fname_str = function(c) return c end,
        mod_dir_abs = function() return (os.getenv("TEMP") or ".") .. "/" end, tr_native = true, tr_addr = 7 }
    env.M = M
    assert(load(block, "=room", "t", env))()
    local mat = os.getenv("RING_MAT")
    if mat then M.occ_material = function() return mat end end
    if os.getenv("RING_HIGHPER") then M.ECHO_HIGH_PER = tonumber(os.getenv("RING_HIGHPER")) end
    local floor_mat = os.getenv("RING_FLOOR")
    if floor_mat then M.floor_step, M.floor_sample = function() end, function() end end
    local level = os.getenv("RING_LEVEL") or "T_River_L_C"
    local p = { GetAddress = function() return 7 end }
    -- (the level's trees, from the world's file: the game's are read from its memory)
    local trees = {}
    for _, t in ipairs(M.tree_kind and world.solids.trees or {}) do
        local kind = M.tree_kind(world.solids.names[t[4]][1])
        if kind and t[6] >= M.TREE_MIN_H then
            trees[#trees + 1] = { x = t[1], y = t[2], z = t[3], top = t[3] + t[6], w = t[5], kind = kind }
        end
    end
    M.trees_read = function() return trees end
    -- (and its buildings)
    local houses = {}
    for _, h in ipairs(world.solids.houses or {}) do
        houses[#houses + 1] = { x = h[1], y = h[2], z0 = h[3], z1 = h[4], ux = h[5], uy = h[6], hx = h[7], hy = h[8],
            mc = world.solids.names[h[9]][1], mn = 0 }
    end
    M.houses_read = function() return houses end
    M.ring_at = function(x, y, floor, ctx)
        M.env.inhouse = (ctx == "house")
        M.env.lv = { id = 1, kind = 0, area = 5, reverb = (ctx == "cave"), name = (ctx == "hall") and level or "x" }
        M.echo.floor, M.echo.floor_d = floor_mat or not world.solids.names and "stone" or nil, 82
        M.room_now, M.echo.high_key = nil, nil   -- (a new spot: the high ring anew too)
        for k = 1, 30 do M.echo.t = -1; M.echo_step(100 + k, p, x, y, floor + 82) end   -- (smoothed in)
        return M.echo, M.room_now
    end
    return M
end

if not (arg and arg[0] and arg[0]:match("ring%.lua$")) then return mod end

if #arg < 4 or (arg[4] == "walk" and #arg < 7) then
    io.stderr:write("usage: lua ring.lua <main.lua> <world.lua> <out|house|cave|hall> [walk <spots> <seed>] x,y[,z] [x,y[,z] ...]\n")
    os.exit(2)
end
local here = arg[0]:match("^(.*[/\\])") or ""
local ctx = arg[3]
local f = assert(io.open(arg[1], "rb"))
local source = f:read("a")
f:close()
local world = dofile(here .. "world.lua").load(arg[2])
local M = mod(source, world)
local function spot(s)
    local x, y, z = s:match("^([^,]+),([^,]+),?([^,]*)$")
    return assert(tonumber(x), s), assert(tonumber(y), s), tonumber(z)
end

if arg[4] == "walk" then
    local walker = dofile(here .. "walk.lua")(world)
    local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
    math.randomseed(tonumber(arg[6]))
    local by, rays, stats = {}, 0, {}
    local function note(k, v) if v then stats[k] = stats[k] or {}; stats[k][#stats[k] + 1] = v end end
    for i = 1, tonumber(arg[5]) do
        local x, y, z = spot(arg[7 + (i - 1) % (#arg - 6)])
        local b = assert(walker.stand(x, y, z), "no floor at " .. arg[7 + (i - 1) % (#arg - 6)])
        for _ = 1, math.random(1, 8) do
            local d = DIRS[math.random(4)]
            for _ = 1, math.random(5, 60) do walker.step(b, d[1], d[2], 1 / 30) end
        end
        local before = world.ntraces
        local E, R = M.ring_at(b.x, b.y, b.z - 82, ctx)
        for k = 1, #E.dirs do
            local m = E.free[k] < M.ECHO_RANGE and (E.hitmat[k] or "?") or "nothing"
            by[m], rays = (by[m] or 0) + 1, rays + 1
            if m ~= "nothing" then note("to a wall (m)", E.free[k] / 100) end
        end
        if R then
            note("decay lows (s)", R.rtL); note("decay mids (s)", R.rtM); note("decay highs (s)", R.rtH)
            note("critical distance (m)", R.rc); note("level (wet)", R.wet); note("closed", R.closed_eff)
            note("the wood's share", R.wood or 0); note("traces a ring", (world.ntraces - before) / 30)
        end
    end
    local out = {}
    for m, n in pairs(by) do out[#out + 1] = { m, n } end
    table.sort(out, function(p, q) return p[2] > q[2] end)
    for k, v in ipairs(out) do out[k] = string.format("%s %.1f%%", v[1], 100 * v[2] / rays) end
    print(string.format("%s spots, the ring's rays: %s", arg[5], table.concat(out, ", ")))
    for _, k in ipairs({ "to a wall (m)", "closed", "the wood's share", "decay lows (s)", "decay mids (s)", "decay highs (s)",
        "critical distance (m)", "level (wet)", "traces a ring" }) do
        local t = stats[k] or {}
        table.sort(t)
        local function at(q) return t[math.max(1, math.ceil(q * #t))] or 0 end
        print(string.format("  %-22s %6.2f %6.2f %6.2f %6.2f %6.2f   (from low to high: 5, 25, 50, 75, 95 %%)", k, at(0.05), at(0.25), at(0.5), at(0.75), at(0.95)))
    end
    return
end

local function row(t) local o = {} for j = 1, 16 do o[j] = string.format("%.0f", t[j] or -1) end return table.concat(o, " ") end
for i = 4, #arg do
    local x, y, z = spot(arg[i])
    z = z or 5000
    local _, hit, oh = world.line_blocked(nil, nil, x, y, z, x, y, -5000, 0)
    local floor = hit and (z - oh.Distance) or 0
    local E, R = M.ring_at(x, y, floor, ctx)
    print(string.format("at (%d,%d) floor %.0f:", x, y, floor))
    print("  free   " .. row(E.free))
    print("  bounds " .. row(E.bound))
    print("  shape  " .. row(E.shape or {}))
    print(string.format("  room %s: %.0f m2, %.1f m wide%s -> %.2f/%.2f/%.2f s, pre %.0f ms, size %.2f, wet %.2f, critical distance %.1f m%s%s",
        R.ctx, R.area or 0, R.width or 0, R.H and string.format(", %.1f m high", R.H) or "",
        R.rtL, R.rtM, R.rtH, R.pre, R.size, R.wet, R.rc or -1,
        E.flutter and string.format(", flutter %.1f m across", E.flutter.W / 100) or "",
        E.wood and string.format(", %.0f%% from the wood (%d trees within 20 m, one every %.0f m)", 100 * (R.wood or 0), E.wood.n, E.wood.l) or ""))
    if os.getenv("RING_SPACE") then
        local measure, fronts, th = M.space_measure, M.space_fronts, M.trace_hit
        local sweep, probe = M.space_sweep, M.space_probe
        local traces = 0
        M.trace_hit = function(...) traces = traces + 1; return th(...) end
        if os.getenv("RING_SPACE") == "2" then
            -- (the fronts the fan found, each swept for openings)
            M.space_fronts = function(...)
                local out = fronts(...)
                for k, f in ipairs(out) do
                    print(string.format("    front %d: %.1f m from you, facing (%.2f,%.2f), %d rays", k, f.d / 100, f.nx, f.ny, f.n))
                end
                return out
            end
            -- (each front's points along it: o on it, - into a gap, x something before it)
            M.space_sweep = function(px, py, z, fr, trace)
                local marks = {}
                M.space_probe = function(...)
                    local c = probe(...)
                    marks[#marks + 1] = c == "on" and "o" or (c == "gap" and "-" or "x")
                    return c
                end
                local K = math.floor(math.sqrt(math.max(0, M.SPACE_FLANK ^ 2 - fr.d ^ 2)) / M.SPACE_STEP)
                local out, fx, fy, tx, ty = sweep(px, py, z, fr, trace)
                M.space_probe = probe
                print(string.format("    swept %.1f m off, facing (%.2f,%.2f), along (%.2f,%.2f) from %.1f to %.1f m: %s -> %d",
                    fr.d / 100, fr.nx, fr.ny, tx, ty, -K * M.SPACE_STEP / 100, K * M.SPACE_STEP / 100,
                    table.concat(marks, "", 1, math.min(#marks, 2 * K + 1)), #out))
                return out, fx, fy, tx, ty
            end
            -- (every ray of a space's own ring: where it ends, its face, out through the mouth)
            M.space_measure = function(qx, qy, z, floor_z, mo, c, fm, trace)
                print(string.format("    measured from (%.0f,%.0f), mouth (%.0f,%.0f)-(%.0f,%.0f):", qx, qy, mo.lx, mo.ly, mo.rx, mo.ry))
                local function t2(sx, sy, sz, ex, ey, ez, b)
                    local r = table.pack(trace(sx, sy, sz, ex, ey, ez, b))
                    local dx, dy = ex - sx, ey - sy
                    local l = math.sqrt(dx * dx + dy * dy)
                    local d = (r[2] and type(r[3]) == "number") and r[3] + 10 or M.SPACE_RANGE
                    local out = M.seg_cross(qx, qy, qx + dx / l * d, qy + dy / l * d, mo.lx, mo.ly, mo.rx, mo.ry)
                    local cs = (type(r[8]) == "number") and math.abs((dx * r[8] + dy * r[9]) / l) or -1
                    print(string.format("      %4.0f deg: %5.0f%s, cos %.2f%s", math.deg(math.atan(dy, dx)) % 360, d,
                        r[2] and "" or " (nothing)", cs, out and ", out through the mouth" or ""))
                    return table.unpack(r, 1, r.n)
                end
                return measure(qx, qy, z, floor_z, mo, c, fm, t2)
            end
        end
        local found = M.space_scan(E, x, y, floor + 82, R.ctx, 4)
        M.space_measure, M.space_fronts, M.trace_hit, M.space_sweep = measure, fronts, th, sweep
        print(string.format("  the spaces' scan: %d traces", traces))
        if #found == 0 then print("  no space beside") end
        for k, s in ipairs(found) do
            print(string.format("  space %d: mouth (%.0f,%.0f) %.1f m wide, %.1f m from you, %.0f m deep -> %.2f s, size %.2f, wet %.2f%s",
                k, s.x, s.y, 2 * s.half / 100, s.dist / 100, s.depth / 100, s.rtM, s.size, s.wet,
                s.flMs > 0 and string.format(", flutter %.1f ms (%.1f m) keeps %.2f", s.flMs, (s.flW or 0) / 100, s.flFb) or ""))
        end
    end
end
