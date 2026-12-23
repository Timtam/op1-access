-- Unit test of the radar's objects (main.lua: beacon_rescan, beacon_step, M.exit_spot): what
-- sounds, from where and in which slot of the shim.
--
-- Exits (2026-12-23): they sounded from their actor's root, not from the trigger box you walk
-- into. The way from Steingrad up to the Steingrad-Höhen was 11 m off, and an exit whose root
-- lies more than a floor over or under the place where you come in through it was silent there.
-- The numbers here are the level files' own.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\radar_objects_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: radar_objects_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local function cut(pattern)
    return assert(source:match(pattern), "main.lua has no " .. pattern)
end
local function method(name) return cut("\n(" .. name:gsub("%.", "%%.") .. " = function%(.-\nend)\n") end

local clock, said, logged = 100.0, {}, {}
local me = { x = 0, y = 0, z = 82 }     -- the player (the capsule's middle, 82 over the floor)
local sources, reads = {}, 0            -- shim slot -> what sounds there; how often a box was read
local world = {}                        -- class -> its objects
local function v3(t) return { X = t[1], Y = t[2], Z = t[3] } end

local NV = {}
local M = { house_spot = function(_, x, y, z) return x, y, z end, chest_state = function(t) return t.addr and world.opened[t.addr] end,
    find_all = function(cls) return world[cls] or {} end, handle = function(o) return { o = o } end,
    handle_ok = function(h) return h ~= nil and not h.o.freed end }
local env = {
    M = M, NV = NV, math = math, string = string, table = table, ipairs = ipairs, pairs = pairs, type = type,
    tostring = tostring, pcall = pcall, os = { clock = function() return clock end },
    tr = function(s) return s end, trf = function(fmt, ...) return string.format(fmt, ...) end,
    log = function(s) logged[#logged + 1] = s end, speak = function(s) said[#said + 1] = s end,
    get_player_obj = function() return me end,
    read_actor_pos = function(o) if o and not o.freed then return o.x, o.y, o.z end end,
    npc_interesting = function(o) return o.keep ~= false, "test" end,
    shim = { AudioSetListener = function() end,
        AudioSetSource = function(i, on, x, y, z, cue) sources[i] = on and { x = x, y = y, z = z, cue = cue } or nil end },
    NAV_CLASSES = { { cls = "TreasureBoxBP_C", name = "chest" }, { cls = "LevelTrigger_C", name = "exit" },
        { cls = "HouseEnterTriggerBP_C", name = "building" }, { cls = "ShopTriggerBP_C", name = "shop" },
        { cls = "KSFieldNPCCharacter_C", name = "npc" }, { markers = true, name = "marker" } },
}
local radar = assert(load(table.concat({
    "local beacon_objs, beacon_slotof, beacon_rescan_at, beacon_rescan_say = {}, {}, nil, false",
    cut("\n(local LEVEL_THRESH = [^\n]+)\n"), cut("\n(local BEACON_RANGE   = [^\n]+)\n"),
    cut("\n(local BEACON_HARDCAP = [^\n]+)\n"), cut("\n(local CAT_CUE = [^\n]+)\n"),
    method("NV.exit_box"), method("NV.box_local"), method("M.exit_spot"),
    cut("\n(local function beacon_rescan%(%).-\nend)\n"), cut("\n(local function beacon_step%(%)[^\n]*\n.-\nend)\n"),
    "return { step = beacon_step, objs = function() return beacon_objs end,",
    "  rescan = function(say) beacon_rescan_at, beacon_rescan_say = 0, say or false; beacon_step() end,",
    "  wait = function(t) beacon_rescan_at = t end }",
}, "\n"), "=radar", "t", env))()

local addr = 0x1000
local function object(cls, x, y, z, more)
    addr = addr + 0x100
    local o = more or {}
    o.x, o.y, o.z, o.a = x, y, z or 0, addr
    o.IsValid = function() return true end
    o.GetAddress = function(s) return s.a end
    o.GetFName = function() return { ToString = function() return cls .. "_1" end } end
    world[cls] = world[cls] or {}
    table.insert(world[cls], o)
    return o
end
-- an exit as in the level's file: its root, its Trigger box (middle, half its size, yaw), its SpawnPoint
local function exit(root, box, ext, yaw, spawn)
    local a = math.rad(yaw)
    return object("LevelTrigger_C", root[1], root[2], root[3], {
        Trigger = box and { K2_GetComponentLocation = function() reads = reads + 1; return v3(box) end,
            GetScaledBoxExtent = function() return v3(ext) end,
            GetForwardVector = function() return v3({ math.cos(a), math.sin(a), 0 }) end } or nil,
        SpawnPoint = spawn and { K2_GetComponentLocation = function() return v3(spawn) end } or nil })
end
local function at(x, y, z) me.x, me.y, me.z = x, y, z; clock = clock + 0.12; radar.step() end
-- every slot sounding with a cue
local function heard(cue)
    local out = {}
    for _, s in pairs(sources) do if s.cue == cue then out[#out + 1] = s end end
    return out
end
local function near(a, b) return type(a) == "number" and math.abs(a - b) < 0.5 end

local failed, passed = 0, 0
local function test(name, fn)
    world, sources, said, logged, reads = { opened = {} }, {}, {}, {}, 0
    me.x, me.y, me.z, clock = 0, 0, 82, clock + 100
    NV.exit_boxes = {}
    M.radar_off, M.guide_on, M.beacons_hushed, M.idle_from, M.load_resay = nil, nil, nil, nil, nil
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

test("each kind of object has its sound, from where it is", function()
    object("TreasureBoxBP_C", 100, 0); object("HouseEnterTriggerBP_C", 0, 300); object("ShopTriggerBP_C", 0, -300)
    object("KSFieldNPCCharacter_C", 200, 200); object("KSFieldNPCCharacter_C", 300, 200, 0, { keep = false })
    radar.rescan()
    assert(#heard(0) == 1 and #heard(3) == 1 and #heard(4) == 1 and #heard(2) == 1, "chest, building, shop, one person")
    assert(heard(0)[1].x == 100 and heard(3)[1].y == 300 and heard(4)[1].y == -300)
end)

test("an exit sounds from the box you walk into (Steingrad's way up)", function()
    exit({ 500, 1050, 490 }, { 1600, 1050, 990 }, { 32, 250, 400 }, -180, { -80, 1070, 360 })
    at(-80, 1070, 442)
    radar.rescan()
    local s = heard(1)[1]
    assert(s and near(s.x, 1600) and near(s.y, 1070), s and string.format("(%.0f,%.0f)", s.x, s.y) or "silent")
    assert(near(s.z, 590), "from as low as its box goes: " .. s.z)
    at(1500, 1070, 1000)
    assert(near(heard(1)[1].z, 1000), "at your height once you are as high as it is")
end)

test("a long box: straight across from where you come in, not its middle, nor beyond its end", function()
    exit({ -983, -3291, 110 }, { -945, -3486, 110 }, { 32, 1200, 200 }, 90, { -1365, -2966, 110 })
    at(-1365, -2966, 192)
    radar.rescan()
    local s = heard(1)[1]
    assert(near(s.x, -1365) and near(s.y, -3486), string.format("(%.0f,%.0f)", s.x, s.y))
    world, NV.exit_boxes = { opened = {} }, {}
    exit({ -2981, -3291, 110 }, { -945, -3486, 110 }, { 32, 1200, 200 }, 90, { -2981, -2966, 110 })
    radar.rescan()
    s = heard(1)[1]
    assert(near(s.x, -2145), "the box's end: " .. s.x)
end)

test("an exit is heard where you come in through it, down a flight of stairs", function()
    exit({ 0, 600, -150 }, { 0, 600, -150 }, { 200, 50, 200 }, 0, { 0, 0, 350 })   -- (F_Desert_3_1's heights)
    at(0, 0, 432)
    radar.rescan()
    assert(#heard(1) == 1, "silent at its own spawn")
    for z = 432, -260, -20 do at(0, 300, z); assert(#heard(1) == 1, "silent on the stairs at " .. z) end
    at(0, 0, 350 + 502 + 82)
    assert(#heard(1) == 0, "heard from the floor over it")
end)

test("an exit is heard right in front of it, however far its root is over you", function()
    exit({ -200, -4600, 1050 }, { -50, -4650, 850 }, { 450, 50, 200 }, -180, { -60, -3850, 1000 })
    at(-60, -4500, 783)                             -- (the walker's goal there, D_Snow_3_1_A)
    radar.rescan()
    assert(#heard(1) == 1)
end)

test("a box that can't be read: the actor's place, a floor up and down", function()
    exit({ 500, 0, 0 }, nil, nil, 0, nil)
    radar.rescan()
    assert(near(heard(1)[1].x, 500) and heard(1)[1].z == 0)
    at(0, 0, 584)
    assert(#heard(1) == 0)
end)

test("an exit's box is read once, and never one of an exit the game has freed", function()
    local e = exit({ 500, 0, 0 }, { 700, 0, 0 }, { 50, 200, 200 }, 0, { 300, 0, 0 })
    radar.rescan()
    for _ = 1, 20 do at(0, 0, 82) end
    assert(near(heard(1)[1].x, 700) and reads == 1, reads .. " reads")
    NV.exit_boxes, reads = {}, 0
    M.handle_ok = function() return false end
    radar.rescan()
    assert(reads == 0, "read through a freed exit")
    M.handle_ok = function(h) return h ~= nil and not h.o.freed end
    e.freed = true
    at(0, 0, 82)
    assert(#heard(1) == 0)
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
