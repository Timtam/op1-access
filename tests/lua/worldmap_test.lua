-- Unit test of the world map's search and lists (main.lua, M.wm_type, M.wm_lists; user request
-- 2026-12-23: 114 places by then, "if I type 'no', do I find Nordkamp?"): what the letters
-- find, whatever the keyboard's layout, what is said, when a new word begins, what Home / End
-- go through, and above all when the letters are the search's and when the game's.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\worldmap_test.lua scripts\Mods\OP1Access\Scripts\main.lua <temp dir>
local main_path = assert(arg[1], "usage: worldmap_test.lua <main.lua> <temp dir>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local function cut(what, pattern) return (assert(source:match(pattern), "main.lua has no " .. what)) end
local map = cut("world map", "\n(M%.WM = { list = nil.-)\n%-%- ROUTE FINDER")
local keypoll = cut("key polling", "\n(M%.key_poll = function%(%).-\nend)\n")

local fails, n = 0, 0
local function test(name, fn)
    n = n + 1
    local ok, err = pcall(fn)
    if not ok then fails = fails + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

-- the map seen from Stillschnee: { name, kind, region, x, y, more }
local PLACES = {
    { "Stillschnee", "T", "Frostland", -10, -355, { here = true } },
    { "Pfad zum Weißwald", "F", "Frostland", -30, -420 },
    { "Weg zum Obsidiansalon", "F", "Frostland", 70, -370 },
    { "Nördliche Wildnis von Flammhuld", "F", "Frostland", -10, -260 },
    { "Schrein des Flammenträgers", "D", "Frostland", -110, -375 },
    { "Der Weißwald", "D", "Frostland", 20, -465 },
    { "Obsidiansalon", "D", "Frostland", 105, -430 },
    { "Raureif-Grotte", "D", "Frostland", -155, -330 },
    { "Flammhuld", "T", "Frostland", -30, -140 },
    { "Nordkamp", "T", "Frostland", -120, -575, { dest = true, unreached = true, recs = { "Therion, chapter 4, level 45" } } },
    { "Südliche Wildnis von Nordkamp", "F", "Frostland", -30, -505 },
    { "Atlasdamm", "T", "Flachland", 230, -60 },
    { "Nördliche Atlasdamm-Ebenen", "F", "Flachland", 107, -140 },
    { "Goldstade", "T", "Küstenland", 940, 170 },
    { "Westlicher Goldstade-Strand", "F", "Küstenland", 860, 150 },
    { "Großehude", "T", "Küstenland", 700, 420, { dest = true, unreached = true, recs = { "Tressa, chapter 4, level 45" } } },
    { "Grotte am Meer", "D", "Küstenland", 990, 260 },
    { "Yvons Geburtsort", "D", "Hochland", 520, 640 },
    { "Steingrad", "T", "Hochland", 480, 600 },
    { "Nord-Pflastersten-Kluft", "F", "Hochland", 420, 520 },
    { "Stromfurt", "T", "Flussland", -840, 480, { dest = true, unreached = true } },
    { "Höhle von Rhiyo", "D", "Flussland", -700, 260 },
    { "Maiya-Höhlen", "D", "Küstenland", 620, 120 },
    { "S'warkii", "T", "Waldland", -620, -160 },
    { "Nördlicher S'warkii-Weg", "F", "Waldland", -600, -200 },
    { "Unterirdisches Studierzimmer", "D", "Flachland", 250, -80 },
    { "Marsalim", "T", "Sonnenland", 200, 700, { visible = false } },
    { "Riviraforst", "D", "Flussland", -760, 300 },
}
local REGIONS = { "Frostland", "Flachland", "Küstenland", "Hochland", "Sonnenland", "Flussland", "Klippenland", "Waldland" }

local function setup(places)
    places = places or PLACES
    local T = { now = 100, said = {}, asked = {}, moves = {}, screen = "MainMenuWidget_C", label = "Stillschnee", region = "Frostland" }
    local wm = { IsFocus = true, WorldMapState = 0, CursorPosition = { X = -10, Y = -355 }, MoveStartPos = {}, MoveTargetPos = {},
        MoveTargetPosMoveTime = 0.3, MoveTargetPosMoveNowTime = 0.3 }
    T.wm = wm
    wm.IsVisible = function() return T.visible ~= false end
    local function text(get) return { GetText = function() return { ToString = function() return get() end } end } end
    wm.WorldMapAreaLabel = { TextAreaName = text(function() return T.label end), TextRegionName = text(function() return T.region end),
        IsUnreached = false, GetAddress = function() return 0 end }
    wm.IconList = { ForEach = function(_, fn)
        for i, p in ipairs(places) do
            fn(i, { get = function() return { p = p, i = i, IsValid = function() return true end } end })
        end
    end }
    local function tr(s) return s end
    local function trf(s, ...) return string.format(s, ...) end
    local M = { explore_now = false, scene = {} }
    M.kept = function() return nil end
    M.gt_label = function(l) return REGIONS[tonumber(l:match("(%d+)$")) + 1] end
    M.get_active_screen = function() return {}, T.screen end
    M.mainmenu_reannounce = function() end
    M.say_item = function(s) T.said[#T.said + 1] = s end
    M.town_events = function() return {} end
    local shim = { TypeCapture = function(on) T.asked[#T.asked + 1] = on end }
    T.shim = shim
    assert(load("local M, shim, speak, tr, trf, N_, log, os, scene_widgets, nav_keys = ...\n" .. map, "=main.lua (world map)"))(
        M, shim, function(s) T.said[#T.said + 1] = s end, tr, trf, tr, function() end, { clock = function() return T.now end }, {}, {})
    M.wm_find = function() if not T.gone then return wm end end
    M.wm_icon_info = function(icon)
        local p = icon.p
        local e = { name = p[1], row = string.format("eMAP_%s_x_%d", p[2], icon.i), region = p[3], x = p[4], y = p[5], recs = {},
            what = ({ T = "town", D = "dungeon", F = "path" })[p[2]] }
        for k, v in pairs(p[6] or {}) do e[k] = v end
        return e
    end
    T.M, T.WM = M, M.WM
    T.last = function() return T.said[#T.said] end
    T.poll = function(dt) T.now = T.now + (dt or 0.05); M.poll_worldmap() end
    -- one frame of the game's own cursor move (WorldMap_C, UpdateMoveTargetPos)
    T.frame = function(dt)
        if not wm.MoveTargetPosRequest then return end
        if wm.MoveTargetPosMoveNowTime + dt > wm.MoveTargetPosMoveTime then
            wm.MoveTargetPosMoveNowTime, wm.MoveTargetPosRequest = wm.MoveTargetPosMoveTime, false
        else
            wm.MoveTargetPosMoveNowTime = wm.MoveTargetPosMoveNowTime + dt
        end
        local part = wm.MoveTargetPosMoveNowTime / wm.MoveTargetPosMoveTime
        for _, a in ipairs({ "X", "Y" }) do
            wm.CursorPosition[a] = wm.MoveStartPos[a] + (wm.MoveTargetPos[a] - wm.MoveStartPos[a]) * part
        end
    end
    -- the player moves the cursor there with the arrow keys: only then does the name plate follow
    T.walk = function(name)
        for _, p in ipairs(places) do
            if p[1] == name then T.label, T.region, wm.CursorPosition = p[1], p[3], { X = p[4], Y = p[5] } end
        end
        T.poll()
    end
    -- letters as the shim gives them, 0.2 s apart; "<27>" is the key with scan code 27 (hex), no letter
    T.type = function(s, gap)
        local i = 1
        while i <= #s do
            local hex = s:match("^<(%x%x)>", i)
            local c = not hex and s:match("^" .. utf8.charpattern, i)
            T.now = T.now + (gap or 0.2)
            M.wm_type(hex and { "", tonumber(hex, 16) } or { c, 0x31 })
            i = i + (hex and 4 or #c)
        end
        return T.WM.list and T.WM.list[T.WM.idx] and T.WM.list[T.WM.idx].name
    end
    T.hits = function() local l = {}; for i, e in ipairs(T.WM.list) do l[i] = e.name end; return l end
    T.poll()
    return T, M
end
local function eq(got, want, what)
    if type(got) == "table" then got = table.concat(got, "; ") end
    if type(want) == "table" then want = table.concat(want, "; ") end
    if got ~= want then error((what or "") .. "\n  got  " .. tostring(got) .. "\n  want " .. tostring(want), 2) end
end

test("names and typing compared: no accents, y as z, no apostrophe", function()
    local _, M = setup()
    for a, b in pairs({ ["Höhle"] = "hohle", ["Großehude"] = "grosehude", ["WEISS"] = "weis", ["S'warkii"] = "swarkii", ["S\u{2019}warkii"] = "swarkii",
        ["Raureif-Grotte"] = "raureif grotte", ["Yvon"] = "zvon", ["Île d'Æther"] = "ile daether", ["Östliche"] = "ostliche", ["北方坎普"] = "北方坎普" }) do
        eq(M.fold(a), b, a)
    end
end)

test("'no' finds Nordkamp, the cursor goes there, Page Down goes through the hits only", function()
    local T, M = setup()
    eq(T.said[1], "World map. You are at Stillschnee")
    eq(T.type("no"), "Nordkamp")
    assert(T.last():find("^Nordkamp, 1 of 6: town, Frostland, north%-west, %d+, not visited%. Recommended: Therion"), T.last())
    T.frame(1 / 60)
    eq(T.wm.CursorPosition.X .. "," .. T.wm.CursorPosition.Y, "-120.0,-575.0", "the cursor is there with the next frame: Enter may follow at once")
    -- the paths by the alphabet: the ones beginning with it, then with a later word
    eq(T.hits(), { "Nordkamp", "Nord-Pflastersten-Kluft", "Nördliche Atlasdamm-Ebenen", "Nördliche Wildnis von Flammhuld",
        "Nördlicher S'warkii-Weg", "Südliche Wildnis von Nordkamp" })
    M.wm_cycle(1)
    assert(T.last():find("^2 of 6: Nord%-Pflastersten%-Kluft, path, Hochland"), T.last())
    M.wm_cycle(-1); M.wm_cycle(-1)
    assert(T.last():find("^6 of 6: Südliche Wildnis von Nordkamp"), T.last())
end)

test("towns first, then dungeons, then paths; words inside a name", function()
    local T = setup()
    eq(T.type("flamm"), "Flammhuld")
    eq(T.hits(), { "Flammhuld", "Schrein des Flammenträgers", "Nördliche Wildnis von Flammhuld" })
    T.now = T.now + 5
    eq(T.type("kamp"), "Nordkamp", "inside the word")
    eq(T.hits(), { "Nordkamp", "Südliche Wildnis von Nordkamp" })
    T.now = T.now + 5
    eq(T.type("s"), "Steingrad")
    for _, name in ipairs(T.hits()) do assert(name ~= "Atlasdamm" and name ~= "Goldstade", "one letter: beginnings only, not " .. name) end
    T.now = T.now + 5
    eq(T.type("st"), "Steingrad")
    eq({ table.unpack(T.hits(), 1, 4) }, { "Steingrad", "Stillschnee", "Stromfurt", "Unterirdisches Studierzimmer" })
    T.now = T.now + 5
    eq(T.type("sw"), "S'warkii", "the apostrophe needn't be typed")
    T.now = T.now + 5
    eq(T.type("weißwald"), "Der Weißwald")
end)

test("umlauts however they are typed, y and z, an English layout", function()
    local T = setup()
    for _, how in ipairs({ "höhl", "hohl", "hoehl", "h<27>hl" }) do
        T.now = T.now + 5
        eq(T.type(how), "Höhle von Rhiyo", how)
        eq(T.hits(), { "Höhle von Rhiyo", "Maiya-Höhlen" }, how)
    end
    for _, how in ipairs({ "großeh", "grosseh", "groseh", "gro<0C>eh" }) do
        T.now = T.now + 5
        eq(T.type(how), "Großehude", how)
    end
    T.now = T.now + 5
    eq(T.type("yvo"), "Yvons Geburtsort"); T.now = T.now + 5
    eq(T.type("zvo"), "Yvons Geburtsort"); T.now = T.now + 5
    -- on an English keyboard that key is the apostrophe: nothing fits it as ä, so it is left out
    eq(T.type("s<28>wa"), "S'warkii"); T.now = T.now + 5
    eq(T.type("raureif<0C>gr"), "Raureif-Grotte", "nor a hyphen")
end)

test("a traveler's next chapter, a region", function()
    local T = setup()
    eq(T.type("ther"), "Nordkamp")
    eq(T.hits(), { "Nordkamp" }); T.now = T.now + 5
    eq(T.type("tress"), "Großehude"); T.now = T.now + 5
    eq(T.type("flachl"), "Nördliche Atlasdamm-Ebenen", "a region: nearest first")
    eq(#T.hits(), 3)
    -- what the map doesn't show isn't found
    T.now = T.now + 5
    T.type("mars")
    eq(T.last(), "No place with mars")
end)

test("a word that fits nothing is said; the list and the cursor stay", function()
    local T, M = setup()
    T.type("no"); T.frame(0.02)
    T.type("x")
    eq(T.last(), "No place with nox")
    eq(T.WM.list[1].name, "Nordkamp", "the hits stay")
    assert(not T.wm.MoveTargetPosRequest, "and the cursor")
    T.type("r")
    eq(T.last(), "No place with noxr", "every letter counts")
    M.wm_cycle(1)
    assert(T.last():find("^2 of 6"), T.last())
    T.now = T.now + 5
    local list = T.WM.list
    T.type("x")
    eq(T.last(), "No place with x")
    assert(T.WM.list == list, "the list stays")
    -- several letters in one frame: said once
    local before = #T.said
    T.now = T.now + 5
    M.wm_type({ "g", 0x22, "o", 0x18 })
    eq(#T.said, before + 1); eq(T.WM.list[1].name, "Goldstade")
    M.wm_type({})
    eq(#T.said, before + 1, "nothing typed")
end)

test("a new word: after a pause, or sooner when the letter fits nothing before it", function()
    local T = setup()
    T.type("no")
    T.now = T.now + 2
    eq(T.type("g"), "Goldstade", "after a pause")
    T.now = T.now + 5; T.type("no")
    eq(T.type("g", 1.0), "Goldstade", "a second later, 'nog' is no place")
    T.now = T.now + 5; T.type("s")
    eq(T.type("t", 1.0), "Steingrad", "a second later, 'st' is one")
    T.now = T.now + 5; T.type("no"); T.type("g", 0.3)
    eq(T.last(), "No place with nog", "quickly: a slip")
    eq(T.type("g", 1.0), "Goldstade", "heard, and typed again")
end)

test("Home / End: all, towns, dungeons, paths, the story, the regions from yours on", function()
    local T, M = setup()
    local seen = {}
    for i = 1, 13 do assert(M.wm_list_cycle(1)); seen[i] = T.last() end
    eq({ table.unpack(seen, 1, 7) }, { "Towns, 9", "Dungeons, 10", "Paths, 8", "Story destinations, 3",
        "Frostland, 11 places, 11 of them on your map", "Flachland, 3 places, 3 of them on your map", "Küstenland, 5 places, 5 of them on your map" })
    eq(seen[9], "Sonnenland, 1 places, 0 of them on your map")
    eq(seen[13], "Places on the map, 27", "once round")
    M.wm_list_cycle(-1)
    assert(T.last():find("^Waldland"), "back over the end: " .. T.last())
    M.wm_list_cycle(1); M.wm_list_cycle(1)
    M.wm_cycle(1)
    eq(T.last(), "1 of 9: Stillschnee, town, Frostland, you are here")
    M.wm_cycle(1)
    assert(T.last():find("^2 of 9: Flammhuld, town"), "towns only: " .. T.last())
    -- in a region's list the region goes unsaid
    for _ = 1, 4 do M.wm_list_cycle(1) end
    M.wm_cycle(1); M.wm_cycle(1)
    assert(T.last():find("^2 of 11: Pfad zum Weißwald, path, north, 68"), T.last())
end)

test("after a search Home / End lead back to the list it was called from", function()
    local T, M = setup()
    M.wm_list_cycle(1)
    eq(T.last(), "Towns, 9")
    eq(T.type("raur"), "Raureif-Grotte", "the search goes over all places")
    M.wm_list_cycle(1)
    eq(T.last(), "Towns, 9")
    eq(#T.WM.list, 9)
    M.wm_list_cycle(1)
    eq(T.last(), "Dungeons, 10")
    -- where the story is over there is no list of it
    local bare = {}
    for i, p in ipairs(PLACES) do bare[i] = { p[1], p[2], p[3], p[4], p[5], p[6] and { here = p[6].here, visible = p[6].visible } } end
    T, M = setup(bare)
    for _ = 1, 4 do M.wm_list_cycle(1) end
    assert(T.last():find("^Frostland"), T.last())
end)

test("the letters are the search's only while the map is up, and asked for all the time", function()
    local T, M = setup()
    local asked = T.asked
    eq(asked[#asked], true, "the map is up")
    local k = #asked
    for _ = 1, 5 do T.poll() end
    eq(#asked, k + 5, "asked again at every poll")
    assert(T.WM.listens)
    -- "travel there?": E and W S are the game's
    T.screen = "UICommonDialogBP_C"; T.poll()
    eq(asked[#asked], false, "under the question"); assert(T.WM.open and not T.WM.listens)
    k = #asked; T.poll(); eq(#asked, k, "said once")
    T.screen = "MainMenuWidget_C"; T.poll()
    eq(asked[#asked], true, "after a no")
    -- traveled: the map keeps its visible and focus flags, state 3
    T.wm.WorldMapState = 3; T.poll()
    eq(asked[#asked], false, "state 3"); assert(not T.WM.open and not T.WM.listens)
    T.wm.WorldMapState = 0; T.poll(); eq(asked[#asked], true)
    M.explore_now = true; T.poll(); eq(asked[#asked], false, "in the field")
    M.explore_now = false; T.poll(); eq(asked[#asked], true)
    T.wm.IsFocus = false; T.poll(); eq(asked[#asked], false, "back in the main menu")
    T.wm.IsFocus = true; T.poll(); eq(asked[#asked], true)
    T.screen = "TutorialWindow_C"; T.poll(); eq(asked[#asked], false, "another window")
    T.screen = "MainMenuWidget_C"; T.poll(); eq(asked[#asked], true)
    T.gone = true; T.poll(); eq(asked[#asked], false, "the map is gone")
end)

test("no search where nobody could type a name; an older shim", function()
    local T = setup({ { "北方坎普", "T", "霜冻之地", 0, 0, { here = true } }, { "黄金海岸", "T", "海岸", 10, 0 } })
    eq(#T.asked, 0, "Chinese names: the letters stay the game's")
    local T2, M2 = setup()
    T2.shim.TypeCapture = nil
    T2.poll()
    M2.wm_list_cycle(1)
    eq(T2.last(), "Towns, 9")
end)

test("closed and opened again: from the start", function()
    local T, M = setup()
    M.wm_list_cycle(1); T.type("go")
    T.wm.IsFocus = false; T.poll()
    M.wm_type({ "n", 0x31 })
    eq(T.last(), "Goldstade, 1 of 2: town, Küstenland, south-east, " .. math.floor(math.sqrt(950 ^ 2 + 525 ^ 2) + 0.5), "closed: nothing is typed")
    T.wm.IsFocus = true; T.poll()
    M.wm_cycle(1)
    eq(T.last(), "1 of 27: Stillschnee, town, Frostland, you are here")
end)

test("the map's name plate: silent on the first step from a place you were sent to, said when you come back", function()
    local T, M = setup()
    T.type("no"); T.frame(0.02)
    local k = #T.said
    for _ = 1, 40 do T.poll() end          -- (it stays behind: still Stillschnee)
    T.walk("Nordkamp")
    eq(#T.said, k, "said by the search")
    T.walk("Der Weißwald"); T.walk("Nordkamp")
    eq(#T.said, k + 2); assert(T.last():find("^Nordkamp"), T.last())
    -- sent somewhere, but the first step ends at another place: nothing is owed any more
    M.wm_cycle(1); T.frame(0.02); k = #T.said
    local sent = T.WM.list[T.WM.idx].name
    T.walk("Goldstade"); T.walk(sent)
    eq(#T.said, k + 2); assert(T.last():find("^" .. sent:gsub("%-", "%%-")), T.last())
end)

test("the cursor didn't move: the mod puts it there itself", function()
    local T = setup()
    T.type("no")
    T.wm.MoveTargetPosRequest = false      -- (the game took the request back: an arrow key)
    T.poll(0.9)
    eq(T.wm.CursorPosition.X .. "," .. T.wm.CursorPosition.Y, "-120,-575")
    -- a map whose move time was never set would divide by nothing
    T.wm.MoveTargetPosMoveTime = 0; T.now = T.now + 5
    T.type("gol")
    eq(T.wm.MoveTargetPosMoveNowTime, 0.0)
end)

test("the letters the shim kept reach the search, every frame, while it listens", function()
    local T, M = setup()
    local typed, polls, keys = nil, 0, 0
    local shim = { TypePoll = function() polls = polls + 1; return typed end, KeyScan = function() keys = keys + 1; return 0 end }
    M.keys = { vks = { 0x21 }, list = {}, down = {} }
    M.fg_ok = function() return true end
    local logged = {}
    assert(load("local M, shim, log, os = ...\n" .. keypoll, "=main.lua (key polling)"))(
        M, shim, function(l) logged[#logged + 1] = l end, { clock = function() return T.now end })
    local before = #T.said
    M.key_poll()
    eq(polls, 1); eq(#T.said, before, "nothing typed")
    typed = { "n", 0x31, "o", 0x18 }; T.now = T.now + 5
    M.key_poll()
    assert(T.last():find("^Nordkamp, 1 of 6"), T.last()); eq(M.key_t, T.now, "a key was pressed")
    -- a fault in the search costs neither the frame nor the other keys
    local fn = M.wm_type
    M.wm_type = function() error("broken") end
    M.key_poll()
    eq(keys, 3); assert(logged[1]:find("typing failed.*broken"), logged[1])
    M.wm_type = fn
    T.wm.IsFocus = false; T.poll()
    M.key_poll()
    eq(polls, 3, "the map is closed: not asked for"); eq(keys, 4)
end)

print(string.format("%d passed, %d failed", n - fails, fails))
os.exit(fails == 0 and 0 or 1)
