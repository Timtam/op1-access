-- The walker's router, cut from main.lua, on a world (world.lua) instead of the game:
-- route.lua's search, compare.lua's batches and the router unit tests
-- (tests/lua/router_test.lua) share it. See docs/router-sim.md.
--   Router.new(src, W, opts) -> NV   (src = main.lua's text; opts.exits = exit actors,
--     opts.events = event boxes whose event would start: { ev = M.evt_box_fires' result },
--     opts.doors = house doors as M.door_list has them: { name, x, y, z, cx, cy, cz, nx, ny,
--     open = no door of its own },
--     opts.norise = no ledge rule, opts.nobody = no pushes of the player's body, as with a
--     shim without them, opts.log = a function for the router's log lines, opts.clock = the
--     clock its time limits go by: a fixed one makes a batch's results the same on a busy PC)
--   Router.search(NV, sx, sy, sz, tx, ty, tz, walls, legchk) -> res ("found" / "fail"), node,
--     job (floors z, not the pawn's height; walls = { {x1, y1, x2, y2}, ... } learned walls,
--     "keep" = the ones NV learned so far;
--     legchk = how the last leg is traced, NV.leg_target: true a chest, "item" a hidden item,
--     "person", "door", "spot", nil none; "stepin" = a shop without a keeper, NV.is_stepin:
--     its own search)
--   Router.run(NV, job) -> the same for a job of the router's own (NV.trail_retry's)
--   Router.cells(NV, R, node) -> the game's "ROUTE cells" text, the route's points
--   Router.open(W, x, y, z) -> how many solids around that point were left out
--   Router.door("cx,cy,nx,ny,cz[,open]") -> a door for opts.doors
--   Router.chest(x, y, z, yaw) -> the solid a chest is there (the level files have none: the
--     game places them, PlacementInfoData)
--   Router.floor_of(W, x, y, spec) -> a floor: a number, "top" or "under<z>"
local Router = {}

local function cutter(src)
  return function(a_pat, b_pat)
    local a = assert(src:find(a_pat, 1, true), "main.lua changed: no '" .. a_pat .. "'")
    local b = assert(src:find(b_pat, a, true), "main.lua changed: no '" .. b_pat .. "'")
    return src:sub(a, b - 1)
  end
end

function Router.new(src, W, opts)
  opts = opts or {}
  local exits, events = opts.exits or {}, opts.events or {}
  -- what the router needs from the mod around it
  local M = { door_list = function() return opts.doors or {} end, tr_native = true, area_said = "sim", pfoot = 82,
    level_id = function() return 1 end, handle_ok = function(h) return h ~= nil end,
    find_all = function(cls)
      if cls == "LevelTrigger_C" then return exits end
      return cls == "EventTriggerBP_C" and events or {}
    end,
    evt_box_fires = function(o) return o.ev end,
    -- (the player's body pushed, as M.body_sweep does in the game)
    BODY = { r = 40, hh = 80, step = 45, walk = 0.64 }, body_native = not opts.nobody,
    body_sweep = function(ax, ay, az, bx, by, bz, r, hh)
      assert(not opts.nobody, "a push without M.body_native")
      local _, hit, oh = W.sweep(ax, ay, az, bx, by, bz, r, hh, "pawn")
      if not hit then return false end
      return true, oh.Distance, oh.Normal.X, oh.Normal.Y, oh.Normal.Z, oh.Up, oh.Inside
    end }
  -- the "whole area" box comes from the field objects: the level's own extent here
  local b = W.bounds
  local objects = { { x = b[1], y = b[2] }, { x = b[3], y = b[4] } }
  M.fa_cache = setmetatable({}, { __index = function(_, cls)
    if cls ~= "TreasureBoxBP_C" then return nil end
    return { key = 1, list = objects, hs = { true, true } }
  end })
  local env = setmetatable({ line_blocked = W.line_blocked, NV_TRACE = "pawn", M = M,
    read_actor_pos = function(o) return o.x, o.y, 0 end,
    StaticFindObject = function() return {} end, get_player_obj = function() return {} end,
    class_name_of = function(a) return a and a.cls end,
    -- (none in the mod: in a coroutine's Lua thread UE4SS's functions -- print, every
    -- UObject call -- fail, "has no instance inside lua_instances"; 2026-12-14)
    coroutine = setmetatable({}, { __index = function(_, k)
      error("coroutine." .. tostring(k) .. ": no coroutines in the mod (UE4SS's functions fail in them)", 2)
    end }),
    os = opts.clock and { clock = opts.clock } or os,
    LOG = opts.log or function() end }, { __index = _G })
  -- the grid A*, floors, the ledge rule, slides, the learned walls, the search box and its
  -- retries
  local cut = cutter(src)
  local code = "local NV = { STEP = 130 }\nlocal M = M\nlocal function log(s) LOG(s) end\n"
    .. "local line_blocked = line_blocked\nlocal LEVEL_THRESH = 250\n"
    .. cut("M.WALL_PACE, M.WALL_SPAN =", "-- one side as the wall radar and its spoken scan take it")
    .. cut("local function cellkey(", "local function nav_route_finish(")
    .. cut("-- FLOORS, NOT HEIGHTS", "-- A body-wide straight corridor")
    .. cut("NV.heap_push = function(", "NV.route_job = function(")
    .. cut("NV.route_job = function(", "-- The first shut door a found route goes through")
    .. cut("-- Second try in a bigger box", "-- Why a route died at its start")
    .. cut("NV.SLIDES = {", "local function nav_route_step()")
    .. "\nreturn NV\n"
  local NV = assert(load(code, "router", "t", env))()
  NV.DIRS8 = NV.DIRS8 or { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
  NV.people_scan = function() return {} end
  if opts.norise then NV.rise_ok = function() return true end end
  NV.mod = M   -- (for the tests: M.BODY, M.wall_push)
  return NV
end

function Router.search(NV, sx, sy, sz, tx, ty, tz, walls, legchk)
  NV.abox = nil
  if walls ~= "keep" or not NV.walls then NV.walls = { key = nil, list = {} } end
  for _, v in ipairs(walls ~= "keep" and walls or {}) do   -- (on the start's floor, as the walk learned them)
    NV.wall_add(v[1], v[2], v[3], v[4], sz + 82)
  end
  local R = NV.route_job("walk", tx, ty, tz, sx, sy, sz + 82)
  if legchk == "stepin" then   -- (as nav_route_begin sets it up)
    R.stepin, R.groundch, legchk = true, "pawn", false
  end
  R.legchk = legchk or false   -- (the last leg's kind, NV.leg_target)
  return Router.run(NV, R)
end

function Router.run(NV, R)
  local res, node, R0
  while true do
    res, node = NV.route_slice(R, 1e9, 1e9, nil)
    if res == "found" then
      -- (through an event: first a way round in the whole area, as nav_route_step)
      local Wn = NV.evt_widen(R, node)
      if not Wn then break end
      R = Wn
    elseif res == "fail" and R.evfall then
      R0, node = NV.evt_fallback(R)
      R, res = R0, "found"
      break
    elseif res == "fail" then
      local Wn = (node == "box" or node == "cap") and (NV.route_widen(R) or NV.route_shift(R, node))
      if not Wn then break end
      R = Wn
    end
  end
  return res, node, R
end

-- the cells as the game logs them (s soft, S through a wall, D door, x diagonal, t a diagonal
-- passage's step / ts grazing a wall there, ~ slid), and the points (w = the step's kind)
function Router.cells(NV, R, node)
  local pts, nd, cells = {}, node, {}
  while nd do
    pts[#pts + 1] = { x = R.px + nd.x * NV.STEP + (nd.ox or 0), y = R.py + nd.y * NV.STEP + (nd.oy or 0), z = nd.z,
      w = true }
    if nd.k == R.startk then break end
    local par = R.came[nd.k]
    local w = nd.w   -- (kept on the cell since 2026-12-23)
    if w == nil then w = par and (R.ecache[par.k .. ">" .. nd.k] or R.ecache[nd.k .. ">" .. par.k]) end
    pts[#pts].w = w
    local t = (w == "soft") and "s" or (w == "wall" and "S" or (type(w) == "number" and "D" or ""))
    if par and par.x ~= nd.x and par.y ~= nd.y then
      t = t .. "x"
      local tw = R.ecache["t" .. par.k .. ">" .. nd.k]
      if tw == nil then tw = R.ecache["t" .. nd.k .. ">" .. par.k] end
      if tw then t = t .. (tw == "soft" and "ts" or "t") end
    end
    if (nd.ox or 0) ~= 0 or (nd.oy or 0) ~= 0 then
      t = t .. string.format("~%d", math.floor(math.abs((nd.ox or 0) + (nd.oy or 0)) + 0.5))
    end
    cells[#cells + 1] = nd.x .. "," .. nd.y .. t
    nd = par
  end
  local rev, prev = {}, {}
  for i = #cells, 1, -1 do rev[#rev + 1] = cells[i] end
  for i = #pts, 1, -1 do prev[#prev + 1] = pts[i] end
  return table.concat(rev, " "), prev
end

-- every solid around a point left out: a door the game had open (the level file has it shut)
function Router.open(W, x, y, z)
  local n = 0
  for _, s in ipairs(W.solids) do
    local inside = s[1] ~= 0
    local pl = s[8]
    for j = 1, #pl, 4 do
      if inside and pl[j] * x + pl[j + 1] * y + pl[j + 2] * z - pl[j + 3] > 0 then inside = false end
    end
    if inside then s[1] = 0; n = n + 1 end
  end
  return n
end

-- a house door from its option: the doorway's middle, its plane's normal, the height, "open"
-- for one without a door of its own (scripts/level-dump.py ... doors lists a level's)
function Router.door(spec)
  local v = {}
  for num in spec:gmatch("[^,]+") do v[#v + 1] = tonumber(num) end
  assert(#v == 5, "door=cx,cy,nx,ny,cz[,open]")
  return { name = "door " .. spec, x = v[1], y = v[2], z = v[5], cx = v[1], cy = v[2], cz = v[5], nx = v[3],
    ny = v[4], open = spec:find(",open", 1, true) ~= nil }
end

-- a chest's solid: opened or shut (ObjMD_Treasure_A_01, A_02) it is one invisible box, 100
-- wide and 300 high, from 40 before its spot to 120 behind it. They all face the camera (-x,
-- yaw 0: SpawnDir of all 734). NV.CHEST_BOXES in main.lua. A hidden item has none
function Router.chest(x, y, z, yaw)
  local c, s = math.cos(math.rad(yaw or 0)), math.sin(math.rad(yaw or 0))
  local pl, b = {}, { math.huge, -math.huge, math.huge, -math.huge }
  local function face(nx, ny, nz, d)
    for _, v in ipairs({ nx, ny, nz, d }) do pl[#pl + 1] = v end
  end
  local along, side = x * c + y * s, -x * s + y * c   -- (the spot in its own directions)
  face(c, s, 0, along + 120); face(-c, -s, 0, 40 - along)
  face(-s, c, 0, side + 50); face(s, -c, 0, 50 - side)
  face(0, 0, 1, z + 300); face(0, 0, -1, -z)
  for _, a in ipairs({ -40, 120 }) do
    for _, o in ipairs({ -50, 50 }) do
      local px, py = x + a * c - o * s, y + a * s + o * c
      b = { math.min(b[1], px), math.max(b[2], px), math.min(b[3], py), math.max(b[4], py) }
    end
  end
  return { 3, b[1], b[2], b[3], b[4], z, z + 300, pl }
end

function Router.floor_of(W, x, y, spec)
  local n = tonumber(spec)
  if n then return n end
  if spec == "top" then return W.floor(x, y, 100000) end
  local z = tonumber((spec or ""):match("^under(-?%d+)$"))
  if z then return W.floor(x, y, z) end
  error("a floor is a number, top or under<z>: " .. tostring(spec))
end

return Router
