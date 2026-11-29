-- Unit test of the load question's recognition (main.lua, M.dlg_load_question): only a yes /
-- no question that opens right over the load list starts the wait for a load's fade -- not
-- a chest's "Erhalten: ... [Schliessen]" within a minute of loading (2026-11-29: the radar
-- then stayed silent ~8 s after the first chest of every session).
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\dialog_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: dialog_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local fn = source:match("(M%.dlg_load_question = function%(.-\nend)\n")
assert(fn, "no M.dlg_load_question in main.lua")
local M = {}
assert(load(fn, "=dlg_load_question", "t", { M = M, type = type }))()

local failed, passed = 0, 0
local function test(name, f)
    local ok, err = pcall(f)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

test("the load question: over the load list, yes or no", function()
    assert(M.dlg_load_question(false, 100.0, 100.3, 2) == true)
end)

test("a chest's message a minute after loading is no load question", function()
    assert(M.dlg_load_question(false, 100.0, 140.0, 1) == false, "one answer, 40 s later")
    assert(M.dlg_load_question(false, 100.0, 140.0, 2) == false, "two answers, but not over the list")
    assert(M.dlg_load_question(false, 100.0, 100.3, 1) == false, "over the list, but only one answer")
end)

test("the save list's question is no load; never seen: none", function()
    assert(M.dlg_load_question(true, 100.0, 100.3, 2) == false, "saving")
    assert(M.dlg_load_question(nil, nil, 100.3, 2) == false, "no list seen")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
