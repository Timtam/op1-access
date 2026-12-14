-- The walker's way through a level's own passages (NV.pass_pair, and NV.via_plan stepped by
-- NV.via_tick as the game runs it, cut from main.lua with the router) on the level's real
-- collision, without the game: which passages a walk from a start to a target goes through,
-- as the game plans it once the direct search failed. See docs/router-sim.md.
--
-- Usage: lua via.lua <main.lua> <world.lua> <exits.lua> <sx> <sy> <sfloor> <tx> <ty> <tfloor> [options]
--   exits.lua: the level's exits, `python scripts/level-dump.py <umap> passages > exits.lua`;
--   a floor as in route.lua (a number, "top" or "under<z>"). Options: chest (the target is
--   a chest: its last leg is traced, NV.goal_leg_ok), notarget (as after the walk's own
--   search failed: the target isn't searched from the start), verbose (the router's log).
-- Exit code 0 = a plan (or the target straight from the start), 1 = none.
local function dirof(p)
  for i = #p, 1, -1 do
    local c = p:sub(i, i)
    if c == "/" or c == string.char(92) then return p:sub(1, i) end
  end
  return ""
end
if #arg < 9 then
  io.stderr:write("usage: lua via.lua <main.lua> <world.lua> <exits.lua> <sx> <sy> <sfloor> <tx> <ty> <tfloor> [chest] [notarget] [verbose]\n")
  os.exit(2)
end
local f = assert(io.open(arg[1], "rb"))
local src = f:read("a")
f:close()
local opt = {}
for i = 10, #arg do opt[arg[i]] = true end

local World = dofile(dirof(arg[0]) .. "world.lua")
local Router = dofile(dirof(arg[0]) .. "router.lua")
local W = World.load(arg[2])
local L = dofile(arg[3])

-- the exits as the game's actors (what NV.exit_point and the routes' exit boxes read)
local actors, exits = {}, {}
for i, e in ipairs(L.exits) do
  local b = e.box
  local a = { x = e.x, y = e.y, name = e.name, GetAddress = function() return 0x1000 + i end,
    GetFName = function() return { ToString = function() return e.name end } end,
    Trigger = { K2_GetComponentLocation = function() return { X = b.cx, Y = b.cy, Z = b.cz } end,
      GetScaledBoxExtent = function() return { X = b.ex, Y = b.ey, Z = b.ez } end,
      GetForwardVector = function() return { X = b.fx, Y = b.fy, Z = 0 } end },
    SpawnPoint = e.spawn and { K2_GetComponentLocation = function()
      return { X = e.spawn.x, Y = e.spawn.y, Z = e.spawn.z } end } or nil }
  actors[#actors + 1] = a
  exits[#exits + 1] = { a = 0x1000 + i, name = e.name, actor = a, nmap = e.mapname, my = e.my, nx = e.nx,
    sx = e.spawn and e.spawn.x, sy = e.spawn and e.spawn.y, sz = e.spawn and e.spawn.z }
end
local NV = Router.new(src, W, { exits = actors, log = function(s) if opt.verbose then print(s) end end })
NV.walls = { key = nil, list = {} }

-- the passages: paired as the game pairs them, each with its goal (NV.exit_point) and its
-- arrival on the floor under the partner's SpawnPoint, at the capsule's height
local ps = NV.pass_pair(exits, L.level)
for _, P in ipairs(ps) do
  local e = NV.exit_point(P.actor, P.actor.x, P.actor.y)
  if e then P.x, P.y, P.z = e.x, e.y, e.z else P.x, P.y, P.z = P.actor.x, P.actor.y, 0 end
  local a = P.arr
  local fl = W.floor(a.x, a.y, a.z + 50)
  if fl and fl < a.z - 400 then fl = nil end
  a.z = (fl or (a.z - 50)) + 82
  print(string.format("passage %s -> %s: goal (%.0f,%.0f,%.0f), puts you at (%.0f,%.0f) floor %s", P.name,
    tostring(P.toname), P.x, P.y, P.z or 0, a.x, a.y, fl and string.format("%.0f", fl) or "none"))
end

local sx, sy, tx, ty = tonumber(arg[4]), tonumber(arg[5]), tonumber(arg[7]), tonumber(arg[8])
local sz, tz = Router.floor_of(W, sx, sy, arg[6]), Router.floor_of(W, tx, ty, arg[9])
assert(sz and tz, "no floor at the start or the goal")
local start = { x = sx, y = sy, z = sz + 82, notarget = opt.notarget or nil }
local tgt = { x = tx, y = ty, z = tz, legchk = opt.chest or nil }

-- the plan as the game runs it: NV.via_tick, a slice a tick (40 ms), each search heard
local c0, t0 = os.clock(), W.ntraces
local log, tr0, ticks = {}, W.ntraces, 0
local J = { P = NV.via_plan(start, tgt, ps), on_search = function(S, ok)
  log[#log + 1] = string.format("  from (%.0f,%.0f) to (%.0f,%.0f,%.0f): %s, %d cells, %d traces", S.s.x, S.s.y, S.gx,
    S.gy, S.gz, ok and "found" or "no way", S.R and S.R.pops or 0, W.ntraces - tr0)
  tr0 = W.ntraces
end }
repeat ticks = ticks + 1 until NV.via_tick(J, os.clock() + 0.040)
local path, n, why = J.P.path, J.P.n, J.P.why
print(table.concat(log, "\n"))
local names = {}
for i, P in ipairs(path or {}) do names[i] = P.name end
print(string.format("(%.0f,%.0f) floor %.0f -> (%.0f,%.0f) floor %.0f: %s; %d searches, %d traces, %d ticks, %.1fs",
  sx, sy, sz, tx, ty, tz, path and (#path > 0 and ("through " .. table.concat(names, ", ")) or "straight there")
  or ("no plan" .. (why and (" (" .. why .. ")") or "")), n or 0, W.ntraces - t0, ticks, os.clock() - c0))
os.exit(path and 0 or 1)
