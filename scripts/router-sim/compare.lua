-- Two versions of the router on the same random searches of one level: does a change to
-- the router lose (or win) any routes? See docs/router-sim.md.
--
-- Usage: lua compare.lua <old main.lua> <new main.lua> <world.lua> [n] [seed] [maxd] [at=x,y[,floor]]
--                        [door=cx,cy,nx,ny,cz[,open]]
--   n searches (default 40), at most maxd apart (default 2500), from random seed `seed`
--   (default 1). The spots: once the old router has found a route, its points are known
--   places to stand, and the next searches start there (and end there half the time);
--   until then random spots on the highest floor with room for the capsule (its profile
--   clear from 2 to 150 over the floor) -- roofs too. at= gives a first known spot (a
--   position from a session log). door= a house door both may plan through, as route.lua's
--   (repeatable; level-dump.py ... doors lists a level's).
-- Prints each search where the two differ (found / not, or a route over 1.3 times as long)
-- with its route.lua line, then the totals.
local function dirof(p)
  for i = #p, 1, -1 do
    local c = p:sub(i, i)
    if c == "/" or c == string.char(92) then return p:sub(1, i) end
  end
  return ""
end
if #arg < 3 then
  io.stderr:write("usage: lua compare.lua <old main.lua> <new main.lua> <world.lua> [n] [seed] [maxd] [at=x,y[,floor]] [door=cx,cy,nx,ny,cz[,open]]\n")
  os.exit(2)
end
local function slurp(p)
  local f = assert(io.open(p, "rb"))
  local s = f:read("a")
  f:close()
  return s
end
local World = dofile(dirof(arg[0]) .. "world.lua")
local Router = dofile(dirof(arg[0]) .. "router.lua")
local W = World.load(arg[3])
local DOORS = {}
for i = 4, #arg do
  local spec = arg[i]:match("^door=(.+)$")
  if spec then DOORS[#DOORS + 1] = Router.door(spec) end
end
local OLD, NEW = Router.new(slurp(arg[1]), W, { doors = DOORS }), Router.new(slurp(arg[2]), W, { doors = DOORS })
local n, seed, maxd = tonumber(arg[4]) or 40, tonumber(arg[5]) or 1, tonumber(arg[6]) or 2500
math.randomseed(seed)
local pool = {}   -- known places to stand: the points of the routes found so far
for i = 4, #arg do
  local at = arg[i]:match("^at=(.+)$")
  if at then
    local v = {}
    for num in at:gmatch("[^,]+") do v[#v + 1] = tonumber(num) end
    pool[#pool + 1] = { x = v[1], y = v[2], z = v[3] or W.floor(v[1], v[2], 100000) }
  end
end

local b = W.bounds
local function spot(cx, cy, r)
  for _ = 1, 400 do
    local x, y
    if cx then
      local a, d = math.random() * 2 * math.pi, 300 + math.random() * (r - 300)
      x, y = math.floor(cx + math.cos(a) * d), math.floor(cy + math.sin(a) * d)
    else
      x, y = math.floor(b[1] + math.random() * (b[3] - b[1])), math.floor(b[2] + math.random() * (b[4] - b[2]))
    end
    local z = W.floor(x, y, 100000)
    if z then
      local _, hit = W.line_blocked(nil, nil, x, y, z + 60, x, y, z + 150, "pawn")
      local _, hit0 = W.line_blocked(nil, nil, x, y, z + 150, x, y, z + 2, "pawn")
      if not hit and not hit0 then return x, y, z end
    end
  end
end

local function run(NV, sx, sy, sz, tx, ty, tz)
  local res, node, R = Router.search(NV, sx, sy, sz, tx, ty, tz)
  if res ~= "found" then return { found = false, pops = R.pops or 0 } end
  local cells, pts = Router.cells(NV, R, node)
  local len, soft, diag = 0, 0, 0
  for i = 2, #pts do
    len = len + math.sqrt((pts[i].x - pts[i - 1].x) ^ 2 + (pts[i].y - pts[i - 1].y) ^ 2)
    if pts[i].w == "soft" or pts[i].w == "wall" then soft = soft + 1 end
    if pts[i].x ~= pts[i - 1].x and pts[i].y ~= pts[i - 1].y then diag = diag + 1 end
  end
  return { found = true, pops = R.pops or 0, len = len, soft = soft, diag = diag, cells = cells, pts = pts }
end

local t = { both = 0, neither = 0, lost = 0, won = 0, longer = 0, shorter = 0,
  len_old = 0, len_new = 0, soft_old = 0, soft_new = 0, diag_old = 0, diag_new = 0 }
local c0 = os.clock()
for i = 1, n do
  local sx, sy, sz, tx, ty, tz
  if #pool > 0 then
    local p = pool[math.random(#pool)]
    sx, sy, sz = p.x, p.y, p.z
    if math.random() < 0.5 then
      for _ = 1, 30 do
        local q = pool[math.random(#pool)]
        local d = math.sqrt((q.x - sx) ^ 2 + (q.y - sy) ^ 2)
        if d > 300 and d <= maxd then tx, ty, tz = q.x, q.y, q.z; break end
      end
    end
    if not tx then tx, ty, tz = spot(sx, sy, maxd) end
  else
    sx, sy, sz = spot()
    if sx then tx, ty, tz = spot(sx, sy, maxd) end
  end
  if sx and tx then
    local o = run(OLD, sx, sy, sz, tx, ty, tz)
    local w = run(NEW, sx, sy, sz, tx, ty, tz)
    local line = string.format("route.lua <main.lua> %s %.0f %.0f %.0f %.0f %.0f %.0f path", arg[3], sx, sy, sz, tx, ty, tz)
    if o.found then   -- (the start node's z is the capsule's height: left out)
      for j = 2, #o.pts do
        local q = o.pts[j]
        pool[#pool + 1] = { x = math.floor(q.x + 0.5), y = math.floor(q.y + 0.5), z = q.z }
      end
    end
    if o.found and w.found then
      t.both = t.both + 1
      t.len_old, t.len_new = t.len_old + o.len, t.len_new + w.len
      t.soft_old, t.soft_new = t.soft_old + o.soft, t.soft_new + w.soft
      t.diag_old, t.diag_new = t.diag_old + o.diag, t.diag_new + w.diag
      if w.len > o.len * 1.3 + 50 then
        t.longer = t.longer + 1
        print(string.format("#%d LONGER %.0f -> %.0f: %s\n  old %s\n  new %s", i, o.len, w.len, line, o.cells, w.cells))
      elseif o.len > w.len * 1.3 + 50 then
        t.shorter = t.shorter + 1
        print(string.format("#%d shorter %.0f -> %.0f: %s", i, o.len, w.len, line))
      end
    elseif o.found then
      t.lost = t.lost + 1
      print(string.format("#%d LOST (old found it, %.0f long; new pops=%d): %s\n  old %s", i, o.len, w.pops, line, o.cells))
    elseif w.found then
      t.won = t.won + 1
      print(string.format("#%d won (old pops=%d; new %.0f long): %s", i, o.pops, w.len, line))
    else
      t.neither = t.neither + 1
    end
  end
end
print(string.format("%d searches in %.1f s: both found %d, neither %d, LOST %d, won %d, longer %d, shorter %d",
  t.both + t.neither + t.lost + t.won, os.clock() - c0, t.both, t.neither, t.lost, t.won, t.longer, t.shorter))
if t.both > 0 then
  print(string.format("routes both found: length %.0f -> %.0f, soft steps %d -> %d, diagonals %d -> %d",
    t.len_old, t.len_new, t.soft_old, t.soft_new, t.diag_old, t.diag_new))
end
os.exit(t.lost == 0 and 0 or 1)
