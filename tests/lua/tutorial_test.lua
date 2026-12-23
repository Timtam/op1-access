-- Unit test of the tutorial pop-up reader (main.lua, M.poll_tutorial). The user
-- (2026-12-23): the first traveler's story was done, "and there was a pop-up that was not
-- read" -- the end card, a drawing in the tutorial's window with no text on the page, so
-- the reader had nothing to say. It says the card's name, "Fin" and what the drawing shows.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\tutorial_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: tutorial_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()

local clock = 100.0
local mem = {}                 -- address -> number: what shim.Peek reads
local said, logs = {}, {}
local M = {}
local env = setmetatable({
    M = M,
    shim = { Peek = function(a) return mem[a] end },
    speak = function(s) said[#said + 1] = s end,
    log = function(s) logs[#logs + 1] = s end,
    tr = function(s) return s end,
    trf = function(s, ...) return string.format(s, ...) end,
    N_ = function(s) return s end,
    os = setmetatable({ clock = function() return clock end }, { __index = os }),
}, { __index = _G })
local function chunk(text, name)
    assert(text, "no " .. name .. " in main.lua")
    assert(load(text, "=" .. name, "t", env))()
end
chunk(source:match("(M%.TRAVELERS = {.-}\n)"), "TRAVELERS")
for _, name in ipairs({ "ends_lower_word", "last_char", "ends_in_pause", "goes_on", "join_text", "addr_of", "obj_live", "live_ptr" }) do
    chunk(source:match("(M%." .. name .. " = function%(.-\nend)\n"), name)
end
-- the whole reader: from the do-block to the story pages' comment
local from = assert(source:find("do\n    local last_tut, tut_t, tut_hinted\n", 1, true), "no tutorial reader")
local to = assert(source:find("-- WHEN A STORY PAGE WAITS", from, true), "no end of the tutorial reader")
chunk(source:sub(from, to - 1), "tutorial")

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, what)
    if a ~= b then error((what or "value") .. ": '" .. tostring(a) .. "' instead of '" .. tostring(b) .. "'", 2) end
end

-- a live widget at address a (M.obj_live: its flags, then the class chain: its own class,
-- WidgetBlueprintGeneratedClass, "Class", which is its own class)
local CLASS, WBGC, OWN = 0x900000, 0x910000, 0x920000
mem[CLASS + 0x10], mem[WBGC + 0x10], mem[OWN + 0x10] = CLASS, CLASS, WBGC
local function live(a) mem[a + 8] = 0; mem[a + 0x10] = OWN end

-- the window: the tutorial type, its pages, and the page shown (texts = the text blocks of
-- its PageText; nil: no page there, as before the first and after the last one)
local WIN, TMPL = 0x500000, 0x600000
local window
local function open(typ, texts, page, pages)
    live(WIN); live(TMPL)
    mem[WIN + 0x2C0] = typ
    mem[WIN + 0x238], mem[WIN + 0x2B8] = page or 0, pages or 1
    mem[WIN + 0x298] = texts and TMPL or 0
    window = { GetAddress = function() return WIN end }
    window.NowPageTemplate = texts and { PageText = { ForEach = function(_, fn)
        for i, t in ipairs(texts) do
            fn(i, { get = function() return { GetText = function() return { ToString = function() return t end } end } end })
        end
    end } } or nil
end
local function close() window = nil end
M.get_active_screen = function() return window, window and "UITutorial_C" or "BalloonManagerBP_C" end
-- the poll every 0.1 s for s seconds
local function run(s)
    for _ = 1, math.floor(s / 0.1 + 0.5) do clock = clock + 0.1; M.poll_tutorial() end
end
local function reset() close(); run(0.1); said, logs = {}, {} end

local NAMES = { [0] = "Olberic", "Tressa", "Cyrus", "Primrose", "H'aanit", "Therion", "Ophilia", "Alfyn" }

test("the end card: the name, Fin and the drawing, once", function()
    reset()
    open(43, {})
    run(14)   -- as long as the user left it open
    eq(#said, 1, "lines said")
    assert(said[1]:find("^Therion%. Fin%. Picture: Therion walks away"), said[1])
    assert(said[1]:find("Cordelia waves goodbye, Heathcote at her side%.$"), said[1])
end)

test("each of the eight cards by the game's own numbers", function()
    for i = 0, 7 do
        reset()
        open(38 + i, {})
        run(1)
        eq(#said, 1, NAMES[i] .. ": lines said")
        eq(said[1]:match("^(.-)%. Fin%. Picture: "), NAMES[i], "the name on card " .. i)
        local what = said[1]:match("Picture: (.*)$")
        assert(what:find(NAMES[i], 1, true), "the drawing of " .. NAMES[i] .. " is somebody else's: " .. what)
        assert(not what:find("%%"), "a percent sign in a text that goes through trf: " .. what)
        close(); run(1)
        eq(#said, 1, NAMES[i] .. ": nothing more after it closed")
    end
end)

test("a card opened again is said again", function()
    reset()
    open(43, {}); run(1); close(); run(1)
    open(43, {}); run(1)
    eq(#said, 2, "lines said")
end)

test("how to close it only after the wait, once", function()
    reset()
    open(43, {})
    run(19)
    eq(#said, 1, "nothing but the card for 19 s")
    run(30)
    eq(#said, 2, "the hint, once")
    eq(said[2], "Close with Backspace.")
end)

test("a window without a page is silent: before the first and after the last one", function()
    reset()
    open(43, nil)
    run(5)
    eq(#said, 0, "lines said with no page")
    open(43, {})
    run(1)
    eq(#said, 1, "the card once it is there")
    open(43, nil)
    run(5)
    eq(#said, 1, "and nothing while it goes")
end)

test("a page still being filled is no picture", function()
    reset()
    open(5, {})
    run(0.2)
    open(5, { "Neue Gefährten", "Reist weiter, um andere zu finden." })
    run(2)
    eq(#said, 1, "lines said")
    assert(said[1]:find("^Neue Gefährten"), said[1])
    -- (the wait begins anew when the page was gone in between)
    reset()
    open(5, {}); run(0.2)
    open(5, nil); run(1)
    open(5, {}); run(0.2)
    open(5, { "Neue Gefährten" }); run(1)
    eq(#said, 1, "lines said after a page that came twice")
    eq(said[1], "Neue Gefährten")
end)

test("a tutorial with texts reads as before, page by page", function()
    reset()
    open(2, { "Schwachstellen", "", "Greift sie an!" }, 0, 2)
    run(2)
    eq(#said, 1, "page 1")
    eq(said[1], "Schwachstellen. Greift sie an! Page 1 of 2.")
    open(2, { "Schwachstellen", "Der Schild bricht." }, 1, 2)
    run(2)
    eq(said[2], "Schwachstellen. Der Schild bricht. Page 2 of 2.")
    run(25)
    eq(said[3], "Close with Backspace.")
    eq(#said, 3, "lines said")
end)

test("a picture the mod doesn't know is named as one", function()
    reset()
    open(12, {})
    run(3)
    eq(#said, 1, "lines said")
    eq(said[1], "A picture without text.")
    assert(logs[1] and logs[1]:find("type 12"), "and logged with its number: " .. tostring(logs[1]))
    reset()
    open(13, { "", "" })   -- text blocks, but nothing in them
    run(3)
    eq(#said, 1, "lines said for empty texts")
    eq(said[1], "A picture without text.")
end)

test("a freed page behind the window is left alone", function()
    reset()
    open(43, {})
    mem[TMPL + 0x10] = 0x1234   -- its class: no longer one
    run(3)
    eq(#said, 0, "lines said")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
