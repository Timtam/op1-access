-- Unit test of the text clean-up before speech (main.lua): the game's rich-text tags are
-- dropped (M.strip_tags), the words between them kept.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\text_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: text_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local fn = source:match("(M%.strip_tags = function%(s%).-\nend)\n")
assert(fn, "no M.strip_tags in main.lua")
local M = {}
assert(load(fn, "=strip_tags", "t", { M = M }))()

local failed, passed = 0, 0
local function test(name, f)
    local ok, err = pcall(f)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

test("italic spans: the tags go, the words and spaces stay", function()
    local s = 'hinter dem Buch <span style="italic">Aus</> <span style="italic">den</> <span style="italic">Tiefen</> aufzudecken'
    local t = M.strip_tags(s)
    assert(t == "hinter dem Buch Aus den Tiefen aufzudecken", t)
end)

test("an image tag goes; text without tags is unchanged", function()
    assert(M.strip_tags('Drücke <img id="Confirm"/> zum Bestätigen') == "Drücke  zum Bestätigen")
    assert(M.strip_tags("Kosten: 8 FP") == "Kosten: 8 FP")
end)

test("a lone < or > that is no tag stays", function()
    assert(M.strip_tags("1 < 2") == "1 < 2")
    assert(M.strip_tags("<- zurück") == "<- zurück")
    assert(M.strip_tags("a > b") == "a > b")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
