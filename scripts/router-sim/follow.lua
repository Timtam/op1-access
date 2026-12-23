-- Does the walk get through where the search says there is a way? A found route walked on a
-- level's real collision, without the game: its points as nav_route_finish hands them on,
-- steered as nav_drive does (the 8 directions of the arrow keys, aiming 70 ahead along the
-- leg, waypoints nudged off walls), the body as in walk.lua (the engine's walking in short).
-- See docs/router-sim.md.
--
-- Usage: lua follow.lua <main.lua> <world.lua> <sx> <sy> <sfloor> <tx> <ty> <tfloor> [chest=x,y,z[,yaw]]
--          one search and its walk, where the body is twice a second
--        lua follow.lua <old main.lua> <new main.lua> <world.lua> <n> <seed> <maxd> at=x,y[,floor] ... [tight] [time=60]
--          n random searches at most maxd apart from known places (at=, then the points of
--          the routes found), each with both versions: how many are found and how many of
--          those walks get there; prints the walks only one version finishes. tight: each
--          starts in a narrow place, less than 110 between two walls; time: no new search
--          after so many seconds
-- As a module (tests/lua/router_test.lua): dofile("follow.lua") -> F
--   F.points(NV, R, node) -> the walk's points
--   F.walk(W, NV, pts, secs, each) -> "there", "stuck" or "nostand" (no room for the body at its
--     start), x, y, seconds, the point it was on its way to, the body. each(t, x, y, body): every
--     step; body.kx, body.ky: the keys held. pts may hold: floor = the one it begins on, or
--     body = the body as it stands; arrived(body) = is it there? (else: at the last point)
local function dirof(p) return p:match("^(.*[/\\])") or "" end
local F = {}

-- the points of nav_route_finish: from where you stand over a shifted start, the side steps
-- (pre) and the cells to the target, straight runs merged, none within 110 of the target
function F.points(NV, R, node)
  local chain, n = {}, node
  while n and n.k ~= R.startk do chain[#chain + 1] = n; n = R.came[n.k] end
  local raw = { { x = R.px, y = R.py } }
  if R.shifted then raw = { { x = R.shifted.x, y = R.shifted.y }, { x = R.px, y = R.py, z = R.pz } } end
  if R.trailpre then   -- (from your trail: first back along it)
    local pre = {}
    for _, q in ipairs(R.trailpre) do pre[#pre + 1] = { x = q.x, y = q.y, z = q.z } end
    for i = 2, #raw do pre[#pre + 1] = raw[i] end
    raw = pre
  end
  for i = #chain, 1, -1 do
    local c = chain[i]
    if c.pre then raw[#raw + 1] = { x = c.pre.x, y = c.pre.y, z = c.pre.z, close = NV.STRAIGHT ~= nil } end   -- (a main.lua since 2026-12-23)
    raw[#raw + 1] = { x = R.px + c.x * NV.STEP + (c.ox or 0), y = R.py + c.y * NV.STEP + (c.oy or 0), z = c.z }
  end
  raw[#raw + 1] = R.opens or { x = R.ox, y = R.oy }   -- (a chest: where it opens, NV.chest_cell)
  while #raw > 2 and not R.opens do
    local q = raw[#raw - 1]
    if math.sqrt((q.x - R.ox) ^ 2 + (q.y - R.oy) ^ 2) < 110 and (not q.z or math.abs(q.z - R.oz) < 150) then
      table.remove(raw, #raw - 1)
    else
      break
    end
  end
  local pts = { raw[1] }
  for i = 2, #raw - 1 do
    local a, b, c = pts[#pts], raw[i], raw[i + 1]
    local x1, y1, x2, y2 = b.x - a.x, b.y - a.y, c.x - b.x, c.y - b.y
    if x1 * y2 - y1 * x2 ~= 0 or x1 * x2 + y1 * y2 < 0 then pts[#pts + 1] = b end
  end
  pts[#pts + 1] = raw[#raw]
  for i = 2, #pts - 1 do   -- (nav_walk_begin_path: closer to a point before a real turn)
    local ax, ay = pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y
    local bx, by = pts[i + 1].x - pts[i].x, pts[i + 1].y - pts[i].y
    local la, lb = math.sqrt(ax * ax + ay * ay), math.sqrt(bx * bx + by * by)
    pts[i].reach = (la > 1 and lb > 1 and (ax * bx + ay * by) / (la * lb) < 0.85) and (pts[i].close and 12 or 22) or 40
  end
  return pts
end

-- the body's walking in that world
function F.legs(W)
  W.follower = W.follower or dofile(F.dir .. "walk.lua")(W)
  return W.follower
end
-- the body standing at (x, y) near floor z (on an edge it rests higher than the middle's floor)
function F.stand(W, x, y, z) return F.legs(W).stand(x, y, z + 60) end

function F.walk(W, NV, pts, secs, each)
  local floor0 = pts.floor or W.floor(pts[1].x, pts[1].y, (pts[2].z or 0) + 300)
  local b = pts.body or F.stand(W, pts[1].x, pts[1].y, floor0 or 0)
  if not b then return "nostand", pts[1].x, pts[1].y, 0 end
  local goal, i, wb = pts[#pts], 2, nil
  local px, py, pt = b.x, b.y, 0        -- (the last 40 of the way: the stuck check)
  local dt, t = 1 / 60, 0
  while t < (secs or 60) do
    t = t + dt
    if pts.arrived then
      if pts.arrived(b) then return "there", b.x, b.y, t, i, b end
    elseif math.sqrt((b.x - goal.x) ^ 2 + (b.y - goal.y) ^ 2) < (goal.tight and 35 or 110) then
      return "there", b.x, b.y, t, i, b
    end
    local wp = pts[i]
    while wp do
      local d = math.sqrt((wp.x - b.x) ^ 2 + (wp.y - b.y) ^ 2)
      if d >= ((i == #pts) and (wp.tight and 35 or 110) or wp.reach or 40) and not (i < #pts and d < 60 and wb and wb.i == i
          and (b.x - wp.x) * (wp.x - wb.ax) + (b.y - wp.y) * (wp.y - wb.ay) > 0) then break end
      i = i + 1
      wp = pts[i]
    end
    if not wp then return "there", b.x, b.y, t, i, b end
    local d = math.sqrt((wp.x - b.x) ^ 2 + (wp.y - b.y) ^ 2)
    if not wb or wb.i ~= i then
      if i < #pts and not wp.nudged then NV.nudge_wp(wp, b.x, b.y, b.z, pts[i + 1]); d = math.sqrt((wp.x - b.x) ^ 2 + (wp.y - b.y) ^ 2) end
      wb = { i = i, d = d, t = t, ax = b.x, ay = b.y }
    elseif d < wb.d - 3 then
      wb.d, wb.t = d, t
    elseif i < #pts and d < 75 and t - wb.t > 0.35 then
      i, wb = i + 1, nil
      wp = pts[i]
    end
    local dx, dy = wp.x - b.x, wp.y - b.y
    if wb then
      local sx, sy = wp.x - wb.ax, wp.y - wb.ay
      local sl = math.sqrt(sx * sx + sy * sy)
      if sl > 1 then
        local ux, uy = sx / sl, sy / sl
        local on = math.max(0, (b.x - wb.ax) * ux + (b.y - wb.ay) * uy) + 70
        if on < sl then dx, dy = wb.ax + ux * on - b.x, wb.ay + uy * on - b.y end
      end
    end
    local l = math.sqrt(dx * dx + dy * dy)
    if l >= 1 then
      dx, dy = dx / l, dy / l
      local kx, ky = (dx > 0.38 and 1) or (dx < -0.38 and -1) or 0, (dy > 0.38 and 1) or (dy < -0.38 and -1) or 0
      local k = math.sqrt(kx * kx + ky * ky)
      b.kx, b.ky = kx, ky
      F.legs(W).step(b, kx / k, ky / k, dt)
    end
    if each then each(t, b.x, b.y, b) end
    if (b.x - px) ^ 2 + (b.y - py) ^ 2 > 40 * 40 then px, py, pt = b.x, b.y, t end
    if t - pt > 1.2 then return "stuck", b.x, b.y, t, i, b end
  end
  return "stuck", b.x, b.y, t, i, b
end

if not (arg and arg[0] and arg[0]:match("follow%.lua$")) then
  F.dir = dirof((debug.getinfo(1, "S").source or ""):gsub("^@", ""))
  return F
end
F.dir = dirof(arg[0])
local World, Router = dofile(F.dir .. "world.lua"), dofile(F.dir .. "router.lua")
local function slurp(p)
  local f = assert(io.open(p, "rb"))
  local s = f:read("a")
  f:close()
  return s
end
if #arg < 7 then
  io.stderr:write("usage: lua follow.lua <main.lua> <world.lua> <sx> <sy> <sfloor> <tx> <ty> <tfloor> [chest=x,y,z[,yaw]]\n"
    .. "       lua follow.lua <old main.lua> <new main.lua> <world.lua> <n> <seed> <maxd> at=x,y[,floor] ... [tight] [time=60]\n")
  os.exit(2)
end

if not arg[2]:match("main[^/\\]*%.lua$") then   -- one search, its walk
  local level = dofile(arg[2])
  for i = 9, #arg do
    local x, y, z, yaw = arg[i]:match("^chest=([^,]+),([^,]+),([^,]+),?(.*)$")
    if x then level[#level + 1] = Router.chest(tonumber(x), tonumber(y), tonumber(z), tonumber(yaw)) end
  end
  local W = World.load(level)
  local NV = Router.new(slurp(arg[1]), W)
  local sx, sy, tx, ty = tonumber(arg[3]), tonumber(arg[4]), tonumber(arg[6]), tonumber(arg[7])
  local sz, tz = Router.floor_of(W, sx, sy, arg[5]), Router.floor_of(W, tx, ty, arg[8])
  local res, node, R = Router.search(NV, sx, sy, sz, tx, ty, tz)
  if res ~= "found" then print("NOT reachable"); os.exit(1) end
  local pts = F.points(NV, R, node)
  pts.floor = sz
  for _, q in ipairs(pts) do io.write(string.format("(%.0f,%.0f) ", q.x, q.y)) end
  print()
  local last = 0
  local how, x, y, t = F.walk(W, NV, pts, 120, function(now, bx, by, b)
    if now - last >= 0.5 then
      last = now
      print(string.format("%5.1f s (%.0f,%.0f) floor %.0f%s", now, bx, by, b.floor or -1, b.slid and ", along a wall" or ""))
    end
  end)
  print(string.format("%s at (%.0f,%.0f) after %.1f s", how, x, y, t))
  os.exit(how == "there" and 0 or 1)
end

local W = World.load(arg[3])
local V = { { name = "old", NV = Router.new(slurp(arg[1]), W) }, { name = "new", NV = Router.new(slurp(arg[2]), W) } }
local n, maxd = tonumber(arg[4]), tonumber(arg[6])
math.randomseed(tonumber(arg[5]))
local pool, tight, limit = {}, false, 60
for i = 7, #arg do
  local x, y, z = arg[i]:match("^at=([^,]+),([^,]+),?(.*)$")
  if x then
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    z = W.floor(x, y, z and z + 60 or 100000)
    if z then pool[#pool + 1] = { x = x, y = y, z = z } end
  elseif arg[i] == "tight" then
    tight = true
  else
    limit = tonumber((assert(arg[i]:match("^time=(.+)$"), "at=x,y[,floor], tight or time=60")))
  end
end
for _, v in ipairs(V) do v.NV.whole_time = function() return 6 end end   -- (a failing search is slow here)
-- a place near p where the body can stand, but no further than 30 in all along one of four ways
local function narrow(p)
  for _ = 1, 3000 do
    local x, y = p.x + math.random(-1200, 1200), p.y + math.random(-1200, 1200)
    local z = W.floor(x, y, p.z + 150)
    if z and math.abs(z - p.z) < 200 then
      local function room(dx, dy)
        local _, hit, oh = W.sweep(x, y, z + 103, x + dx * 40, y + dy * 40, z + 103, 40, 57, "pawn")
        return hit and (oh.Inside and -1 or oh.Distance) or 40
      end
      if room(0.7, 0.7) >= 0 then
        for _, d in ipairs({ { 1, 0 }, { 0, 1 }, { 0.70711, 0.70711 }, { 0.70711, -0.70711 } }) do
          if room(d[1], d[2]) + room(-d[1], -d[2]) < 30 then
            local b = F.stand(W, x, y, z)   -- (its floor as the mod reads it: the body's middle - 82)
            return b and b.floor and { x = x, y = y, z = b.z - 82 }
          end
        end
      end
    end
  end
end
assert(#pool > 0, "no at=")
local function away(p)   -- a free spot around p
  for _ = 1, 400 do
    local a, d = math.random() * 2 * math.pi, 300 + math.random() * (maxd - 300)
    local x, y = math.floor(p.x + math.cos(a) * d), math.floor(p.y + math.sin(a) * d)
    local z = W.floor(x, y, 100000)
    if z and select(2, W.line_blocked(nil, nil, x, y, z + 150, x, y, z + 2, "pawn")) == false then return { x = x, y = y, z = z } end
  end
end
local tally, squeezes = { old = { 0, 0 }, new = { 0, 0 } }, 0
local c0, runs = os.clock(), 0
for i = 1, n do
  if os.clock() - c0 > limit then break end
  local p = pool[math.random(#pool)]
  local q
  if tight then
    p = narrow(p) or p
  end
  if #pool > 1 and math.random() < 0.85 then
    for _ = 1, 30 do
      local c = pool[math.random(#pool)]
      local d = math.sqrt((c.x - p.x) ^ 2 + (c.y - p.y) ^ 2)
      if d > 300 and d <= maxd then q = c; break end
    end
  end
  q = q or away(p)
  if q then
    runs = runs + 1
    local out = {}
    for _, v in ipairs(V) do
      local res, node, R = Router.search(v.NV, p.x, p.y, p.z, q.x, q.y, q.z)
      if res == "found" then
        local pts = F.points(v.NV, R, node)
        pts.floor = p.z
        local how, x, y, t = F.walk(W, v.NV, pts, 90)
        out[v.name] = string.format("%s at (%.0f,%.0f) %.1f s", how, x, y, t)
        tally[v.name][1] = tally[v.name][1] + 1
        if how == "there" then tally[v.name][2] = tally[v.name][2] + 1 end
        out[v.name .. "_ok"] = how == "there"
        local c, body = node, false
        while c do
          if c.body then body = true end
          if how == "there" and c.k ~= R.startk then
            pool[#pool + 1] = { x = R.px + c.x * v.NV.STEP + (c.ox or 0), y = R.py + c.y * v.NV.STEP + (c.oy or 0), z = c.z }
          end
          c = R.came[c.k]
        end
        if body then squeezes = squeezes + 1; out[v.name] = out[v.name] .. " (a squeeze)" end
      else
        out[v.name] = "not reachable"
      end
    end
    if out.old_ok ~= out.new_ok then
      print(string.format("#%d %.0f %.0f %.0f %.0f %.0f %.0f: old %s | new %s", i, p.x, p.y, p.z, q.x, q.y, q.z, out.old, out.new))
    end
  end
end
print(string.format("%d searches in %.0f s from %d places: old found %d, walked there %d; new found %d, walked there %d (%d routes with a squeeze)",
  runs, os.clock() - c0, #pool, tally.old[1], tally.old[2], tally.new[1], tally.new[2], squeezes))
