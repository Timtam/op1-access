-- Unit test of the event boxes among the markers (main.lua: M.event_markers, M.boss_beaten,
-- M.backpack_count, M.side_story_title, M.item_event_label) and of the boxes whose event would
-- start as you step in (M.evt_box_fires, the walker's events on the way). A player's report
-- (2026-12-15, the Raureif-Grotte): "there should be a boss here, not marked by a zone at
-- the cave's end like the other optional bosses". The Jotunn of the side story "Der
-- schlafende Riese" starts at an event box whose EventType_A is 14 (eHAVE_ITEM): only
-- while the info item INFO_SNO_TLA_007 (ItemID 507) is in the backpack.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\event_box_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: event_box_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()

-- the world the functions see: memory (address -> value), FNames at addresses, the item
-- table's rows, the save game's flags, the game's texts
local mem, fnames, names, rows, flags, titles, logged = {}, {}, {}, {}, {}, {}, {}
local title_asks = {}
local ITEMDB, SAVE, BAG = 0x9000, 0x50000, 0x70000
local save_ok = true
local M = {}
local env = {
    M = M, math = math, string = string, table = table, ipairs = ipairs, pairs = pairs,
    type = type, tostring = tostring, tonumber = tonumber, pcall = pcall,
    N_ = function(s) return s end, tr = function(s) return s end,
    trf = function(fmt, ...) return string.format(fmt, ...) end,
    log = function(s) logged[#logged + 1] = s end,
    shim = {
        Peek = function(a, kind)
            assert(kind == "i32" or kind == "u8" or kind == "ptr" or kind == "f32", "kind " .. tostring(kind))
            return mem[a]
        end,
        PeekFName = function(a)
            local v = fnames[a]
            if not v then return 0, 0 end
            return v[1], v[2]
        end,
        DtFind = function(dt, c, n)
            assert(dt == ITEMDB, "the item table")
            return rows[c]
        end,
    },
    read_actor_pos = function(o) return o.x, o.y, o.z end,
}
M.dt_addr = function(path)
    assert(path == "/Game/Item/Database/ItemDB", path)
    return ITEMDB
end
M.save_game = function()
    if not save_ok then return nil end
    return { GetAddress = function() return SAVE end,
             GetBitFlag = function(_, fl) return flags[fl] == true end }
end
M.fname_str = function(c, n)
    if not c or c == 0 then return "None" end
    local s = names[c] or ("#" .. c)
    if n and n > 0 then s = s .. "_" .. (n - 1) end
    return s
end
M.gt_label = function(label)
    title_asks[#title_asks + 1] = label
    return titles[label]
end
local function grab(name)
    local pat = "(" .. name:gsub("%.", "%%.") .. " = function%(.-\nend)\n"
    local fn = source:match(pat)
    assert(fn, "no " .. name .. " in main.lua")
    assert(load(fn, "=" .. name, "t", env))()
end
for _, c in ipairs({ "M%.EVT_PLACE, [^\n]+", "M%.EVT_HAVE_ITEM, [^\n]+", "M%.BACKPACK_LIST, [^\n]+",
                    "M%.EVT_SLOTS = %b{}", "M%.EVT_SPAWN_START, [^\n]+", "M%.EVT_WORDS = %b{}" }) do
    local line = source:match("\n(" .. c .. ")\n")
    assert(line, "no " .. c .. " in main.lua")
    assert(load(line, "=const", "t", env))()
end
for _, n in ipairs({ "M.boss_beaten", "M.backpack_count", "M.side_story_title",
                     "M.item_event_label", "M.event_markers", "M.evt_word", "M.evt_flags_ok", "M.evt_items_ok",
                     "M.evt_box_fires" }) do grab(n) end

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

-- FNames: an index per text
local next_cmp = 100
local function fname(s)
    for c, t in pairs(names) do if t == s then return c end end
    next_cmp = next_cmp + 1
    names[next_cmp] = s
    return next_cmp
end
-- an item row of the item table
local function item(label, id)
    local c = fname(label)
    rows[c] = 0x10000 + id * 0x100
    mem[rows[c]] = id
end
-- the backpack: { {id, num}, ... }
local function backpack(list)
    mem[SAVE + 0x158 + 8] = BAG
    mem[SAVE + 0x158 + 16] = #list
    for i, e in ipairs(list) do
        mem[BAG + (i - 1) * 8] = e[1]
        mem[BAG + (i - 1) * 8 + 4] = e[2]
    end
end
-- an event box: an actor with its PlaceInfo at +0x3A0
local function box(addr, ty, x, y, o)
    o = o or {}
    local P = addr + 0x3A0
    mem[P + 0xCC] = ty
    mem[P + 0xD4] = o.endflag or 0
    mem[P + 0x3C] = o.spawnend or 0
    if o.param1 then fnames[P + 0xD8] = { fname(o.param1), 0 } end
    if o.param2 then fnames[P + 0xE0] = { fname(o.param2), 0 } end
    if o.label then fnames[P + 0x128] = { fname(o.label), 0 } end
    local a = { x = x, y = y, z = 433 }
    function a:GetAddress() return addr end
    return a
end

item("INFO_SNO_TLA_007", 507)
item("ITM_363", 363)
titles["SMR_SS_SN1_000200_TITLE"] = "Der schlafende Riese"
titles["SMR_SS_PL3_007600_TITLE"] = "Angstschafe"
local jotunn = box(0x100000, 14, 3002, 3677, { param1 = "INFO_SNO_TLA_007", param2 = "1",
    label = "SS_SN1_0002A1", spawnend = 10226 })
local boxes = { jotunn }
M.find_all = function(cls)
    assert(cls == "EventTriggerBP_C", cls)
    return boxes
end
local function labels(out)
    local t = {}
    for _, m in ipairs(out) do t[#t + 1] = m.label end
    return table.concat(t, " | ")
end

test("a side story's fight box is listed while its item is in the backpack", function()
    backpack({ { 12, 3 }, { 507, 1 }, { 363, 1 } })
    local out = M.event_markers({})
    assert(labels(out) == "boss fight, side story: Der schlafende Riese", labels(out))
    assert(out[1].actor == jotunn and out[1].x == 3002 and out[1].y == 3677 and out[1].z == 433)
    assert(out[1].walkcat == "event", "walked into, as a boss box")
end)

test("without the item: not listed, the state logged once", function()
    backpack({ { 12, 3 }, { 506, 1 } })
    for i = #logged, 1, -1 do logged[i] = nil end
    assert(labels(M.event_markers({})) == "")
    assert(labels(M.event_markers({})) == "")
    assert(#logged == 1, "logged " .. #logged .. " times")
    assert(logged[1] == "MARKER item event SS_SN1_0002A1 needs INFO_SNO_TLA_007 x1 (item 507): have 0,"
        .. " not listed (Der schlafende Riese)", logged[1])
    backpack({ { 507, 1 } })
    assert(labels(M.event_markers({})) == "boss fight, side story: Der schlafende Riese")
    assert(#logged == 2 and logged[2]:find("have 1, listed", 1, true), logged[2])
end)

test("fewer than the box asks for: not listed; the same item in two slots adds up", function()
    fnames[0x100000 + 0x3A0 + 0xE0] = { fname("2"), 0 }
    backpack({ { 507, 1 } })
    assert(labels(M.event_markers({})) == "")
    backpack({ { 507, 1 }, { 9, 1 }, { 507, 1 } })
    assert(labels(M.event_markers({})) == "boss fight, side story: Der schlafende Riese")
    fnames[0x100000 + 0x3A0 + 0xE0] = { fname("1"), 0 }
end)

test("beaten: the box's SpawnEndFlag hides it", function()
    backpack({ { 507, 1 } })
    flags[10226] = true
    assert(labels(M.event_markers({})) == "")
    flags[10226] = nil
    assert(labels(M.event_markers({})) ~= "")
end)

test("a boss box goes by its EventEndFlag_A, else by its SpawnEndFlag", function()
    local boss = box(0x200000, 6, 2050, -2950, { endflag = 1035, spawnend = 1035 })
    local boss2 = box(0x300000, 6, 100, 200, { spawnend = 2000 })
    boxes = { boss, boss2 }
    assert(labels(M.event_markers({})) == "boss fight | boss fight")
    flags[1035], flags[2000] = true, true
    assert(labels(M.event_markers({})) == "")
    flags[1035], flags[2000] = nil, nil
    boxes = { jotunn }
end)

test("objects to examine and bosses are as before; other types aren't listed", function()
    local altar = box(0x400000, 1, 10, 20)
    local lead = box(0x500000, 3, 30, 40, { param1 = "319" })
    local boss = box(0x600000, 6, 50, 60)
    boxes = { altar, lead, boss }
    local out = M.event_markers({})
    assert(labels(out) == "object to examine | boss fight", labels(out))
    assert(out[1].walkcat == nil and out[2].walkcat == "event")
    boxes = { jotunn }
end)

test("one already pinned to an icon isn't listed twice", function()
    backpack({ { 507, 1 } })
    local out = M.event_markers({ { actor = jotunn, x = 3002, y = 3677, z = 433, label = "side story" } })
    assert(labels(out) == "side story", labels(out))
end)

test("no side story behind the event: just a boss fight", function()
    local egg = box(0x700000, 14, 70, 80, { param1 = "ITM_363", param2 = "1", label = "EV_OTHER_01" })
    boxes = { egg }
    backpack({ { 363, 1 } })
    assert(labels(M.event_markers({})) == "boss fight")
    boxes = { jotunn }
end)

test("the backpack can't be read: not listed, no error", function()
    save_ok = false
    for i = #logged, 1, -1 do logged[i] = nil end
    M.item_evt_sig = nil
    assert(labels(M.event_markers({})) == "")
    assert(logged[1] and logged[1]:find("backpack not read, not listed", 1, true), tostring(logged[1]))
    save_ok = true
    mem[SAVE + 0x158 + 8] = 0
    assert(labels(M.event_markers({})) == "", "an empty list pointer")
    backpack({ { 507, 1 } })
    mem[SAVE + 0x158 + 16] = 999999
    assert(labels(M.event_markers({})) == "", "a count out of reason")
    backpack({ { 507, 1 } })
end)

test("an item the item table doesn't know: not listed", function()
    local odd = box(0x800000, 14, 1, 2, { param1 = "INFO_NOWHERE", param2 = "1", label = "SS_SN1_0002A2" })
    boxes = { odd }
    assert(labels(M.event_markers({})) == "")
    boxes = { jotunn }
end)

test("the side story's title: SMR_<SS_xxx_nnnn>00_TITLE, looked up once", function()
    M.ss_titles = nil
    for i = #title_asks, 1, -1 do title_asks[i] = nil end
    assert(M.side_story_title("SS_PL3_007603") == "Angstschafe")
    assert(M.side_story_title("SS_PL3_007600") == "Angstschafe")
    assert(M.side_story_title("SS_SN1_0002A1") == "Der schlafende Riese")
    assert(M.side_story_title("SS_SE2_0045B0") == nil, "no title known")
    assert(M.side_story_title("SS_SE2_0045B1") == nil)
    assert(M.side_story_title("SC_MS_SHA_0004B0") == nil and M.side_story_title(nil) == nil)
    local s = table.concat(title_asks, " ")
    assert(s == "SMR_SS_PL3_007600_TITLE SMR_SS_SN1_000200_TITLE SMR_SS_SE2_004500_TITLE", s)
end)

test("without the shim's reads no markers are made up", function()
    local peek = env.shim.Peek
    env.shim.Peek = nil
    local out = M.event_markers({})
    env.shim.Peek = peek
    assert(#out == 0)
end)

-- EVENTS ON THE WAY (M.evt_box_fires). The Weißwald's story box: BOX_DSnw21_M_000A, event A
-- SC_MS_MAR_020600 of type 0 without flags of its own, placed while flag 5404 is set and
-- 5405 not, 250 x 100 x 100 half extents at (3780,910,1000).
local function story_box(addr, o)
    o = o or {}
    local P = addr + 0x3A0
    for _, sl in ipairs(M.EVT_SLOTS) do   -- (every event's type and flags 0, as in the game)
        mem[P + sl[1]], mem[P + sl[2]], mem[P + sl[3]] = 0, 0, 0
        fnames[P + sl[5]] = nil
    end
    mem[P + 0xCC] = o.ty or 0
    mem[P + 0xD0] = o.startflag or 0
    mem[P + 0xD4] = o.endflag or 0
    mem[P + 0x38] = o.spawnstart or 5404
    mem[P + 0x3C] = o.spawnend or 5405
    mem[P + 0x2C], mem[P + 0x30], mem[P + 0x34] = 250.0, 100.0, 100.0
    fnames[P + 0x128] = { fname(o.label or "SC_MS_MAR_020600"), 0 }
    if o.b_label then
        mem[P + 0x130] = o.b_ty or 0
        fnames[P + 0x190] = { fname(o.b_label), 0 }
    end
    local a = { x = 3780, y = 910, z = 1000 }
    function a:GetAddress() return addr end
    if o.enable ~= nil then function a:GetTriggerEnable() return o.enable end end
    return a
end

test("events on the way: the Weißwald's story box would start its event", function()
    flags[5404], flags[5405] = true, false
    local ev = M.evt_box_fires(story_box(0x900000))
    assert(ev, "no event")
    assert(ev.kind == "main" and ev.label == "SC_MS_MAR_020600" and ev.slot == "A" and ev.type == 0)
    local b = ev.box
    assert(b.cx == 3780 and b.cy == 910 and b.cz == 1000 and b.ex == 250 and b.ey == 100 and b.ez == 100)
    assert(b.fx == 1 and b.fy == 0 and b.ev == ev)
    assert(M.evt_word(ev) == "a main story event")
end)

test("events on the way: done (the spawn's end flag set) or not yet placed: none", function()
    flags[5404], flags[5405] = true, true
    assert(M.evt_box_fires(story_box(0x900000)) == nil, "after the fight")
    flags[5404], flags[5405] = false, false
    assert(M.evt_box_fires(story_box(0x900000)) == nil, "before its time")
    flags[5404] = true
end)

test("events on the way: the event's own flags; the next event without a label plays nothing", function()
    flags[6000], flags[6001] = true, true
    assert(M.evt_box_fires(story_box(0x910000, { endflag = 6001 })) == nil, "A done, B empty")
    flags[6001] = false
    assert(M.evt_box_fires(story_box(0x910000, { endflag = 6001 })), "A not done yet")
    flags[6002] = false
    assert(M.evt_box_fires(story_box(0x910000, { startflag = 6002 })) == nil, "A not begun")
    -- A not begun, B (a side story's) is: B decides
    local ev = M.evt_box_fires(story_box(0x910000, { startflag = 6002, b_label = "SS_FO2_006803" }))
    assert(ev and ev.slot == "B" and ev.kind == "side", "B")
end)

test("events on the way: an object to examine waits for Enter; GetTriggerEnable false: none", function()
    flags[5405] = false
    assert(M.evt_box_fires(story_box(0x920000, { ty = 1 })) == nil, "examine")
    assert(M.evt_box_fires(story_box(0x920000, { enable = false })) == nil, "trigger off")
    assert(M.evt_box_fires(story_box(0x920000, { enable = true })), "trigger on")
end)

test("events on the way: the kinds -- boss, barrier, side story, other", function()
    local ev = M.evt_box_fires(story_box(0x930000, { ty = 6, label = "DSN23_BEH_010" }))
    assert(ev and ev.kind == "boss" and M.evt_word(ev) == "a boss fight", "boss")
    ev = M.evt_box_fires(story_box(0x930000, { label = "SC_STP_COM_000100" }))
    assert(ev and ev.kind == "barrier" and M.evt_word(ev) == "a story barrier", "barrier")
    ev = M.evt_box_fires(story_box(0x930000, { label = "Recovery" }))
    assert(ev and ev.kind == "other" and M.evt_word(ev) == "an event", "other")
    assert(M.evt_box_fires(story_box(0x930000, { ty = 3, label = "SC_STP_SNS_000100" })) == nil,
        "someone you lead: not followed")
    assert(M.evt_box_fires(story_box(0x930000, { ty = 7, label = "SC_MS_X" })) == nil, "type 7 never")
end)

test("events on the way: a side story's fight only with its item in the backpack", function()
    local P = 0x940000 + 0x3A0
    local o = story_box(0x940000, { ty = 14, label = "SS_SN1_0002A1" })
    fnames[P + 0xD8] = { fname("INFO_SNO_TLA_007"), 0 }
    fnames[P + 0xE0] = { fname("1"), 0 }
    backpack({ { 507, 1 } })
    local ev = M.evt_box_fires(o)
    assert(ev and ev.kind == "boss", "with the item")
    backpack({})
    assert(M.evt_box_fires(o) == nil, "without")
    mem[P + 0xCC] = 15   -- (type 15: the other way round)
    assert(M.evt_box_fires(o), "type 15 without the item")
    backpack({ { 507, 1 } })
end)

test("events on the way: unreadable flags or no shim: none, no error", function()
    save_ok = false
    assert(M.evt_box_fires(story_box(0x950000)) == nil, "no save game")
    save_ok = true
    local peek = env.shim.Peek
    env.shim.Peek = nil
    assert(M.evt_box_fires(story_box(0x950000)) == nil, "no shim")
    env.shim.Peek = peek
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
