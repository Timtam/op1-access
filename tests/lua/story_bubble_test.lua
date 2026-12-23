-- Unit test of the story bubbles (main.lua: M.npc_emotion, M.bubble_people, M.bubble_label,
-- M.emotion_markers, M.fa_kept, M.marker_watch). A player's report (2026-12-13, Stillschnee,
-- Primrose: "Jemand anlocken, der Oren umstimmen kann."): the tavern keeper wore the story's
-- bubble, the marker list had only Oren and the save point. A person marked by the story
-- wears the bubble eMAIN_MISSION (15) or eSUB_MISSION (16) in PlayEmotionType (@0x930) and
-- has no minimap icon.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\story_bubble_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: story_bubble_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()

-- the world the functions see: memory (address -> PlayEmotionType), people, the clock
local mem, clock, said, logged = {}, 100.0, {}, {}
local M = {
    MW = { seen = nil, area = nil, t = 0, pend = {}, gpend = {}, gonekeys = {} },
    MW_KINDS = { [5] = true, [6] = true, [7] = true, [14] = true, [17] = true },
    MW_GONE_SAY = { [6] = true, [7] = true, [17] = true },
    MARKER_KIND = { [6] = "objective", [7] = "side story", [16] = "save point" },
    fa_cache = {},
    area_said = "Stillschnee",
}
local env = {
    M = M, math = math, string = string, table = table, ipairs = ipairs, pairs = pairs,
    type = type, tostring = tostring, pcall = pcall, os = { clock = function() return clock end },
    N_ = function(s) return s end, tr = function(s) return s end,
    trf = function(fmt, ...) return string.format(fmt, ...) end,
    log = function(s) logged[#logged + 1] = s end,
    speak = function(s) said[#said + 1] = s end,
    shim = { Peek = function(a, kind)
        assert(kind == "i32", "an int")
        local base = a - 0x930
        return mem[base]
    end },
    read_actor_pos = function(o) return o.x, o.y, o.z end,
    beacon_on = false,
}
local function grab(name)
    local pat = "(" .. name:gsub("%.", "%%.") .. " = function%(.-\nend)\n"
    local fn = source:match(pat)
    assert(fn, "no " .. name .. " in main.lua")
    assert(load(fn, "=" .. name, "t", env))()
end
assert(load(assert(source:match("(M%.EMOTION_OFF = 0x%x+)\n"), "no M.EMOTION_OFF"), "=off", "t", env))()
assert(load(assert(source:match("(M%.EMOTION_KIND = %b{})"), "no M.EMOTION_KIND"), "=kind", "t", env))()
assert(load(assert(source:match("\n(M%.MARKER_SKIP = %b{})"), "no M.MARKER_SKIP"), "=skip", "t", env))()
for _, n in ipairs({ "M.npc_emotion", "M.bubble_people", "M.bubble_label", "M.emotion_markers",
                     "M.fa_kept", "M.marker_watch" }) do grab(n) end

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

-- a person: an object with an address, a place, a name and a bubble
local names = {}
local function person(addr, uniq, nm, em, x, y)
    local o = { addr = addr, NPCUniqID = uniq, x = x, y = y, z = 250 }
    function o:GetAddress() return self.addr end
    function o:GetFName() return { ToString = function() return "KSFieldNPCCharacter_C_" .. uniq end } end
    names[addr] = nm
    mem[addr] = em
    return o
end
-- (M.resolve_name, not NV's: NV is local to the navigator's block in main.lua, and the
-- environment here has no NV, so a label reading it finds no name, as in the game)
M.resolve_name = function(o) return names[o.addr] end

local keeper = person(0x1000, 481, "Wirtshaus-Wirt", 8, -1347, 372)
local oren = person(0x2000, 477, "Oren", 15, -1370, 1500)
local dancer = person(0x3000, 476, "Tänzerin", 16, 200, 300)
local stranger = person(0x4000, 999, "???", 15, 500, 500)
local folk = person(0x5000, 478, "Dörfler", -1, 0, 0)
local people = { keeper, oren, dancer, stranger, folk }

test("the bubble is read at +0x930", function()
    assert(M.npc_emotion(0x2000) == 15)
    assert(M.npc_emotion(0x5000) == -1)
    assert(M.npc_emotion(0) == nil and M.npc_emotion(nil) == nil)
end)

test("the marker list: people with a story bubble, not one pinned to an icon twice", function()
    M.find_all = function(cls) assert(cls == "KSFieldNPCCharacter_C"); return people end
    mem[0x1000] = 15   -- the keeper wears the main story's bubble
    local out = M.emotion_markers({ { actor = oren, x = oren.x, y = oren.y, z = 250, label = "Oren, objective" } })
    local labels = {}
    for _, m in ipairs(out) do labels[#labels + 1] = m.label end
    local s = table.concat(labels, " | ")
    assert(s == "Oren, objective | Wirtshaus-Wirt, main story | Tänzerin, side story | main story", s)
    assert(out[2].actor == keeper and out[2].x == -1347 and out[2].z == 250, "the keeper's place")
    assert(out[2].walkcat == nil, "walked to like a person")
    mem[0x1000] = 8
end)

test("the bubbles' counts are logged once, again when they change", function()
    for i = #logged, 1, -1 do logged[i] = nil end
    M.emo_sig = nil
    M.bubble_people(people)
    M.bubble_people(people)
    local n = 0
    for _, l in ipairs(logged) do if l:find("^MARKER bubbles") then n = n + 1 end end
    assert(n == 1, "logged " .. n .. " times")
    assert(logged[1] == "MARKER bubbles of 5 people: -1x1 15x2 16x1 8x1", logged[1])
end)

test("without the shim's reads no markers are made up", function()
    local peek = env.shim.Peek
    env.shim.Peek = nil
    local out = M.emotion_markers({})
    env.shim.Peek = peek
    assert(#out == 0)
end)

-- the kept list of people (M.fa_kept): the watch never scans for them itself
local level = 145
M.level_id = function() return level end
M.handle_ok = function(h) return h.ok end
local function keep(list)
    local hs = {}
    for i = 1, #list do hs[i] = { ok = true } end
    M.fa_cache["KSFieldNPCCharacter_C"] = { key = level, t = clock, hs = hs, list = list }
end

test("M.fa_kept: only this level's list, only the objects still alive", function()
    M.fa_cache = {}
    assert(M.fa_kept("KSFieldNPCCharacter_C") == nil)
    keep({ keeper, oren })
    M.fa_cache["KSFieldNPCCharacter_C"].hs[2].ok = false
    local k = M.fa_kept("KSFieldNPCCharacter_C")
    assert(#k == 1 and k[1] == keeper)
    level = 146
    assert(M.fa_kept("KSFieldNPCCharacter_C") == nil, "another level's list")
    level = 145
    M.fa_cache = {}
end)

-- the minimap: Oren's objective icon
local icons = { { type = 6, x = -1370, y = 1500, reg = "KSFieldNPCCharacter_C_33" } }
local rm = { RadarIconList = { ForEach = function(self, fn)
    for i, ic in ipairs(icons) do
        local w = { IsGreen = ic.green or false, IconParam = { IconType = ic.type, IsVisibility = not ic.hidden,
            Position = { X = ic.x, Y = ic.y }, RegistObjectName = { ToString = function() return ic.reg or "None" end } } }
        function w:IsValid() return true end
        fn(i, { get = function() return w end })
    end
end } }
M.get_radarmap = function() return rm end
M.nav_dir = function() return "up left" end
local function check(dt)
    clock = clock + (dt or 2.1)
    M.marker_watch(-1590, 266)
end
local function clear() for i = #said, 1, -1 do said[i] = nil end end

test("arriving: the bubbles there when the first list comes are no news", function()
    M.fa_cache = {}
    check()                   -- the first check: settles (nothing known yet), no list of people
    check()
    keep(people)              -- the radar's rescan made the list a minute later
    check()
    check()
    check()
    assert(#said == 0, "said: " .. table.concat(said, " / "))
end)

test("a scene puts the bubble on the keeper: said with his name", function()
    clear()
    M.fa_cache = {}           -- (a scene drops the kept lists)
    mem[0x1000] = 15
    check(20)                 -- after the scene: no list yet, the bubbles stay as they were
    keep(people)              -- made again
    check()                   -- first seen
    assert(#said == 0, "said at once: " .. table.concat(said, " / "))
    check()                   -- still there: said
    assert(#said == 1 and said[1] == "New marker: Wirtshaus-Wirt, main story, up left, 265", tostring(said[1]))
    assert(M.marker_change_t == clock, "the marker list is stale now")
    check()
    assert(#said == 1, "said once")
end)

test("no list of people for a while: the bubbles aren't gone", function()
    clear()
    for i = #logged, 1, -1 do logged[i] = nil end
    M.fa_cache = {}
    check()
    check()
    check(10)
    keep(people)
    check()
    for _, l in ipairs(logged) do assert(not l:find("^MARKER gone"), l) end
    assert(#said == 0, "said: " .. table.concat(said, " / "))
end)

test("a bubble taken away (the keeper lured): not said, the list stale", function()
    clear()
    for i = #logged, 1, -1 do logged[i] = nil end
    mem[0x1000] = 8
    local t0 = M.marker_change_t
    check()
    check()
    assert(#said == 0, "said: " .. table.concat(said, " / "))
    local gone = false
    for _, l in ipairs(logged) do if l:find("^MARKER gone: 115|481 %(not said%)") then gone = true end end
    assert(gone, "logged as gone: " .. table.concat(logged, " / "))
    assert(M.marker_change_t > t0, "the marker list is stale now")
end)

test("the same bubble back again is no news", function()
    clear()
    mem[0x1000] = 15
    check()
    check()
    assert(#said == 0, "said: " .. table.concat(said, " / "))
end)

test("another level: its bubbles there at the first list are no news", function()
    clear()
    level = 146
    M.fa_cache = {}
    check()
    check()
    keep(people)
    mem[0x5000] = 16          -- (a side story's bubble on someone new, there when you came)
    check()
    check()
    check()
    assert(#said == 0, "said: " .. table.concat(said, " / "))
end)

-- THE RADAR'S BELLS (M.beacon_marks, 2026-12-23: the markers ring on the radar) follow what the
-- watch sees: made anew as soon as something the marker list takes comes or goes, and only then
local made = 0
M.beacon_marks = function() made = made + 1 end
local function bells(what, want)
    made = 0
    check()
    assert(made == want, string.format("%s: made %d times, expected %d", what, made, want))
end

test("the radar's bells follow the icons, also those the watch doesn't speak of", function()
    keep(people)
    check()
    bells("nothing new", 0)
    icons[2] = { type = 16, x = 10, y = 20 }
    bells("a save point's icon", 1)
    bells("still there", 0)
    icons[2].hidden = true
    bells("hidden on the map", 1)
    icons[2] = { type = 15, x = 500, y = 600 }
    bells("an exit that isn't green", 0)
    icons[2].green = true
    bells("green: the way to the objective", 1)
    icons[2] = nil
    bells("gone", 1)
    for t in pairs(M.MARKER_SKIP) do
        icons[2] = { type = t, x = 700, y = 800 }
        bells("type " .. t .. ", which the marker list leaves out", 0)
    end
    icons[2] = nil
end)

test("the radar's bells follow the bubbles, and stay while the list of people is missing", function()
    local em = mem[0x1000]
    mem[0x1000] = 8
    bells("the keeper's bubble gone", 1)
    mem[0x1000] = 15
    bells("back", 1)
    M.fa_cache = {}
    bells("no list of people", 0)
    keep(people)
    bells("the list again", 0)
    mem[0x1000] = em
end)

test("a rescan on its way makes the bells itself; after it one more look", function()
    env.beacon_rescan_at = clock + 5
    icons[2] = { type = 16, x = 10, y = 20 }
    bells("a new icon with a rescan pending", 0)
    env.beacon_rescan_at, M.MW.marks = nil, nil      -- (beacon_rescan)
    bells("the rescan done", 1)
    bells("looked again", 0)
    icons[2] = nil
    bells("gone", 1)
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
