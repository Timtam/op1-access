-- Unit test of the battle status effects (main.lua, M.bt_disease_read, M.bt_disease_words,
-- M.bt_list_statuses, M.bt_party_effects). The user (2026-12-17): "Tab in battle: the
-- statuses -- unconscious, poisoned -- are always badly out of date". The icons stay as
-- they were when a character's last effect ends, so the panels' own status lists
-- (TArray<ExecDiseaseHandler>) are read now, raw; here from a fake memory.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\battle_status_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: battle_status_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local M = {}
local logged = {}
local env = setmetatable({
    M = M,
    N_ = function(s) return s end,
    tr = function(s) return s end,
    trf = function(s, ...) return string.format(s, ...) end,
    trn = function(one, many, n) return string.format(n == 1 and one or many, n) end,
    log = function(s) logged[#logged + 1] = s end,
}, { __index = _G })
for _, pat in ipairs({ "(M%.STATUS_UP = %b{})", "(M%.STATUS_DOWN = %b{})", "(M%.BT_DISEASE = %b{})",
    "(M%.BT_ENCHANT = %b{})", "(M%.BT_HANDLER, M%.BT_FATAL_POISON = 0x%x+, 0x%x+)",
    "(M%.BT_BUFF_LIST, M%.BT_DEBUFF_LIST, M%.BT_ENEMY_LIST = 0x%x+, 0x%x+, 0x%x+)" }) do
    local chunk = source:match(pat)
    assert(chunk, "no " .. pat .. " in main.lua")
    assert(load(chunk, "=table", "t", env))()
end
for _, name in ipairs({ "bt_status_words", "bt_statuses", "bt_disease_read", "bt_disease_words",
    "bt_list_statuses", "bt_fatal_poison", "bt_row_shown", "bt_party_effects", "bt_party_statuses", "bt_enemy_statuses",
    "bt_debuffs" }) do
    local fn = source:match("(M%." .. name .. " = function%(.-\nend)\n")
    assert(fn, "no M." .. name .. " in main.lua")
    assert(load(fn, "=" .. name, "t", env))()
end

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(got, want)
    assert(got == want, string.format("\n  got:  %s\n  want: %s", tostring(got), tostring(want)))
end
local function words(l)
    local out = {}
    for _, e in ipairs(l or {}) do out[#out + 1] = type(e) == "table" and e.s or e end
    return table.concat(out, "; ")
end

-- fake memory: mem[addr] = { kind = value }; a read of anything not written fails (nil)
local mem = {}
local function put(a, kind, v) mem[a] = mem[a] or {}; mem[a][kind] = v end
local function peek(a, kind) return mem[a] and mem[a][kind or "i32"] end
-- an ExecDiseaseHandler at base: e = { type, n, perm, turn (default true), adv }
local function handler(base, e)
    put(base + 0x0, "u8", 1)
    put(base + 0x1, "u8", e.perm and 1 or 0)
    put(base + 0x20, "u8", e.type)
    put(base + 0x21, "u8", 0)
    put(base + 0x23, "u8", e.turn == false and 0 or 1)
    put(base + 0x25, "u8", 0)
    put(base + 0x28, "i32", e.adv or 0)
    put(base + 0x40, "i32", e.n or 0)
end
-- a TArray of handlers at obj+off, its data at data
local function list(obj, off, data, entries)
    put(obj + off, "ptr", #entries > 0 and data or 0)
    put(obj + off + 8, "i32", #entries)
    for i, e in ipairs(entries) do handler(data + (i - 1) * M.BT_HANDLER, e) end
end
local function read(entries)
    mem = {}
    list(0x1000, 0, 0x5000, entries)
    return M.bt_disease_read(peek, peek(0x1000, "ptr"), peek(0x1008, "i32"))
end
local function said(entries, fatal, party)
    local out = {}
    for _, e in ipairs(read(entries)) do
        local s = M.bt_disease_words(e, fatal, party)
        if s then out[#out + 1] = s end
    end
    return table.concat(out, "; ")
end

test("an empty list says nothing: the effect that just ended is gone", function()
    local l = read({})
    eq(type(l), "table")
    eq(#l, 0)
    eq(#M.bt_disease_read(peek, 0, 0), 0)
end)

test("ailments with their turns", function()
    eq(said({ { type = 6, n = 1 }, { type = 0, n = 3 }, { type = 1, n = 2 } }),
        "unconscious, 1 turn; poisoned, 3 turns; silenced, 2 turns")
end)

test("the battle's fatal poison is the worse one", function()
    eq(said({ { type = 0, n = 2 } }, true), "badly poisoned, 2 turns")
end)

test("a permanent effect has no number; a traveler's regenerations show theirs", function()
    eq(said({ { type = 20, n = 3, perm = true } }), "physical attack up")
    eq(said({ { type = 36, n = 2, perm = true }, { type = 37, n = 1, perm = true } }, false, true),
        "HP regeneration, 2 turns; SP regeneration, 1 turn")
    eq(said({ { type = 36, n = 2, perm = true } }, false, false), "HP regeneration")
end)

test("an effect that counts no turns says how often", function()
    eq(said({ { type = 10, n = 2, turn = false }, { type = 9, n = 1, turn = false } }), "counter, 2 times; reflect, 1 time")
    eq(said({ { type = 39, n = 0, turn = false } }), "auto revive")
end)

test("an enchantment by its element; an unknown element and types without an icon: nothing", function()
    eq(said({ { type = 19, adv = 2, n = 3 }, { type = 19, adv = 1, n = 1 } }), "ice enchant, 3 turns; fire enchant, 1 turn")
    eq(said({ { type = 19, adv = 9, n = 3 }, { type = 7, n = 2 }, { type = 84, n = 1 } }), "")
end)

test("a list that doesn't look like the struct is no list", function()
    mem = {}
    list(0x1000, 0, 0x5000, { { type = 6, n = 1 } })
    put(0x5000 + 0x23, "u8", 7)   -- a bool that isn't one: another layout
    eq(M.bt_disease_read(peek, 0x5000, 1), nil)
    list(0x1000, 0, 0x5000, { { type = 6, n = 5000 } })
    eq(M.bt_disease_read(peek, 0x5000, 1), nil)
    eq(M.bt_disease_read(peek, 0x5000, 40), nil)   -- too many
    eq(M.bt_disease_read(peek, 0x5000, -1), nil)
    eq(M.bt_disease_read(peek, 0, 2), nil)          -- no data
    eq(M.bt_disease_read(peek, 0x9000, 1), nil)     -- unreadable memory
    eq(M.bt_disease_read(peek, 0x5000, nil), nil)
end)

-- the panels: a fake shim over the fake memory, widgets with an address and visibility
env.shim = { Peek = function(a, kind) return peek(a, kind) end }
M.bt = {}
M.addr_of = function(o) return o and o.addr end
M.bt_manager = function() return nil end
M.wvis = function(w) return w and w.vis end
local function panel(addr, debuffs, buffs)
    mem = {}
    list(addr, M.BT_DEBUFF_LIST, 0x6000, debuffs)
    list(addr, M.BT_BUFF_LIST, 0x7000, buffs)
    return { addr = addr }
end

test("a traveler: debuffs first, then buffs, each once; the raw entries for the log", function()
    local w = panel(0x2000, { { type = 6, n = 1 }, { type = 0, n = 3 }, { type = 0, n = 2 } }, { { type = 20, n = 2 } })
    local l, raw = M.bt_party_effects(w)
    eq(words(l), "unconscious, 1 turn; poisoned, 3 turns; physical attack up, 2 turns")
    eq(raw, "6/1 0/3 0/2 20/2")
    local d = M.bt_debuffs(w)
    eq(table.concat(d, "; "), "unconscious, 1 turn; poisoned, 3 turns")
end)

test("the battle manager's IsFatalPoison makes the poison the worse one", function()
    local w = panel(0x2000, { { type = 0, n = 2 } }, {})
    M.bt_manager = function() return { addr = 0x4000 } end
    put(0x4000 + M.BT_FATAL_POISON, "u8", 1)
    eq(words((M.bt_party_effects(w))), "badly poisoned, 2 turns")
    put(0x4000 + M.BT_FATAL_POISON, "u8", 0)
    eq(words((M.bt_party_effects(w))), "poisoned, 2 turns")
    M.bt_manager = function() return nil end
end)

test("the last effect over: nothing, whatever the icons still show", function()
    local w = panel(0x2000, {}, {})
    w.DebuffIcon_00 = { stale = true }
    M.bt_icon_status = function() return "unconscious, 1 turn", "Down" end
    local l, raw = M.bt_party_effects(w)
    eq(words(l), "")
    eq(raw, "")
    eq(#M.bt_party_statuses(w), 0)
end)

test("an unreadable list: the icons of the rows shown, logged once", function()
    logged = {}
    M.bt = {}
    local w = panel(0x2000, { { type = 6, n = 1 } }, {})
    put(0x6000 + 0x1, "u8", 9)
    w.DebuffIconPanel = { vis = 1 }   -- collapsed: its icons are left-overs
    w.BuffIconPanel = { vis = 0 }
    w.DebuffIcon_00 = { s = "unconscious, 1 turn", dir = "Down" }
    w.BuffIcon_00 = { s = "physical attack up, 2 turns", dir = "Up" }
    M.bt_icon_status = function(ic) return ic.s, ic.dir end
    local l, raw = M.bt_party_effects(w)
    eq(words(l), "physical attack up, 2 turns")
    eq(raw, "icons")
    M.bt_party_effects(w)
    eq(#logged, 1)
    eq(logged[1], "BT status list +0x3E8 unreadable: the icons instead")
end)

test("an enemy: its one list; without it the two icons, only from a row shown", function()
    mem = {}
    local w = { addr = 0x3000 }
    list(0x3000, M.BT_ENEMY_LIST, 0x8000, { { type = 21, n = 2 }, { type = 12, n = 1, turn = false } })
    eq(table.concat(M.bt_enemy_statuses(w), "; "), "physical attack down, 2 turns; invincible, 1 time")
    put(0x3000 + M.BT_ENEMY_LIST + 8, "i32", 99)
    w.BuffIconPanel = { vis = 1 }
    w.StateIcon01 = { s = "asleep, 1 turn", dir = "Down" }
    eq(#M.bt_enemy_statuses(w), 0)
    w.BuffIconPanel.vis = 0
    eq(table.concat(M.bt_enemy_statuses(w), "; "), "asleep, 1 turn")
end)

test("a name the tables don't know is still said", function()
    eq(M.bt_status_words("Up", "Foo", 2), "Foo up, 2 turns")
    eq(M.bt_status_words("Down", "Bar", nil), "Bar down")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
