-- The radar's echo ring and room model (main.lua, "The room and the walls") on a level's
-- real collision, without the game: what the mod measures at a spot -- the ring's walls,
-- the room's shape, its reverb -- for tuning by numbers. Written 2026-11-29 for the
-- cathedral of Heiligenbrueck (T_River_L_C), which rang 1.5 s, measured as a corridor
-- between its pews. See docs/router-sim.md.
--
-- Usage: lua ring.lua <main.lua> <world.lua> <context> x,y [x,y ...]
--   context: out (a town, a field), house, cave (the game's reverb flag), hall (a level of
--   M.ROOM_HALLS; RING_LEVEL names it, default T_River_L_C). The floor under x,y is found by
--   a ray down; you stand 82 over it, as the capsule's center does.
-- Environment: RING_MAT=stone|wall|wood|light (the walls' material: the world files carry
--   no mesh names, so every hit is "wall" without it), RING_FLOOR (the floor's footstep
--   material, default stone), RING_HIGHPER=0 (without the high ring), RING_SPACE=1 (also the
--   spaces beside the spot: main.lua's M.space_scan, each with its mouth and its sound, and
--   the traces the scan took; RING_SPACE=2 also the fronts it swept and every ray of each
--   space's own ring).
-- Per spot: the ring's free distances on channel 0, its bounds (in enclosed contexts what
-- stops the player, the invisible walls too, and the house box), the room's shape (with the
-- high ring), the room's numbers.
local function dirof(p)
    for i = #p, 1, -1 do
        local c = p:sub(i, i)
        if c == "/" or c == string.char(92) then return p:sub(1, i) end
    end
    return ""
end
if #arg < 4 then
    io.stderr:write("usage: lua ring.lua <main.lua> <world.lua> <out|house|cave|hall> x,y [x,y ...]\n")
    os.exit(2)
end
local main_path, world_path, ctx = arg[1], arg[2], arg[3]
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local block = assert(source:match("(%-%- ===== The room and the walls.-)\n%-%- ===== Pillar B v1"),
    "main.lua changed: no room/walls block")
local World = dofile(dirof(arg[0]) .. "world.lua")
local world = World.load(world_path)
local function lb(sx, sy, sz, ex, ey, ez, ch) return world.line_blocked(nil, nil, sx, sy, sz, ex, ey, ez, ch) end
local shim = {
    Trace = function(_, sx, sy, sz, ex, ey, ez, ch)
        local ok, hit, oh = lb(sx, sy, sz, ex, ey, ez, ch == -1 and "pawn" or 0)
        return ok, hit, oh and oh.Distance or 0
    end,
    TraceHit = function(_, sx, sy, sz, ex, ey, ez)
        local ok, hit, oh = lb(sx, sy, sz, ex, ey, ez, 0)
        local n = oh and oh.Normal
        return ok, hit, oh and oh.Distance or 0, nil, nil, nil, nil, n and n.X, n and n.Y, n and n.Z
    end,
    AudioSetEcho = function() end, AudioSetRoomWalls = function() end, AudioSetOcclusion = function() end,
    ObjArraySetup = function() return 1, true end, Peek = function() return nil end,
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
    dt_addr = function() return 1 end, fname_of = function() return 1, 0 end, fname_str = function() return "?" end,
    mod_dir_abs = function() return (os.getenv("TEMP") or ".") .. "/" end, tr_native = true, tr_addr = 7 }
env.M = M
assert(load(block, "=room", "t", env))()
local mat = os.getenv("RING_MAT")
if mat then M.occ_material = function() return mat end end
if os.getenv("RING_HIGHPER") then M.ECHO_HIGH_PER = tonumber(os.getenv("RING_HIGHPER")) end
local level = os.getenv("RING_LEVEL") or "T_River_L_C"
local p = { GetAddress = function() return 7 end }
local function row(t) local o = {} for j = 1, 16 do o[j] = string.format("%.0f", t[j] or -1) end return table.concat(o, " ") end
for i = 4, #arg do
    local x, y = arg[i]:match("(-?%d+),(-?%d+)")
    x, y = tonumber(x), tonumber(y)
    local _, hit, oh = lb(x, y, 5000, x, y, -5000, 0)
    local floor = hit and (5000 - oh.Distance) or 0
    M.env.inhouse = (ctx == "house")
    M.env.lv = { id = 1, kind = 0, area = 5, reverb = (ctx == "cave"), name = (ctx == "hall") and level or "x" }
    M.echo.floor, M.echo.floor_d = os.getenv("RING_FLOOR") or "stone", 82
    M.room_now, M.echo.high_key = nil, nil   -- (a new spot: the high ring anew too)
    for k = 1, 30 do M.echo.t = -1; M.echo_step(100 + k, p, x, y, floor + 82) end   -- (smoothed in)
    local E, R = M.echo, M.room_now
    print(string.format("at (%d,%d) floor %.0f:", x, y, floor))
    print("  free   " .. row(E.free))
    print("  bounds " .. row(E.bound))
    print("  shape  " .. row(E.shape or {}))
    print(string.format("  room %s: %.0f m2, %.1f m wide%s -> %.2f/%.2f/%.2f s, pre %.0f ms, size %.2f, wet %.2f, critical distance %.1f m%s",
        R.ctx, R.area or 0, R.width or 0, R.H and string.format(", %.1f m high", R.H) or "",
        R.rtL, R.rtM, R.rtH, R.pre, R.size, R.wet, R.rc or -1,
        E.flutter and string.format(", flutter %.1f m across", E.flutter.W / 100) or ""))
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
