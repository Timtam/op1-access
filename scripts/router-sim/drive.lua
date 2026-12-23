-- The mod's own walk, frame by frame, on a world (world.lua) instead of the game: what begins a
-- search, runs it, makes a walk of its cells, holds the arrow keys, watches over it, learns a
-- wall, steps aside, arrives, turns to a chest and tries its other sides (main.lua:
-- nav_route_begin to nav_tick and what they call, cut out as they are), a body that walks by
-- those keys (walk.lua), and "Open" as the game shows it. chests.lua and the unit test
-- (tests/lua/walk_drive_test.lua) share it. See docs/router-sim.md.
--   Drive.new(src, W, opts) -> S   (src = main.lua's text; opts.body = the world the body walks
--     in, if it isn't W: one with its doors open; opts.doors as for Router.new; opts.enter(door,
--     body) -> x, y, floor: where you stand after E at a shut one, nil: the walk ends there;
--     opts.log = a function for what the mod logs)
--   S.place(x, y, floor) -> the body, standing there, its trail begun anew; nil: no room
--   S.to{ x, y, z, kind = "chest" / "item" (a hidden one) / "person" / nil, cat =, first = the
--     door out of the house you are in } begins the walk there as Backspace does (z: the
--     target's own, a person's middle); S.again(): the same target once more
--   S.run(secs) -> true as soon as nothing goes on any more
--   S.me the body, S.up "Open" is there, S.at_door the goal at a shut door the walk ended at,
--     S.door the last one it went in or out by, S.doors how many; S.said and S.logged since
--     S.to, S.errs what broke inside the mod's code, S.searches, S.clock (seconds); S.NV, S.M,
--     S.env: the mod's tables, and what its functions see (nav_route_begin ..., nav_walking)
--   For the caller to set: S.only(b) = is that a place "Open" comes up at; S.each(b): called
--     every frame
local Drive = {}
local dir = (debug.getinfo(1, "S").source or ""):gsub("^@", ""):match("^(.*[/\\])") or ""
local Router, Follow = dofile(dir .. "router.lua"), dofile(dir .. "follow.lua")

-- WHEN THE GAME SAYS "OPEN" (its Blueprints KSPlayerCharacter and TreasureBoxBP): you carry a
-- box, up to 100 ahead of your middle, 32 to each side, 64 up and down, turned to one of four
-- sides (a diagonal pair of keys: left or right). Where it begins to touch a chest's solid or
-- the box before its lid, or a hidden item's box, "Open" comes up; the end of either touch
-- takes it away
Drive.CHEST = { { -40, 120, -50, 50, 0, 300 }, { -130, -50, -40, 40, 0, 80 } }
Drive.ITEM = { { -40, 40, -40, 40, 0, 80 } }
-- does what the body b carries, turned to (fx, fy), touch the box q of something at t?
function Drive.touch(b, fx, fy, q, t)
  local x0, x1 = b.x + math.min(0, fx * 100) - math.abs(fy) * 32, b.x + math.max(0, fx * 100) + math.abs(fy) * 32
  local y0, y1 = b.y + math.min(0, fy * 100) - math.abs(fx) * 32, b.y + math.max(0, fy * 100) + math.abs(fx) * 32
  return x0 < t.x + q[2] and x1 > t.x + q[1] and y0 < t.y + q[4] and y1 > t.y + q[3]
    and b.z - 64 < t.z + q[6] and b.z + 64 > t.z + q[5]
end

-- what a trace takes in the game, and a push of the body (seconds; from the users' logs): a
-- search runs in slices of 40 ms, ten a second (nav_route_step)
Drive.TRACE, Drive.PUSH = 21e-6, 6e-6

function Drive.new(src, W, opts)
  opts = opts or {}
  local S = { clock = 100, tick = 0, said = {}, logged = {}, errs = {}, keys = {}, on = {}, up = false, searches = 0, doors = 0 }
  local function log(s)
    S.logged[#S.logged + 1] = s
    if opts.log then opts.log(s) end
  end
  local busy = 0                  -- what the mod has worked in this frame
  local function clock() return S.clock + busy end
  local world = W
  W = setmetatable({ line_blocked = function(...) busy = busy + Drive.TRACE; return world.line_blocked(...) end,
    sweep = function(...) busy = busy + Drive.PUSH; return world.sweep(...) end }, { __index = world })
  local NV = Router.new(src, W, { doors = opts.doors, log = log, clock = clock })
  local M = NV.mod
  local WB = opts.body or world
  local legs = Follow.legs(WB)
  local ADDR = 0x1000

  -- what the walk's functions see: the mod's upvalues. An error inside one of its own pcalls
  -- is kept (S.errs), and so is a name nobody gave here
  local env = setmetatable({ NV = NV, M = M, NV_TRACE = "pawn", LEVEL_THRESH = 250, line_blocked = W.line_blocked,
    nav_walking = false, world_susp = false, bump_arrow_t = 0, log = log,
    os = { clock = clock },
    pcall = function(fn, ...)
      local r = table.pack(pcall(fn, ...))
      if not r[1] then S.errs[#S.errs + 1] = tostring(r[2]) end
      return table.unpack(r, 1, r.n)
    end,
    shim = { HoldKeys = function(u, d, l, r) S.keys = { u = u, d = d, l = l, r = r } end, KeyEvent = function() end,
      NpcName = function() return "Byron" end },
    speak = function(s) S.said[#S.said + 1] = s end,
    tr = function(s) return s end, trf = function(fmt, ...) return string.format(fmt, ...) end,
    StaticFindObject = function() return {} end, get_player_obj = function() return S.me end,
    read_actor_pos = function(o) return o.x, o.y, o.z end, class_name_of = function(o) return o.cls end,
    nav_target = function() return S.target end },
    { __index = function(_, k)
      if _G[k] == nil and k ~= "bump_arrow_key" then S.errs[#S.errs + 1] = "main.lua's " .. tostring(k) .. " is missing here" end
      return _G[k]
    end })
  local function cut(from)
    local a = assert(src:find(from, 1, true), "main.lua changed: no" .. from) + 1
    local code = src:sub(a, src:find("\n", a, true)):gsub("^local ", "")
    if not load(code) then code = src:sub(a, assert(src:find("\nend\n", a, true)) + 4):gsub("^local ", "") end
    assert(load(code, "=" .. from:sub(2), "t", env))()
  end
  -- the mod's other functions: cut when first asked for
  for _, T in ipairs({ { NV, "NV" }, { M, "M" } }) do
    local none = {}
    setmetatable(T[1], { __index = function(_, k)
      if none[k] then return nil end
      local from = "\n" .. T[2] .. "." .. tostring(k) .. " = function("
      if not src:find(from, 1, true) then none[k] = true; return nil end
      cut(from)
      return rawget(T[1], k)
    end })
  end
  for _, n in ipairs({ "nav_walk_stop", "nav_walk_begin_path", "nav_route_finish", "nav_route_step", "nav_route_begin", "nav_walk_watch" }) do
    cut("\nlocal function " .. n .. "(")
  end
  cut("\nnav_drive = function(")
  cut("\nnav_tick = function(")
  local begin = env.nav_route_begin
  env.nav_route_begin = function(...) S.searches = S.searches + 1; return begin(...) end
  S.NV, S.M, S.env = NV, M, env

  -- the rest of the field: nobody about, no event on the way, no house to go into first, no
  -- other part of the level; at a shut door's prompt E, and on from its other side
  M.map_id = function() return "area" end
  M.chest_state = function() return false, S.kind == "item" and 4 or 2 end
  M.house_door_for = function() end
  M.ARROW_VK, M.talk_pick = {}, 0
  NV.path_event, NV.bg_step, NV.door_auto_step = function() end, function() end, function() end
  NV.has_passages, NV.list_stale = function() return false end, function() return true end
  NV.via_begin, NV.through_door, NV.start_diag = function() end, function() end, function() end
  NV.door_auto_start = function()
    local g, d, x, y, fl = NV.goal, nil, nil, nil, nil
    for _, q in ipairs(opts.doors or {}) do
      if math.abs(q.x - g.x) < 1 and math.abs(q.y - g.y) < 1 then d = q end
    end
    if d and opts.enter then x, y, fl = opts.enter(d, S.me) end
    if x and S.stand(x, y, fl) then
      S.door, S.doors, NV.resume_walk = d, S.doors + 1, true
    else
      S.at_door = g
    end
    return true
  end
  env.nav_walk_start = function() S.again() end   -- (after a door: on to the target)
  NV.tkey = function() return "goal" end
  NV.tpos = function(t) return t.actor.x, t.actor.y, t.actor.z end
  NV.noroute, NV.ctrlkey_t, NV.drive_t = {}, 0, 0

  -- the prompt on the screen, after a step of the body
  function S.show()
    local d = NV.goal and NV.goal.cat == "door" and env.nav_walking and NV.goal
    if d and (S.me.x - d.x) ^ 2 + (S.me.y - d.y) ^ 2 > 125 * 125 then d = nil end
    M.popup_said = (S.up or d) and "Open" or nil
    M.popup_target_cls = S.up and "TreasureBoxBP_C" or (d and "HouseEnterTriggerBP_C" or nil)
    M.popup_target_addr = S.up and ADDR or nil
  end
  function S.look()
    local b, t = S.me, S.target and S.target.actor
    if (b.ky or 0) ~= 0 then b.fx, b.fy = 0, b.ky elseif (b.kx or 0) ~= 0 then b.fx, b.fy = b.kx, 0 end
    if S.kind == "chest" or S.kind == "item" then
      local fx, fy = b.fx or 0, b.fy or 0
      local on, off, here = false, false, (fx ~= 0 or fy ~= 0) and (not S.only or S.only(b))
      for i, q in ipairs(S.kind == "item" and Drive.ITEM or Drive.CHEST) do
        local touch = here and Drive.touch(b, fx, fy, q, t)
        if touch and not S.on[i] then on = true elseif S.on[i] and not touch then off = true end
        S.on[i] = touch
      end
      if off then S.up = false elseif on then S.up = true end
    end
    S.show()
  end

  function S.stand(x, y, floor)
    local b = Follow.stand(WB, x, y, floor)
    if not b then return nil end
    b.GetLastMovementInputVector = function(q) return { X = q.kx or 0, Y = q.ky or 0 } end
    S.me, S.on, S.up = b, {}, false
    return b
  end
  function S.place(x, y, floor)
    if NV.trail then NV.trail.pts = {} end
    return S.stand(x, y, floor)
  end
  function S.to(g)
    local person = g.kind == "person"
    S.kind = g.kind
    S.target = { cat = g.cat or (person and "npc") or (g.kind and "chest") or "marker",
      actor = { x = g.x, y = g.y, z = g.z, cls = person and "KSFieldNPCCharacter_C" or (g.kind and "TreasureBoxBP_C") or "marker",
        GetAddress = function() return ADDR end } }
    S.said, S.logged, S.at_door, S.searches, S.doors, S.door = {}, {}, nil, 0, 0, nil
    S.on, S.up = {}, false
    S.look()
    S.again(g.first)
  end
  -- (nav_walk_start's own part, the houses left to the caller)
  function S.again(first)
    local x, y, z = NV.tpos(S.target)
    NV.goal = { x = x, y = y, z = z, cat = S.target.cat, key = "goal" }
    NV.goal.chest = NV.leg_target(S.target, NV.goal.cat)
    if first then NV.goal = { x = first.x, y = first.y, z = first.z, cat = "door", key = "goal", fx = x, fy = y } end
    NV.push, NV.retries, NV.escapes, NV.last_escape, NV.approach, NV.iapproach = nil, 0, 0, nil, nil, nil
    env.nav_route_begin("walk", NV.goal.x, NV.goal.y, NV.goal.z)
  end
  -- the game's frames, 60 a second: the steering in each, the pump's tick ten times a second
  function S.run(secs)
    local rest, till = 0, S.clock + secs
    while S.clock < till do
      S.clock = S.clock + 1 / 60
      env.nav_drive()
      local b, k = S.me, S.keys
      b.kx, b.ky = (k.u and 1 or 0) - (k.d and 1 or 0), (k.r and 1 or 0) - (k.l and 1 or 0)
      local l = math.sqrt(b.kx * b.kx + b.ky * b.ky)
      if l > 0 then legs.step(b, b.kx / l, b.ky / l, 1 / 60) end
      S.look()
      if S.each then S.each(b) end
      if S.clock >= S.tick then
        S.tick, busy = S.clock + 0.0999, 0
        NV.trail_add(b.x, b.y, b.z)
        env.nav_tick()
      end
      S.clock, busy = S.clock + busy, 0
      rest = (env.nav_walking or NV.route or NV.face or NV.iapproach or NV.approach or NV.resume_walk or l > 0) and 0 or rest + 1
      if rest > 30 then return true end
    end
    return false
  end
  function S.heard(s)
    for i, q in ipairs(S.said) do if q:find(s, 1, true) then return i end end
  end
  return S
end

return Drive
