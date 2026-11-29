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
--   material, default stone), RING_HIGHPER=0 (without the high ring).
-- Per spot: the ring's free distances on channel 0, its bounds (channel 1 and the house box
-- in enclosed contexts), the room's shape (with the high ring), the room's numbers.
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
        local ok, hit, oh = lb(sx, sy, sz, ex, ey, ez, ch == 1 and "pawn" or 0)
        return ok, hit, oh and oh.Distance or 0
    end,
    TraceHit = function(_, sx, sy, sz, ex, ey, ez)
        local ok, hit, oh = lb(sx, sy, sz, ex, ey, ez, 0)
        return ok, hit, oh and oh.Distance or 0
    end,
    AudioSetEcho = function() end, AudioSetRoomWalls = function() end, AudioSetOcclusion = function() end,
    ObjArraySetup = function() return 1, true end, Peek = function() return nil end,
}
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
    print(string.format("  room %s: %.0f m2, %.1f m wide%s -> %.2f/%.2f/%.2f s, pre %.0f ms, size %.2f, wet %.2f",
        R.ctx, R.area or 0, R.width or 0, R.H and string.format(", %.1f m high", R.H) or "",
        R.rtL, R.rtM, R.rtH, R.pre, R.size, R.wet))
end
