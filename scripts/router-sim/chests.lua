-- Does the walker get to every chest and every hidden item of a level, does "Open" come up there,
-- and does it get back? Without the game: the mod's own walk from Backspace on, frame by frame
-- (drive.lua), on the level's collision. See docs/router-sim.md.
--
-- Usage: lua chests.lua <main.lua> <world.lua> <level> <places.tsv> [doors=<file>] [exits=<lua>]
--          [only=<label>] [from=all] [time=60] [verbose] [reach]
--   places.tsv: scripts/placements.py "<pak>" type=2 (TrsrBx_... = a chest, HdnPnt_... = a
--     hidden item)
--   doors: the level's house doors (what level-dump.py ... doors prints); the body finds them
--     open, the walk goes to a shut one, "E", and on from its other side
--   exits: level-dump.py passages' table: walks begin where the game puts you when you come in,
--     nearest first, until one gets there (from=all: from every one)
-- Prints a line per walk: level, label, to / back, how it ended, from where, searches, Backspace
-- presses, seconds, where it stands, how "Open" came up: there0 = with the walk's end, there1 /
-- there2 = with the first or second step after it, side1 to side3 = from another side; back:
-- there. Else noprompt, noway, gaveup, "round and round" = through more than four doors, stands
-- = at a shut door without a way on. Then what happened on the way: direct, close (no search),
-- all4 (over all four grids), grid (another start), leg<n> (the nearest refused last leg),
-- trail<n> (from so far back on your trail), D a door, wall (learned where it got stuck),
-- escape, S a way with a step the body may not get through, wide<n> traces for a search that
-- failed.
--   reach: no walks; the body let loose from every start, 55 on at a time in the eight
--     directions, off ledges too: which places does it come by that open from there? What the
--     search calls "no way" can be checked against that. A line per start and place: level,
--     label, reach, yes / no / TIME, from where, how many spots, seconds, the first that opens it
local dir = arg[0]:match("^(.*[/\\])") or ""
local World, Router, Drive = dofile(dir .. "world.lua"), dofile(dir .. "router.lua"), dofile(dir .. "drive.lua")
if #arg < 4 then
  io.stderr:write("usage: lua chests.lua <main.lua> <world.lua> <level> <places.tsv> [doors=] [exits=] [only=] [from=all] [time=] [verbose]\n")
  os.exit(2)
end
local MAIN, WORLD, LEVEL, PLACES = arg[1], arg[2], arg[3], arg[4]
local OPT = {}
for i = 5, #arg do
  local k, v = arg[i]:match("^(%w+)=(.*)$")
  OPT[k or arg[i]] = v or true
end
local LIMIT = tonumber(OPT.time or 60)

-- THE WORLD: the level, its chests' solids, its doors open for the body
local data = dofile(WORLD)
local W = World.load(data, { ch0_fences = true })
local GOALS = {}
for line in io.lines(PLACES) do
  local lv, label, x, y, z, dir4 = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t\r]*)")
  if lv == LEVEL then
    local g = { label = label, x = tonumber(x), y = tonumber(y), z = tonumber(z), kind = label:find("^HdnPnt") and "item" or "chest" }
    GOALS[#GOALS + 1] = g
    if g.kind == "chest" then data[#data + 1] = Router.chest(g.x, g.y, g.z, tonumber(dir4) or 0) end
  end
end
W = World.load(data, { ch0_fences = true })
local DOORS = {}
for line in (OPT.doors and io.lines(OPT.doors) or function() end) do
  local spec, name, rest = line:match("^door=(%S+)%s+(%S+)%s*(.*)$")
  if spec and not rest:find("zone", 1, true) then
    local d = Router.door(spec)
    d.name = name
    -- (where the mod has it, M.house_spot: at its own mesh, else at the trigger, over the
    -- doorway's floor)
    local x, y, z = rest:match("mesh=([^,]+),([^,]+),(%S+)")
    d.own = x ~= nil
    if d.own then
      d.x, d.y, d.z = tonumber(x), tonumber(y), tonumber(z) + 40
      d.cx, d.cy = d.x, d.y
    else
      x, y, z = rest:match("at=([^,]+),([^,]+),(%S+)")
      d.x, d.y, d.z = tonumber(x), tonumber(y), tonumber(z)
      local fl = W.floor(d.x, d.y, d.z + 60)
      if fl and d.z - fl > 150 and d.z - fl < 800 then d.z = fl + 40 end
    end
    d.cz = d.z
    DOORS[#DOORS + 1] = d
  end
end
local body_data = {}
for k, v in pairs(data) do body_data[k] = v end
for _, d in ipairs(DOORS) do
  for i, s in ipairs(d.own and body_data or {}) do   -- (copies: the router's world keeps its doors shut)
    local inside, pl = s[1] ~= 0, s[8]
    for j = 1, #pl, 4 do
      if inside and pl[j] * d.cx + pl[j + 1] * d.cy + pl[j + 2] * (d.cz + 40) - pl[j + 3] > 0 then inside = false end
    end
    if inside then body_data[i] = { 0, s[2], s[3], s[4], s[5], s[6], s[7], s[8], s[9] } end
  end
end
local WB = World.load(body_data, { ch0_fences = true })
local S
local function floor_near(x, y, z)
  for _, up in ipairs({ 60, 160 }) do
    local fl = WB.floor(x, y, z + up)
    if fl and math.abs(fl - z) < 250 then
      local b = S.stand(x, y, fl)
      if b and b.floor and math.abs(b.x - x) < 1 and math.abs(b.floor - fl) < 60 then return fl end
    end
  end
end

-- THE MOD'S WALK
local f = assert(io.open(MAIN, "rb"))
local src = f:read("a")
f:close()
S = Drive.new(src, W, { body = WB, doors = DOORS,
  log = OPT.verbose and function(s) print(string.format("    %7.2f %s", S.clock, s)) end,
  enter = function(d, b)   -- E at a shut door: you stand on its other side
    if S.doors >= 4 then return nil end
    local k = (b.x - d.cx) * d.nx + (b.y - d.cy) * d.ny > 0 and -100 or 100
    local x, y = d.cx + d.nx * k, d.cy + d.ny * k
    local fl = floor_near(x, y, d.cz - 40)
    if fl then return x, y, fl end
  end })
local STARTS = {}
for _, e in ipairs(OPT.exits and dofile(OPT.exits).exits or {}) do
  if e.spawn then
    local fl = floor_near(e.spawn.x, e.spawn.y, e.spawn.z - 100) or floor_near(e.spawn.x, e.spawn.y, e.spawn.z)
    if fl then STARTS[#STARTS + 1] = { nm = e.name:gsub("LevelTrigger_", ""), x = e.spawn.x, y = e.spawn.y, z = fl } end
  end
end

local T0 = os.clock()
local NOTES = { { "mode=.-direct", "direct" }, { "mode=.-close by", "close" }, { "^ROUTE all four grids", "all4" },
  { "^ROUTE shifted grid", "grid" }, { "^ROUTE no clear last leg from any cell: to the nearest one, (%d+)", "leg" },
  { "^ROUTE again from your trail: (%d+)", "trail" }, { "^ROUTE fail traces=(%d+)", "wide" },
  { "^NAVWALK learned a wall", "wall" }, { "^NAVWALK escape step", "escape" }, { "^NAVWALK at building door", "D" },
  { "^ROUTE cells from .*%dS", "S" } }
local function count(list, what)
  local n = 0
  for _, s in ipairs(list) do if s:find(what, 1, true) then n = n + 1 end end
  return n
end
-- a walk from Backspace to its end; one that gave up: Backspace again, once -> how, what it took
local function walk(g)
  local w = { presses = 1, t = S.clock }
  S.to(g)
  while true do
    while not S.run(20) do
      if os.clock() - T0 > 2 * LIMIT or S.clock - w.t > 1200 then w.how = "TIME"; break end
    end
    local last = S.said[#S.said] or ""
    if w.how then   -- (out of time)
    elseif S.up then
      local sides = count(S.said, "trying another side")
      w.how = sides > 0 and "side" .. sides or "there" .. math.min(2, count(S.logged, "NAVWALK face target"))
    elseif S.at_door then w.how = S.doors >= 4 and "round and round" or "stands"
    elseif not g.kind and last == "Arrived" then w.how = "there"
    elseif S.heard("No prompt") or S.heard("That side can't") then w.how = "noprompt"
    elseif last:find("^Walk interrupted") or last:find("^Stuck, no way on") then
      w.how = "gaveup"
      if w.presses == 1 then
        w.presses, w.how = 2, nil
        S.again()
      end
    elseif S.heard("Not reachable") or S.heard("No route found") then w.how = "noway"
    else w.how = last == "Arrived" and "noprompt" or "? " .. last end
    if w.how then break end
  end
  local notes = {}
  for _, s in ipairs(S.logged) do
    for _, q in ipairs(NOTES) do
      local v = s:match(q[1])
      if v then notes[#notes + 1] = q[2] .. (tonumber(v) and v or "") end
    end
  end
  for _, e in ipairs(S.errs) do notes[#notes + 1] = "ERR " .. e:gsub("%s+", " ") end
  S.errs = {}
  w.notes, w.secs, w.searches, w.door = table.concat(notes, " "), S.clock - w.t, S.searches, S.door
  return w.how, w
end
local function out(g, way, from, w)
  local b = S.me
  print(table.concat({ LEVEL, g.label, way, w.how, from, tostring(w.searches), tostring(w.presses), string.format("%.0fs", w.secs),
    string.format("%.0f,%.0f,%.0f", b.x, b.y, b.floor or b.z - 82), w.notes }, "\t"))
end
-- everywhere the body gets to from a start (reach); -> its spots, whether the time ran out
local function reach(e)
  local legs = dofile(dir .. "follow.lua").legs(WB)
  local function key(b) return string.format("%d,%d,%d", b.x // 55, b.y // 55, b.floor // 60) end
  local spots, seen, i = { S.stand(e.x, e.y, e.z) }, {}, 1
  while spots[i] do
    local b = spots[i]
    for a = 0, 7 do
      if os.clock() - T0 > LIMIT then return spots, true end
      local dx, dy = math.cos(a * math.pi / 4), math.sin(a * math.pi / 4)
      local c = { x = b.x, y = b.y, z = b.z, v = 600, floor = b.floor, up = b.up, n = b.n }
      for _ = 1, 4 do
        if legs.step(c, dx, dy, 0.05) < 1 or not c.floor or (c.x - b.x) * dx + (c.y - b.y) * dy > 50 then break end
      end
      for _ = 1, 30 do   -- (over an edge: down)
        if c.floor then break end
        legs.step(c, 0, 0, 0.05)
      end
      local k = c.floor and key(c)
      if k and not seen[k] then seen[k], spots[#spots + 1] = true, c end
    end
    i = i + 1
  end
  return spots, false
end
if OPT.reach then
  for _, e in ipairs(STARTS) do
    local t = os.clock()
    local spots, over = reach(e)
    for _, g in ipairs(GOALS) do
      if not OPT.only or g.label:find(OPT.only, 1, true) then
        local at
        for _, b in ipairs(spots) do
          for _, q in ipairs(g.kind == "item" and Drive.ITEM or Drive.CHEST) do
            for _, f in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
              if not at and Drive.touch(b, f[1], f[2], q, g) then at = b end
            end
          end
          if at then break end
        end
        print(table.concat({ LEVEL, g.label, "reach", at and "yes" or (over and "TIME" or "no"), "from " .. e.nm, #spots,
          string.format("%.0fs", os.clock() - t), at and string.format("%.0f,%.0f,%.0f", at.x, at.y, at.floor) or "" }, "\t"))
      end
    end
  end
  os.exit(0, true)
end
local n = 0
for _, g in ipairs(GOALS) do
  if not OPT.only or g.label:find(OPT.only, 1, true) then
    if os.clock() - T0 > LIMIT then print(LEVEL .. "\t" .. g.label .. "\tto\tTIME"); break end
    n = n + 1
    table.sort(STARTS, function(p, q) return (p.x - g.x) ^ 2 + (p.y - g.y) ^ 2 < (q.x - g.x) ^ 2 + (q.y - g.y) ^ 2 end)
    for _, e in ipairs(STARTS) do
      if os.clock() - T0 > LIMIT then break end
      S.NV.walls = { key = nil, list = {} }
      S.place(e.x, e.y, e.z)
      local how, w = walk(g)
      out(g, "to", "from " .. e.nm, w)
      if how:find("^there") or how:find("^side") then
        -- and back: out of a house by its door first
        local _, w2 = walk({ x = e.x, y = e.y, z = e.z, first = w.door })
        out(g, "back", "to " .. e.nm, w2)
        if OPT.from ~= "all" then break end
      end
    end
  end
end
io.stderr:write(string.format("%s: %d places, %d starts, %.0f s\n", LEVEL, n, #STARTS, os.clock() - T0))
