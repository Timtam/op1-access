-- Unit test of the text clean-up before speech (main.lua): the game's rich-text tags are
-- dropped (M.strip_tags), the words between them kept; lines and pieces become one spoken
-- text (M.join_text), with a full stop only where one thing ends and the next begins.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\text_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: text_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local M = {}
local env = setmetatable({ M = M }, { __index = _G })
for _, name in ipairs({ "strip_tags", "ends_lower_word", "last_char", "ends_in_pause", "goes_on", "join_text" }) do
    local fn = source:match("\n(M%." .. name .. " = function%(.-\nend)\n")
    assert(fn, "no M." .. name .. " in main.lua")
    assert(load(fn, "=" .. name, "t", env))()
end
local function joins(want, ...)
    local got = M.join_text({ ... })
    assert(got == want, "\n  got:  " .. got .. "\n  want: " .. want)
end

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

test("pieces are parted by a full stop, unless one ends in a mark of its own", function()
    joins("Heilung. Kosten: 4 FP", "Heilung", "Kosten: 4 FP")
    joins("Weiter? Ja", "Weiter?", "Ja")
    joins("(Der Angriff misslingt.) Nochmal", "(Der Angriff misslingt.)", "Nochmal")
    joins("Atlasdamm (Flachland). Gefahr 11", "Atlasdamm (Flachland)", "Gefahr 11")
    joins("Und dann … Stille", "Und dann …", "Stille")
end)

test("a value or a name on a line of its own keeps its pause", function()
    joins("Kosten: 8 FP. Trifft alle.", "Kosten: 8 FP\nTrifft alle.")
    joins("Angriff +8. Tempo +2", "Angriff +8\nTempo +2")
    joins("Geburtsort: Hochland. Aufgabe: Wache", "Geburtsort: Hochland\nAufgabe: Wache")
end)

test("a wrapped sentence stays whole, before German nouns too", function()
    joins("Ein Weg führt durch den Wald.", "Ein Weg führt\ndurch den Wald.")
    joins("Dort steht ein altes Herrenhaus.", "Dort steht ein altes\nHerrenhaus.")
    joins("Seit vielen Jahren wohnt Ihr nun schon in dem Tal im Hochland Euer Bruder aber nicht.",
        "Seit vielen Jahren wohnt Ihr nun schon in dem Tal im Hochland\nEuer Bruder aber nicht.")
    joins("Nach Atlasdamm (Flachland) reisen?", "Nach Atlasdamm\n(Flachland) reisen?")
end)

test("a question in quotes, a dash at the end: no full stop behind them", function()
    joins("„Wohin nur?“ Das fragt Ihr Euch.", "„Wohin nur?“\nDas fragt Ihr Euch.")
    joins('"Where to?" You ask yourself.', '"Where to?"\nYou ask yourself.')
    joins("Geht – „Seid vorsichtig.“ – Seit dem Tag wartet Ihr.", "Geht – „Seid vorsichtig.“ –\nSeit dem Tag wartet Ihr.")
    joins('Ein Buch namens "Tiefen". Fünf Seiten', 'Ein Buch namens "Tiefen"', "Fünf Seiten")
end)

test("Chinese: no full stops behind its own marks or inside a wrapped sentence", function()
    joins("２０岁，男性。 你是一名“猎人”， 住在森林里。", "２０岁，男性。\n你是一名“猎人”，\n住在森林里。")
    joins("“到底为什么……” 某天", "“到底为什么……”\n某天")
    joins("对敌方单体 造成伤害。", "对敌方单体\n造成伤害。")
    joins("选择菜单里的 “设置”项目", "选择菜单里的\n“设置”项目")
end)

test("Chinese: values, names in brackets and points of a list keep their pause", function()
    joins("攻击力 +8. 速度 +2", "攻击力 +8\n速度 +2")
    joins("出生地：平原. 职务：向导", "出生地：平原\n职务：向导")
    joins("横扫（剑）. 突进（枪）", "横扫（剑）\n突进（枪）")
    joins("・移动. ・选择", "・移动\n・选择")
    joins("神官. 特有动作", "神官", "特有动作")
end)

test("nothing breaks on empty pieces and broken bytes", function()
    joins("")
    joins("", "", "\n\n")
    joins("Eins. Zwei", "", "Eins", " \n", "Zwei")
    assert(M.join_text({ "ab\200\200", "Cd" }):find("Cd", 1, true))
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
