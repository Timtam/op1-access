-- The walker's router (cut from main.lua) on a level's real collision, without the game:
-- one search from a start to a goal, as the walk would make it, with the ROUTE numbers
-- the game logs (pops, ledges, no-room, capsule-floors, under-beams). See docs/router-sim.md.
--
-- Usage: lua route.lua <main.lua> <world.lua> <sx> <sy> <sfloor> <tx> <ty> <tfloor> [options]
--   a floor is a number, "top" (the highest floor there) or "under<z>" (the first floor
--   below z, e.g. under450). Options: path (print the route's cells), norise (without the
--   ledge rule, NV.rise_ok), noch0fences (channel 0 doesn't see the KSMapEditor fence
--   boxes), verbose (the router's log lines), exitbox=cx,cy,w,h[,fx,fy] (another exit's
--   trigger box to keep out of, repeatable), eventbox=cx,cy,w,h[,cz] (a box whose event
--   would start: the route goes around it if it can, else through, repeatable),
--   wall=x1,y1,x2,y2 (a wall the walk learned:
--   the log's "NAVWALK learned a wall from (x1,y1) to (x2,y2)", repeatable),
--   wallacross=wx,wy,vx,vy (the same from a log before 2026-12-13: "learned a wall at
--   (wx,wy) across (vx,vy)", 200 long across that direction), open=x,y,z (the solids
--   around that point left out: a door the game had open, repeatable),
--   door=cx,cy,nx,ny,cz[,open] (a house door the router may plan through: its doorway's
--   middle, the plane's normal, the height, "open" for one without a door of its own;
--   level-dump.py ... doors lists a level's; repeatable), leg=chest|item|person|door|spot|stepin (the
--   target's last leg is traced as the walk does it, NV.leg_target: a chest or a hidden item at
--   knee height, a person at head height, a door, another side; stepin: a shop without a
--   keeper, the whole search by its rules, NV.is_stepin; default none), chest=x,y,z[,yaw] (a chest stands there:
--   the level files have none; repeatable), nobody (no pushes of the player's body, as with a
--   shim without them).
-- Exit code 0 = found, 1 = not reachable.
local function dirof(p)
  for i = #p, 1, -1 do
    local c = p:sub(i, i)
    if c == "/" or c == string.char(92) then return p:sub(1, i) end
  end
  return ""
end
if #arg < 8 then
  io.stderr:write("usage: lua route.lua <main.lua> <world.lua> <sx> <sy> <sfloor> <tx> <ty> <tfloor> [path] [norise] [noch0fences] [verbose] [exitbox=cx,cy,w,h[,fx,fy]] [eventbox=cx,cy,w,h[,cz]] [wall=x1,y1,x2,y2] [wallacross=wx,wy,vx,vy] [open=x,y,z] [door=cx,cy,nx,ny,cz[,open]] [leg=chest|item|person|door|spot|stepin] [chest=x,y,z[,yaw]] [nobody]\n")
  os.exit(2)
end
local f = assert(io.open(arg[1], "rb"))
local src = f:read("a")
f:close()
local opt = {}
-- exitbox=cx,cy,w,h[,fx,fy]: another exit's Trigger box to keep out of (the EXIT goal lines
-- of the session log: "box (cx,cy) wxh"; forward vector fx,fy, default 1,0)
local EXITS = {}
-- eventbox=cx,cy,w,h[,cz]: a box whose event would start as you step in (the game's
-- PlaceInfo: the actor's spot, w x h = twice TriggerScale X/Y; cz its middle's height,
-- default 100, 100 above and below) -- NV.event_boxes
local EVENTS = {}
-- wall=x1,y1,x2,y2: a wall learned where a walk got stuck, from the log's "NAVWALK learned
-- a wall from (x1,y1) to (x2,y2)" (NV.learn_wall); wallacross=wx,wy,vx,vy: an older log's
-- "learned a wall at (wx,wy) across (vx,vy)" (200 long, across that direction)
local WALLS = {}
-- open=x,y,z: every solid around that point left out (a door that stood open in the game;
-- the level file has it shut)
local OPEN = {}
-- door=cx,cy,nx,ny,cz[,open]: a house door (HouseEnterTriggerBP_C) as M.door_list has it: a
-- blocked step across its plane, within its width, is a door step (NV.route_slice)
local DOORS = {}
-- leg=chest|item|person|door|spot|stepin: how the walk traces the target's last leg (NV.leg_target)
local LEGS = { chest = true, item = "item", person = "person", door = "door", spot = "spot", stepin = "stepin" }
local LEG = nil
-- chest=x,y,z[,yaw]: a chest's collision
local CHESTS = {}
for i = 9, #arg do
  local spec = arg[i]:match("^exitbox=(.+)$")
  local lspec = arg[i]:match("^leg=(.+)$")
  if lspec then
    assert(LEGS[lspec] ~= nil, "leg=chest|item|person|door|spot|stepin")
    LEG = LEGS[lspec]
    spec = nil
  end
  local wspec = arg[i]:match("^wall=(.+)$")
  local aspec = arg[i]:match("^wallacross=(.+)$")
  local ospec = arg[i]:match("^open=(.+)$")
  local dspec = arg[i]:match("^door=(.+)$")
  local espec = arg[i]:match("^eventbox=(.+)$")
  local cspec = arg[i]:match("^chest=(.+)$")
  if cspec then
    local v = {}
    for num in cspec:gmatch("[^,]+") do v[#v + 1] = tonumber(num) end
    assert(#v >= 3, "chest=x,y,z[,yaw]")
    CHESTS[#CHESTS + 1] = v
  elseif espec then
    local v = {}
    for num in espec:gmatch("[^,]+") do v[#v + 1] = tonumber(num) end
    assert(#v >= 4, "eventbox=cx,cy,w,h[,cz]")
    local ev = { a = 0x2000 + i, kind = "event", label = "event" .. i, slot = "A", type = 0 }
    ev.box = { cx = v[1], cy = v[2], cz = v[5] or 100, ex = v[3] / 2, ey = v[4] / 2, ez = 100, fx = 1, fy = 0,
      name = ev.label, ev = ev }
    EVENTS[#EVENTS + 1] = { ev = ev }
  elseif dspec then
    DOORS[#DOORS + 1] = dspec
  elseif ospec then
    local v = {}
    for num in ospec:gmatch("[^,]+") do v[#v + 1] = tonumber(num) end
    assert(#v == 3, "open=x,y,z")
    OPEN[#OPEN + 1] = v
  elseif wspec or aspec then
    local v = {}
    for num in (wspec or aspec):gmatch("[^,]+") do v[#v + 1] = tonumber(num) end
    assert(#v == 4, wspec and "wall=x1,y1,x2,y2" or "wallacross=wx,wy,vx,vy")
    if aspec then
      local wx, wy, ux, uy = v[1], v[2], -v[4], v[3]
      v = { wx - ux * 100, wy - uy * 100, wx + ux * 100, wy + uy * 100 }
    end
    WALLS[#WALLS + 1] = v
  elseif spec then
    local v = {}
    for num in spec:gmatch("[^,]+") do v[#v + 1] = tonumber(num) end
    assert(#v >= 4, "exitbox=cx,cy,w,h[,fx,fy]")
    local cx, cy, w, h, fx, fy = v[1], v[2], v[3], v[4], v[5] or 1, v[6] or 0
    local box = { X = w / 2, Y = h / 2, Z = 200 }
    EXITS[#EXITS + 1] = { x = cx, y = cy, GetAddress = function() return 0x1000 + i end,
      GetFName = function() return { ToString = function() return "exit" .. i end } end,
      Trigger = { K2_GetComponentLocation = function() return { X = cx, Y = cy, Z = 100 } end,
        GetScaledBoxExtent = function() return box end,
        GetForwardVector = function() return { X = fx, Y = fy, Z = 0 } end } }
  else
    opt[arg[i]] = true
  end
end
local World = dofile(dirof(arg[0]) .. "world.lua")
local Router = dofile(dirof(arg[0]) .. "router.lua")
for i, spec in ipairs(DOORS) do DOORS[i] = Router.door(spec) end
local level = dofile(arg[2])
for _, v in ipairs(CHESTS) do level[#level + 1] = Router.chest(v[1], v[2], v[3], v[4]) end
local W = World.load(level, { ch0_fences = not opt.noch0fences })
for _, v in ipairs(OPEN) do
  print(string.format("open (%.0f,%.0f,%.0f): %d solids left out", v[1], v[2], v[3], Router.open(W, v[1], v[2], v[3])))
end
local NV = Router.new(src, W, { exits = EXITS, events = EVENTS, doors = DOORS, norise = opt.norise, nobody = opt.nobody,
  log = function(s) if opt.verbose then print(s) end end })

local sx, sy, tx, ty = tonumber(arg[3]), tonumber(arg[4]), tonumber(arg[6]), tonumber(arg[7])
local sz, tz = Router.floor_of(W, sx, sy, arg[5]), Router.floor_of(W, tx, ty, arg[8])
assert(sz and tz, "no floor at the start or the goal")

local c0 = os.clock()
local res, node, R = Router.search(NV, sx, sy, sz, tx, ty, tz, WALLS, LEG)
print(string.format("(%.0f,%.0f) floor %.0f -> (%.0f,%.0f) floor %.0f: %s pops=%d ledges=%d no-room=%d capsule-floors=%d under-beams=%d traces=%d %.1fs",
  sx, sy, sz, tx, ty, tz, res == "found" and "found" or "NOT reachable", R.pops or 0, R.nledge or 0, R.nroom or 0,
  R.npawn or 0, R.nbeam or 0, W.ntraces, os.clock() - c0))
if res == "found" and #EVENTS > 0 then
  print(node.ev and ("through " .. node.ev.label .. " (" .. (R.evt_hit or 0) .. " steps into events weighed)")
    or "around every event")
end
if LEG ~= nil and LEG ~= "stepin" then
  -- (no cell with a clear last leg: the game walks to the nearest refused one, nav_route_finish)
  print(string.format("last legs refused: %d%s", R.nleg or 0, (res ~= "found" and R.legbest)
    and string.format("; none clear, the walk goes to cell %s,%s, %.0f from the target", R.legbest.x, R.legbest.y,
      R.legbest_d or -1) or ""))
end
if res == "found" and opt.path then
  local cells, pts = Router.cells(NV, R, node)
  print(string.format("cells from (%.0f,%.0f): %s", R.px, R.py, cells))
  for _, q in ipairs(pts) do print(string.format("(%.0f,%.0f,%.0f)", q.x, q.y, q.z)) end
end
os.exit(res == "found" and 0 or 1)
