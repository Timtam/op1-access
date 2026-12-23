-- Unit test of the guide's sound (main.lua: M.GUIDE_CUE, NV.guide_cue, NV.guide_begin, with the
-- walk's start, the passages' plan and the minimap's markers that lead there). The user
-- (2026-12-23): "wenn ich einen Weg suche mit Shift + Backspace, wird immer das Türgeräusch
-- abgespielt, ganz egal, wohin ich eigentlich laufe." The sound came from the leg's goal: for
-- everything in a house its door's, for every map marker the exit's. The log of the evening
-- before: guided to a building, to a hidden item (a marker) and to an inn inside a house --
-- three times a door. Now the target's own sound leads all the way.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\guide_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: guide_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()

local clock, said, logged = 100.0, {}, {}
local me = { x = 0, y = 0, z = 0 }            -- the player
local begun = nil                             -- what the router was asked for (nav_route_begin)
local sources = {}                            -- shim slot -> the last AudioSetSource there
local pings = {}                              -- shim slot -> its own ping rate (AudioSetPings)
local doors = {}                              -- target key -> { door, how, pdoor } (M.house_door_for)
local CH = { chest = 0, exit = 1, npc = 14, building = 3, shop = 4, marker = 13 }

local NV, M = {}, { cat_word = function(n) return n end, level_id = function() return 7 end,
    map_id = function() return "area" end, handle_ok = function() return true end }
local env = {
    NV = NV, M = M, math = math, string = string, table = table, ipairs = ipairs, pairs = pairs, type = type,
    tostring = tostring, pcall = pcall, os = { clock = function() return clock end },
    N_ = function(s) return s end, tr = function(s) return s end,
    trf = function(fmt, ...) return string.format(fmt, ...) end,
    trn = function(one, many, n, ...) return string.format(n == 1 and one or many, n, ...) end,
    log = function(s) logged[#logged + 1] = s end,
    speak = function(s) said[#said + 1] = s end,
    shim = { AudioSetSource = function(i, on, x, y, z, cue)
            sources[i] = on and { x = x, y = y, z = z, cue = cue } or nil
            if not on then pings[i] = nil end    -- (as the shim does)
        end,
        AudioSetPings = function(i, far, slowest) pings[i] = { far, slowest } end,
        AudioSetOcclusion = function() end, AudioSetSourcePath = function() end, KeyEvent = function() end,
        NpcName = function(a) return a == 0x3000 and "Byron" or nil end },
    get_player_obj = function() return me end,
    read_actor_pos = function(o) return o.x, o.y, o.z end,
    BEACON_HARDCAP = 28, LEVEL_THRESH = 250, world_susp = false, nav_walking = false,
    nav_find_path = function() return nil end,          -- (the game has no navmesh)
    nav_route_begin = function(mode, x, y, z) begun = { mode = mode, x = x, y = y, z = z } end,
    nav_walk_stop = function() end, nav_announce = function() end, NAV_CLASSES = { { name = "chest" } },
    nav_target = function() return NV.list[NV.idx] end,
    line_blocked = function() return true, false end, NV_TRACE = "pawn",
}
local function run(code, name)
    assert(load(code, "=" .. name, "t", env))()
end
local function grab(name, islocal)
    local pat = islocal and ("local (function " .. name .. "%(.-\nend)\n")
        or ("\n(" .. name:gsub("%.", "%%.") .. " = function%(.-\nend)\n")
    run(assert(source:match(pat), "no " .. name .. " in main.lua"), name)
end
run(assert(source:match("\n(M%.GUIDE_CUE = %b{})"), "no M.GUIDE_CUE"), "GUIDE_CUE")
run(assert(source:match("\n(M%.GUIDE_SLOT = [^\n]+)\n"), "no M.GUIDE_SLOT"), "GUIDE_SLOT")
run(assert(source:match("\n(NV%.GUIDE_REACH, [^\n]+)\n"), "no NV.GUIDE_REACH"), "GUIDE_REACH")
run(assert(source:match("\n(NV%.GUIDE_PINGS = [^\n]+)\n"), "no NV.GUIDE_PINGS"), "GUIDE_PINGS")
for _, n in ipairs({ "CHEST_BOXES", "ITEM_BOXES", "PERSON_LEG_UP" }) do
    run(assert(source:match("\n(NV%." .. n .. " = [^\n]+)\n"), "no NV." .. n), n)
end
for _, n in ipairs({ "NV.guide_cue", "NV.guide_begin", "NV.guide_stop", "NV.guide_arrived", "NV.seg_dist",
    "NV.boxes_of", "NV.open_ahead", "NV.open_face", "NV.opens_from", "NV.opens_here", "NV.at_goal",
    "NV.guide_tick", "NV.via_begin", "NV.via_step", "NV.via_leg", "NV.via_final", "NV.via_resume",
    "NV.resume_index", "NV.resume_paused", "M.minimap_markers" }) do grab(n) end
grab("nav_walk_begin_path", true)
grab("nav_walk_start", true)

-- what the walk's start asks around it
NV.tpos = function(t) return t.x, t.y, t.z end
NV.tkey = function(t) return t.key end
NV.leg_target = function(_, cat) return cat == "chest" end
NV.is_stepin = function() return false end
NV.list_stale = function() return false end
NV.list_refresh = function() return false end
NV.target_in_house = function() return nil end
NV.walked_in_here = function() return false end
NV.door_leg_near = function() return true end
NV.walk_in_first = function() return false end
NV.is_noroute = function() return false end
NV.path_event = function() return nil end
NV.goal_level = function() return true end
NV.final_of = function(g) return g.x, g.y end
NV.route_begin = env.nav_route_begin
NV.noroute, NV.ATDOOR, NV.VIA_TIME, NV.VIA_TRIES, NV.sel_n = {}, 120, 60, 2, 0
M.house_door_for = function(ox)
    local d = doors[ox]
    if d then return d.door, d.how, d.pdoor end
    return nil
end
M.door_pos = function(o) return o.x, o.y, o.z end

local function reset()
    said, logged, sources, doors, begun = {}, {}, {}, {}, nil
    me.x, me.y, me.z = 0, 0, 0
    NV.list, NV.idx, NV.guide, NV.guide_req, NV.via, NV.via_job, NV.route, NV.paused = {}, 1, nil, nil, nil, nil, nil, nil
    NV.goal, NV.sel_n = nil, 0
    M.guide_on, M.popup_said, M.jump_t = nil, nil, nil
    env.nav_walking = false
end
-- the target picked in the list, and the key pressed (Shift+Backspace: guide = true)
local function pick(t) NV.list, NV.idx = { t }, 1 end
local function press(guide) clock = clock + 10; env.nav_walk_start(true, guide) end
-- the router found the way it was asked for: a path of two legs
local function routed()
    assert(begun, "the router was asked for a way")
    local b = begun
    begun = nil
    env.nav_walk_begin_path({ { x = me.x, y = me.y }, { x = b.x / 2, y = b.y / 2 }, { x = b.x, y = b.y, z = b.z } },
        "traced route")
end
local function sounding()
    NV.guide_tick()
    local s = sources[M.GUIDE_SLOT]
    return s and s.cue
end
local function guided(t, want, what)
    pick(t)
    press(true)
    routed()
    local cue = sounding()
    if cue ~= want then
        error(string.format("%s: sound %s, expected %s", what or t.cat, tostring(cue), tostring(want)), 2)
    end
end

local failed, passed = 0, 0
local function test(name, fn)
    reset()
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

test("each kind of target has its own sound, none twice", function()
    for kind, cue in pairs(CH) do assert(M.GUIDE_CUE[kind] == cue, kind) end
    local seen = {}
    for kind, cue in pairs(M.GUIDE_CUE) do
        assert(not seen[cue], kind .. " sounds like " .. tostring(seen[cue]))
        seen[cue] = kind
    end
end)

test("straight to a target: its sound", function()
    guided({ cat = "chest", key = "c", x = 800, y = 100, z = 0 }, CH.chest)
    reset(); guided({ cat = "npc", key = "n", x = 800, y = 100, z = 0 }, CH.npc)
    reset(); guided({ cat = "shop", key = "s", x = 800, y = 100, z = 0 }, CH.shop)
    reset(); guided({ cat = "exit", key = "e", x = 800, y = 100, z = 0 }, CH.exit)
    reset(); guided({ cat = "building", key = "b", x = 800, y = 100, z = 0 }, CH.building)
end)

-- (2026-12-23: 226 before a chest its box is in reach already, NV.CHEST_BOXES)
test("a chest: there as soon as the game offers to open it", function()
    M.tr_native = true
    guided({ cat = "chest", key = "c", x = 900, y = 0, z = 0 }, CH.chest)
    me.x = 640
    NV.guide_tick()
    assert(NV.guide, "there 260 before it")
    me.x = 680
    NV.guide_tick()
    M.tr_native = nil
    assert(not NV.guide and said[#said] == "Arrived", "still guided 220 before it: " .. tostring(said[#said]))
end)

local door = { x = 500, y = -300, z = 0 }
function door:GetAddress() return 0x9000 end

test("a target in a house: its own sound to the door, not the door's (the inn of the log)", function()
    doors[900] = { door = door, how = "room" }
    guided({ cat = "shop", key = "inn", name = "Gasthaus", x = 900, y = -300, z = 0 }, CH.shop, "the inn")
    assert(NV.goal.cat == "door" and NV.goal.x == 500, "the leg goes to the door")
    assert(said[1]:find("inside a building", 1, true), said[1])
    assert(logged[#logged]:find("cat=door sound=shop", 1, true), logged[#logged])
    -- ...and once the door is open, on to the counter with the same sound
    NV.guide_stop(nil)
    doors[900] = { how = "same" }
    press(true); routed()
    assert(NV.goal.cat == "shop" and sounding() == CH.shop, "inside")
    reset()
    doors[900] = { door = door, how = "room" }
    guided({ cat = "chest", key = "c", x = 900, y = -300, z = 0 }, CH.chest, "a chest in a house")
    reset()
    doors[900] = { door = door, how = "room" }
    guided({ cat = "npc", key = "n", name = "Mercedes", x = 900, y = -300, z = 0 }, CH.npc, "a person in a house")
end)

test("out of the house you are in: the target's sound to the door", function()
    doors[2000] = { pdoor = door }
    guided({ cat = "exit", key = "e", x = 2000, y = 0, z = 0 }, CH.exit)
    assert(NV.goal.cat == "door" and said[1]:find("Leaving the building first", 1, true), said[1])
end)

-- (2026-12-23, the user on their marker.flac: "du kannst sie auch generell für markierungen
-- benutzen" -- for some hours a marked person had sounded like a person, a hidden item like a chest)
test("a map marker: the bell, whatever it is on", function()
    guided({ cat = "marker", key = "m", x = 800, y = 0, z = 0 }, CH.marker, "a save point, a hidden item")
    reset(); guided({ cat = "marker", walkcat = "exit", key = "m", x = 800, y = 0, z = 0 }, CH.marker, "an exit")
    reset(); guided({ cat = "marker", walkcat = "event", key = "m", x = 800, y = 0, z = 0 }, CH.marker, "a boss fight")
    reset()
    doors[900] = { door = door, how = "room" }
    guided({ cat = "marker", key = "m", name = "Byron, side story", x = 900, y = -300, z = 0 }, CH.marker, "a person in a house")
end)

test("plain Backspace walks, without a sound", function()
    pick({ cat = "chest", key = "c", x = 800, y = 0, z = 0 })
    press(nil); routed()
    assert(env.nav_walking and not NV.guide and not sources[M.GUIDE_SLOT], "a walk")
end)

-- a level of two parts: the way to the target goes through one passage
local function parts()
    local P = { a = "B0", name = "B0", x = 1000, y = 0, z = 0, h = 1, arr = { x = 5000, y = 0 } }
    NV.passages = function() return { P } end
    NV.via_plan = function() return { path = { P }, n = 1 } end
    NV.via_tick = function() return true end
    NV.noroute.c = { parts = true, x = 0, y = 0, z = 0 }
    NV.is_noroute = function() return true end
    return P
end
local function no_parts() NV.noroute, NV.is_noroute = {}, function() return false end end

test("through a passage of the level: the target's sound to the passage and after it", function()
    parts()
    pick({ cat = "chest", key = "c", x = 6000, y = 0, z = 0 })
    press(true)
    assert(NV.via_job, "a way through the passages is searched")
    NV.via_step()
    assert(NV.goal.cat == "exit" and NV.goal.via, "the leg goes to the passage")
    routed()
    assert(sounding() == CH.chest, "to the passage")
    NV.guide_stop(nil)
    me.x = 5000
    NV.via.step = 2
    NV.via_leg()
    assert(NV.goal.cat == "chest" and not NV.via, "the last leg")
    routed()
    assert(sounding() == CH.chest, "to the chest")
    no_parts()
end)

test("a plan stopped on the way goes on as the key now says: guided or walked", function()
    parts()
    pick({ cat = "chest", key = "c", x = 6000, y = 0, z = 0 })
    press(nil)                        -- begun as a walk
    NV.via_step(); routed()
    assert(env.nav_walking and not NV.guide, "walking")
    env.nav_walking = false           -- (stopped)
    press(true); routed()
    assert(NV.guide and not env.nav_walking and sounding() == CH.chest, "Shift+Backspace guides on, with the chest's sound")
    press(true)                       -- (stops the guide)
    assert(not NV.guide and NV.via, "stopped, the plan kept")
    press(nil); routed()
    assert(env.nav_walking and not NV.guide, "Backspace walks on")
    no_parts()
end)

test("off the route: planned again with the same sound", function()
    doors[900] = { door = door, how = "room" }
    guided({ cat = "shop", key = "inn", name = "Gasthaus", x = 900, y = -300, z = 0 }, CH.shop)
    me.x, me.y = -900, 900
    NV.guide_tick()
    clock = clock + NV.GUIDE_OFF_T + 0.1
    NV.guide_tick()
    routed()
    assert(sounding() == CH.shop, "again the shop's")
end)

test("a long straight leg: heard from 10 m off in its direction, then where it ends", function()
    pick({ cat = "chest", key = "c", x = 3800, y = 0, z = 0 })
    press(true)
    begun = nil
    env.nav_walk_begin_path({ { x = 0, y = 0 }, { x = 2280, y = 3040, z = 400 }, { x = 3800, y = 0 } }, "traced route")
    NV.guide_tick()
    local s = sources[M.GUIDE_SLOT]              -- (3800 away, 3:4, 490 up: at the walker's height)
    assert(math.abs(s.x - 600) < 0.01 and math.abs(s.y - 800) < 0.01, string.format("(%.1f,%.1f)", s.x, s.y))
    assert(math.abs(s.z - 490 * 1000 / 3800) < 0.01, "as steep as the way there: " .. s.z)
    me.x, me.y = 1800, 2400                      -- 800 before its end: the sound is there
    NV.guide_tick()
    s = sources[M.GUIDE_SLOT]
    assert(s.x == 2280 and s.y == 3040 and s.z == 490, string.format("(%.1f,%.1f,%.1f)", s.x, s.y, s.z))
    assert(NV.GUIDE_FAR <= 1250, "within the radar's range, well before its sounds fade out")
end)

-- (the radar's places ping rarely from a few metres off; the guide you steer by, so its slot
-- has a pace of its own -- again after a pause, which mutes every slot)
test("the guide pings often however far, also after a pause; an older shim does without", function()
    pick({ cat = "chest", key = "c", x = 900, y = 0, z = 0 })
    press(true)
    begun = nil
    env.nav_walk_begin_path({ { x = 0, y = 0 }, { x = 900, y = 0 } }, "traced route")
    NV.guide_tick()
    local p = pings[M.GUIDE_SLOT]
    assert(p and p[1] == NV.GUIDE_FAR and p[2] > 0.5 and p[2] < 1, "no pace of its own")
    env.shim.AudioSetSource(M.GUIDE_SLOT, false, 0, 0, 0, 0)
    assert(not pings[M.GUIDE_SLOT])
    NV.guide_tick()
    assert(sources[M.GUIDE_SLOT] and pings[M.GUIDE_SLOT], "lost after a pause")
    local set = env.shim.AudioSetPings
    env.shim.AudioSetPings = nil
    NV.guide_tick()
    env.shim.AudioSetPings = set
    assert(sources[M.GUIDE_SLOT], "silent with an older shim")
end)

-- the minimap: one icon of each kind, on an actor
test("the minimap's markers tell the radar which are chests and exits", function()
    local function actor(name, a, x) return { name = name, a = a, x = x, y = 0, z = 0,
        IsValid = function() return true end, GetAddress = function(s) return s.a end,
        GetFName = function(s) return { ToString = function() return s.name end } end,
        GetFullName = function(s) return s.name end } end
    local book = actor("KSFieldNPCCharacter_C_1", 0x1000, 100)
    local chest = actor("TreasureBoxBP_C_1", 0x2000, 200)
    local byron = actor("KSFieldNPCCharacter_C_2", 0x3000, 300)
    local way = actor("LevelTrigger_1", 0x4000, 400)
    local spot = actor("EventTriggerBP_C_1", 0x5000, 500)
    local byclass = { KSFieldNPCCharacter_C = { book, byron }, TreasureBoxBP_C = { chest }, LevelTrigger_C = { way },
        EventTriggerBP_C = { spot } }
    local icons = { { 16, "KSFieldNPCCharacter_C_1", 100 }, { 5, "None", 201 }, { 7, "KSFieldNPCCharacter_C_2", 300 },
        { 14, "None", 400 }, { 6, "EventTriggerBP_C_1", 500 }, { 6, "KSFieldNPCCharacter_C_2", 300 }, { 5, "None", 9000 } }
    M.get_radarmap = function()
        return { RadarIconList = { ForEach = function(_, fn)
            for i, ic in ipairs(icons) do
                local w = { IsValid = function() return true end, IsGreen = true, IconParam = { IconType = ic[1],
                    IsVisibility = true, RegistObjectName = { ToString = function() return ic[2] end },
                    Position = { X = ic[3], Y = 0 }, NextFieldName = { ToString = function() return "" end } } }
                fn(i, { get = function() return w end })
            end
        end } }
    end
    M.find_all = function(cls) return byclass[cls] end
    M.MARKER_SKIP, M.MARKER_KIND = {}, { [5] = "hidden item", [6] = "objective", [7] = "side story", [16] = "save point" }
    M.event_markers = function(o) return o end
    M.emotion_markers = function(o) return o end
    M.exit_dest = function() return nil end
    M.passage_label = function() return nil end
    M.exit_box_dist = nil
    local out = M.minimap_markers(0)
    local want = { "nil", "chest", "nil", "exit", "nil", "nil", "nil" }   -- (the last one lies on nothing)
    assert(#out == #want, #out .. " markers")
    for i, m in ipairs(out) do
        assert(tostring(m.on) == want[i], string.format("%s: on %s, expected %s", m.label, tostring(m.on), want[i]))
    end
    assert(out[2].actor == chest and out[4].actor == way and not out[7].actor and out[7].x == 9000)
    assert(out[3].label == "Byron, side story", out[3].label)
    assert(out[5].walkcat == "event" and out[4].walkcat == "exit", "walked into")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
