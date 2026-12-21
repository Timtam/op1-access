-- Unit test of a traveler off the battlefield (main.lua, M.bt_map_diseases, M.bt_away,
-- M.bt_away_event, M.bt_party_text, M.bt_member_problems). The user (2026-12-21): "einer
-- meiner kämpfer wurde gerade vom gegner weggefegt und kommt später wieder. unser battle
-- report (tab und tasten 6 bis 9) sollten das abbilden." The dragon's "Weggefegt" sets
-- the traveler's IsExceptField and Dead and leaves HP and the panel as they were; the
-- kind is the effect in the character's CharacterDisease map (51 BLOW_AWAY, 60 DRAG_IN),
-- read raw -- here from a fake memory.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\battle_away_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: battle_away_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()

-- fake memory: mem[addr] = { kind = value }; a read of anything not written fails (nil)
local mem = {}
local function put(a, kind, v) mem[a] = mem[a] or {}; mem[a][kind] = v end
local function peek(a, kind) return mem[a] and mem[a][kind or "i32"] end

local M = {}
local env = setmetatable({
    M = M,
    N_ = function(s) return s end,
    tr = function(s) return s end,
    trf = function(s, ...) return string.format(s, ...) end,
    shim = { Peek = peek },
}, { __index = _G })
for _, pat in ipairs({ "(M%.BT_EXCEPT, M%.BT_CDISEASE, M%.BT_MAP_ELEM = 0x%x+, 0x%x+, 0x%x+)",
    "(M%.BT_AWAY = %b{})", "(M%.BT_AWAY_ORDER = %b{})", "(M%.BT_LOW, M%.BT_CRIT = [%d%.]+, [%d%.]+)" }) do
    local chunk = source:match(pat)
    assert(chunk, "no " .. pat .. " in main.lua")
    assert(load(chunk, "=table", "t", env))()
end
for _, name in ipairs({ "bt_map_diseases", "bt_away", "bt_away_event", "bt_party_text",
    "bt_member_problems", "bt_overview_text" }) do
    local fn = source:match("(M%." .. name .. " = function%(.-\nend)\n")
    assert(fn, "no M." .. name .. " in main.lua")
    assert(load(fn, "=" .. name, "t", env))()
end
-- the panel's side of keys 6-9, as plain fields
M.wtext = function(v) return v end
M.bt_bp = function(w) return w.bp end
M.bt_party_statuses = function(w) return w.st or {} end

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(got, want)
    assert(got == want, string.format("\n  got:  %s\n  want: %s", tostring(got), tostring(want)))
end

-- a battle character at ch: IsExceptField, and its CharacterDisease map with the slots
-- { type, n } (free = true: a freed slot, its old entry left in place); opts.maxbits (the
-- flags behind a pointer past 128), opts.badkey (a handler whose type isn't its key)
local next_data = 0x700000
local function character(ch, except, slots, opts)
    opts = opts or {}
    put(ch + 0x5B0, "u8", except and 1 or 0)
    local a, data = ch + 0x470, next_data
    next_data = next_data + 0x10000
    local maxb = opts.maxbits or math.max(#slots, 4)
    put(a, "ptr", data); put(a + 0x8, "i32", #slots); put(a + 0x2C, "i32", maxb)
    local flags = a + 0x10
    if maxb > 128 then flags = data + 0x8000; put(a + 0x20, "ptr", flags) end
    local word = 0
    for i, s in ipairs(slots) do
        if not s.free then word = word | (1 << (i - 1)) end
        local e = data + (i - 1) * 0x68
        put(e, "u8", s.type)
        put(e + 0x8 + 0x20, "u8", opts.badkey and (s.type + 1) or s.type)
        put(e + 0x8 + 0x40, "i32", s.n or 0)
    end
    put(flags, "u32", word)
    return ch
end

test("on the field: nothing", function()
    local ch = character(0x100000, false, { { type = 36 } })
    eq(M.bt_away(ch, peek), nil)
end)

test("swept away: the words, the effect's type and counter", function()
    local ch = character(0x110000, true, { { type = 36 }, { type = 51, n = 2 } })
    local s, ty, n = M.bt_away(ch, peek)
    eq(s, "swept away"); eq(ty, 51); eq(n, 2)
end)

test("dragged away: the other kind", function()
    local ch = character(0x120000, true, { { type = 60 }, { type = 47, n = 2 } })
    local s, ty = M.bt_away(ch, peek)
    eq(s, "dragged away"); eq(ty, 60)
end)

test("a freed slot is skipped: only the allocation flags count", function()
    local ch = character(0x130000, true, { { type = 51, n = 1, free = true }, { type = 60 } })
    eq((M.bt_away(ch, peek)), "dragged away")
    local gone = character(0x140000, true, { { type = 51, n = 1, free = true } })
    eq(M.bt_map_diseases(peek, gone + 0x470)[51], nil)
    eq((M.bt_away(gone, peek)), "off the battlefield")
end)

test("the flags behind a pointer past 128 bits", function()
    local ch = character(0x150000, true, { { type = 51, n = 3 } }, { maxbits = 160 })
    local s, ty, n = M.bt_away(ch, peek)
    eq(s, "swept away"); eq(n, 3)
end)

test("a map that doesn't look like one: off the battlefield, all the same", function()
    local ch = character(0x160000, true, { { type = 51 } }, { badkey = true })
    eq(M.bt_map_diseases(peek, ch + 0x470), nil)
    eq((M.bt_away(ch, peek)), "off the battlefield")
    put(0x170000 + 0x5B0, "u8", 1)   -- no map at all
    eq((M.bt_away(0x170000, peek)), "off the battlefield")
    eq(M.bt_away(nil, peek), nil)
    eq(M.bt_away(0, peek), nil)
end)

test("an empty map, and a count out of range", function()
    local ch = character(0x180000, true, {})
    local t = M.bt_map_diseases(peek, ch + 0x470)
    eq(type(t), "table"); eq(next(t), nil)
    put(0x190000 + 0x470 + 0x8, "i32", 500); put(0x190000 + 0x470 + 0x2C, "i32", 512)
    eq(M.bt_map_diseases(peek, 0x190000 + 0x470), nil)
end)

test("as it happens: who was swept away, and who is back", function()
    eq(M.bt_away_event("Cyrus", 51), "Cyrus was swept away")
    eq(M.bt_away_event("Cyrus", 60), "Cyrus was dragged away")
    eq(M.bt_away_event("Cyrus", nil), "Cyrus left the battlefield")
end)

local function panel(ch, hp)
    return { name = "Cyrus", ch = ch, w = { TextHPValue = hp or "2.634", TextHPMaxValue = "2.634",
        TextMPValue = "196", TextMPMaxValue = "200", bp = 2, st = { "HP regeneration" } } }
end

test("keys 6-9: the state right after the name, the rest as before", function()
    local ch = character(0x1A0000, true, { { type = 51, n = 2 } })
    eq(M.bt_party_text(panel(ch)), "Cyrus, swept away, HP 2.634 of 2.634, SP 196 of 200, BP 2. HP regeneration")
    local back = character(0x1B0000, false, {})
    eq(M.bt_party_text(panel(back)), "Cyrus, HP 2.634 of 2.634, SP 196 of 200, BP 2. HP regeneration")
    eq(M.bt_party_text(panel(nil)), "Cyrus, HP 2.634 of 2.634, SP 196 of 200, BP 2. HP regeneration")
end)

local function fit(name) return { name = name, hp = 400, hpmax = 450, sp = 60, spmax = 80, debuffs = {} } end

test("Tab: off the field right after down, before critical HP", function()
    local crit = fit("Ophilia"); crit.hp = 90
    local away = fit("Cyrus"); away.away = "swept away"
    local down = fit("Olberic"); down.dead = true; down.hp = 0
    eq(M.bt_overview_text({ crit, away, down }, {}),
        "Olberic is down. Cyrus: swept away. Ophilia: HP 90 of 450, critical")
end)

test("Tab: what an absent traveler comes back with, in the same line", function()
    local m = fit("Cyrus"); m.away, m.hp, m.debuffs = "swept away", 100, { "poisoned, 2 turns" }
    eq(M.bt_overview_text({ m }, {}), "Cyrus: swept away, HP 100 of 450, critical, poisoned, 2 turns")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
