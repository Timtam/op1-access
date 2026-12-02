-- Unit test of the battle overview (main.lua, M.bt_overview_text, M.bt_member_problems,
-- M.bt_num). The user (2026-12-02): "an overview key in battles that sums up the problems:
-- characters with low health, little SP, status effects". Tab (the pad's L3) says each
-- traveler with something wrong, the worst first, then the enemies broken now.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\battle_overview_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: battle_overview_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local M = {}
local env = setmetatable({
    M = M,
    tr = function(s) return s end,
    trf = function(s, ...) return string.format(s, ...) end,
}, { __index = _G })
for _, name in ipairs({ "placeholder", "bt_member_problems", "bt_overview_text", "bt_num" }) do
    local fn = source:match("(M%." .. name .. " = function%(.-\nend)\n")
    assert(fn, "no M." .. name .. " in main.lua")
    assert(load(fn, "=" .. name, "t", env))()
end
assert(load(source:match("(M%.BT_LOW, M%.BT_CRIT = [%d%.]+, [%d%.]+)\n"), "=limits", "t", env))()

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(got, want)
    assert(got == want, string.format("\n  got:  %s\n  want: %s", tostring(got), tostring(want)))
end
local function fit(name) return { name = name, hp = 400, hpmax = 450, sp = 60, spmax = 80, debuffs = {} } end

test("nobody wrong: it says so", function()
    eq(M.bt_overview_text({ fit("Olberic"), fit("Cyrus") }, {}), "No problems in the party")
end)

test("the worst first: down, critical, low HP, weakened, low SP; else the party's order", function()
    local sp = fit("Tressa"); sp.sp = 10
    local weak = fit("Therion"); weak.debuffs = { "poisoned, 2 turns" }
    local low = fit("Cyrus"); low.hp = 200
    local crit = fit("Ophilia"); crit.hp = 90
    local down = fit("Olberic"); down.dead = true; down.hp = 0
    eq(M.bt_overview_text({ sp, weak, low, crit, down }, {}),
        "Olberic is down. Ophilia: HP 90 of 450, critical. Cyrus: HP 200 of 450. Therion: poisoned, 2 turns. " ..
        "Tressa: SP 10 of 80")
end)

test("all of one traveler's problems in one line", function()
    local m = fit("Cyrus"); m.hp, m.sp, m.debuffs = 100, 8, { "poisoned, 2 turns", "silenced, 1 turn" }
    eq(M.bt_overview_text({ m }, {}), "Cyrus: HP 100 of 450, critical, poisoned, 2 turns, silenced, 1 turn, SP 8 of 80")
end)

test("the limits: half the HP is low, a quarter of the SP is low; just over is fine", function()
    local a, b, c, d = fit("A"), fit("B"), fit("C"), fit("D")
    a.hp, b.hp, c.sp, d.sp = 225, 226, 20, 21
    eq(M.bt_overview_text({ a, b, c, d }, {}), "A: HP 225 of 450. C: SP 20 of 80")
end)

test("the broken enemies come last, also when the party is fine", function()
    eq(M.bt_overview_text({ fit("Olberic") }, { "Frost Bear at 2", "Ice Lizard" }),
        "No problems in the party. Broken: Frost Bear at 2, Ice Lizard")
end)

test("a panel's numbers: separators and the unused copies' placeholders", function()
    eq(M.bt_num("1.234"), 1234)
    eq(M.bt_num("1,234"), 1234)
    eq(M.bt_num("87"), 87)
    eq(M.bt_num("0123456"), nil)
    eq(M.bt_num(nil), nil)
end)

test("unreadable numbers are no problem to report", function()
    local m = { name = "Primrose", debuffs = {} }
    eq(M.bt_overview_text({ m }, {}), "No problems in the party")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
