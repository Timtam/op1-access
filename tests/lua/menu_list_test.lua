-- Unit test of the main-menu list reader (main.lua, M.poll_menu_list and M.ml_stale). The
-- user (2026-12-01): after a job change on the jobs screen, "Fertigkeiten" opened silent --
-- its little sub menu was read only while no list at all was active, and the jobs screen
-- had left one active. Opening the menu again helped.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\menu_list_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: menu_list_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()

local said, logs = {}, {}
local M = {}
local env = setmetatable({
    M = M,
    speak = function(s) said[#said + 1] = s end,
    log = function(s) logs[#logs + 1] = s end,
    tr = function(s) return s end,
    trf = function(s, ...) return string.format(s, ...) end,
    -- (a widget stub names its own class)
    class_name_of = function(o) return o and o.cls end,
}, { __index = _G })
for _, name in ipairs({ "ml_stale", "poll_menu_list" }) do
    local fn = source:match("(M%." .. name .. " = function%(.-\nend)\n")
    assert(fn, "no M." .. name .. " in main.lua")
    assert(load(fn, "=" .. name, "t", env))()
end
assert(source:match("M%.ML_SCREENS = {"), "no M.ML_SCREENS")
assert(load(source:match("(M%.ML_SCREENS = {.-})\n"), "=screens", "t", env))()

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

-- a list widget stub: active, shown, owned by a screen of class cls (outer's outer)
local nexta = 0x1000
local function list_of(cls)
    nexta = nexta + 0x100
    local a = nexta
    local owner = { cls = cls }
    return { ActiveFlag = true, addr = a, GetAddress = function() return a end,
             GetOuter = function() return { GetOuter = function() return owner end } end }
end
local function reset(top, aw, lists, abil)
    said, logs = {}, {}
    M.ml, M.ml_owner_cls, M.ml_stale_logged = {}, {}, nil
    M.ev_now = false
    M.get_active_screen = function() return aw, top end
    M.ml_list = function(cls)
        if cls == "ListWidget_C" then return lists or {} end
        if cls == "MainMenuAbilityWidget_C" then return abil or {} end
        return {}
    end
    M.wvis = function() return 0 end
    M.wtext = function(x) return x end
    M.addr_of = function(o) return o and o.addr end
    -- (a list that gets read: its screen and rows are not part of this test)
    M.ml_screen = function() error("a list was read") end
end
local function abilities(state, learn, text)
    return { cls = "MainMenuAbilityWidget_C", State = state, SubMenuSelectCommand = learn,
             SubMenuCommandAbility = { MenuText = learn and text or "Fertigkeiten erlernen" },
             SubMenuSupportAbility = { MenuText = (not learn) and text or "Hilfsfertigkeiten ausrüsten" } }
end

test("the abilities sub menu is read, though the jobs screen left a list active", function()
    local aw = abilities(2, true, "Fertigkeiten erlernen")
    reset("MainMenuAbilityWidget_C", aw, { list_of("JobStatusWidget_C") }, { aw })
    M.poll_menu_list()
    assert(said[1] == "Fertigkeiten erlernen", tostring(said[1]))
    M.poll_menu_list()
    assert(#said == 1, "said once")
    aw.SubMenuSelectCommand = false
    M.poll_menu_list()
    assert(said[2] == "Hilfsfertigkeiten ausrüsten", tostring(said[2]))
end)

test("a support entry not unlocked yet is said as locked, in the mod's language", function()
    local aw = abilities(2, false, "???")
    reset("MainMenuAbilityWidget_C", aw, {}, { aw })
    M.poll_menu_list()
    assert(said[1] == "Locked skill", tostring(said[1]))
end)

test("a list another screen left active is skipped; the screen's own list and others are not", function()
    reset("MainMenuAbilityWidget_C", nil, {})
    local jobs, own, other = list_of("JobStatusWidget_C"), list_of("MainMenuAbilityWidget_C"), list_of("SomePanel_C")
    assert(M.ml_stale(jobs, "MainMenuAbilityWidget_C") == true, "the jobs screen's list under the abilities screen")
    assert(logs[1] and logs[1]:find("left active", 1, true), "logged: " .. tostring(logs[1]))
    assert(M.ml_stale(own, "MainMenuAbilityWidget_C") == false, "the abilities screen's own list")
    assert(M.ml_stale(other, "MainMenuAbilityWidget_C") == false, "a list of an unknown owner: as before")
    assert(M.ml_stale(jobs, "JobStatusWidget_C") == false, "on its own screen")
    assert(M.ml_stale(jobs, "ListWidget_C") == false, "while a list itself is on top")
end)

test("on the main menu a list left active by the jobs screen is not read", function()
    reset("MainMenuWidget_C", { cls = "MainMenuWidget_C" }, { list_of("JobStatusWidget_C") }, {})
    M.ml.said = "Rx"
    M.poll_menu_list()   -- (M.ml_screen would raise if the list were read)
    assert(#said == 0 and M.ml.said == nil, "nothing said, the last row forgotten")
end)

-- A long list scrolls virtually: its row widgets (8 in the journal) show the entries from
-- CursorPos_ScrollTop on. With no row showing its cursor icon, the row AT the cursor is
-- read -- CursorPosition - ScrollTop, not CursorPosition (2026-12-17, found reading the
-- journal's code: a scrolled list had no such row, or named the wrong one).
local function scrolled(n, top, cur)
    local rows = {}
    for k = 1, n do
        rows[k] = { RefIcon_Cursor = { hidden = true }, RefText_Col1 = "entry " .. (top + k), IndexInAll = top + k - 1 }
    end
    local w = list_of("MainMenuItemListWidget_C")
    w.CursorPosition, w.CursorPos_ScrollTop = cur, top
    w.ItemWidgetList_ActiveItems = {
        ForEach = function(_, fn) for k, r in ipairs(rows) do fn(k, { get = function() return r end }) end end }
    return w
end
local function read_rows(w)
    reset("ListWidget_C", w, {})
    M.wvis = function(x) return (x and x.hidden) and 1 or 0 end
    M.placeholder = function() return false end
    M.ml_screen = function() return "items", nil, nil end
    M.ml_speak = function(_, _, _, say) said[#said + 1] = say end
    M.poll_menu_list()
end

test("no row shows the cursor: the row at the cursor, counted from the scrolled-to top", function()
    read_rows(scrolled(8, 3, 10))
    assert(said[1] == "entry 11", tostring(said[1]))   -- (cursor 10 = the 11th entry, 8th row)
end)

test("no row shows the cursor, the list not scrolled: the row at the cursor", function()
    read_rows(scrolled(8, 0, 2))
    assert(said[1] == "entry 3", tostring(said[1]))
end)

test("a scroll position that can't be right is ignored", function()
    read_rows(scrolled(8, 5, 2))   -- (top past the cursor: as if not scrolled)
    assert(said[1] == "entry 8", tostring(said[1]))
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
