-- Unit test of the translations' game words (lang/*.po, read with main.lua's own M.po_parse).
-- The user (2026-12-23): the German translation still called FP and GP by other names --
-- "FP stehlen, 30 SP" in one breath. The game's text tables (GameText) name the values:
--   English and Chinese  HP  SP  BP  JP   EXP
--   German               GP  FP  BP  LBP  ERF
-- and a translation must say the same, or the mod's lines and the game's don't fit together.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\lang_test.lua scripts\Mods\OP1Access\Scripts\main.lua

local main_path = assert(arg[1], "usage: lang_test.lua <main.lua>")
local function read(path)
    local f = assert(io.open(path, "rb"))
    local s = f:read("a")
    f:close()
    return s
end
local source = read(main_path)
local M = {}
local env = setmetatable({ M = M }, { __index = _G })
for _, name in ipairs({ "po_unescape", "po_parse" }) do
    local fn = source:match("(M%." .. name .. " = function%(.-\nend)\n")
    assert(fn, "no M." .. name .. " in main.lua")
    assert(load(fn, "=" .. name, "t", env))()
end
local lang_dir = (main_path:match("^(.*[\\/])") or "") .. "lang/"
local cats = {}
for _, l in ipairs({ "de", "zh_cn" }) do cats[l] = M.po_parse(read(lang_dir .. l .. ".po")) end

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
-- how often a whole word is in a text ("HP" in "HP %d of %d", not in "SHPX")
local function count(text, word)
    local _, n = text:gsub("%f[%w]" .. word .. "%f[%W]", "")
    return n
end
-- every text of a catalog with its translation; a plural's two forms count as one
local function each(cat, fn)
    local n = 0
    for id, t in pairs(cat) do
        for _, s in ipairs(type(t) == "table" and t or { t }) do fn(id, s) end
        n = n + 1
    end
    assert(n > 500, "only " .. n .. " translations read")
end
local function none(bad) assert(#bad == 0, "\n  " .. table.concat(bad, "\n  ")) end

test("German: the values are called as the game calls them, GP, FP, BP, LBP and ERF", function()
    local bad, seen = {}, 0
    each(cats.de, function(id, s)
        for en, de in pairs({ HP = "GP", SP = "FP", BP = "BP", JP = "LBP", EXP = "ERF" }) do
            seen = seen + count(id, en)
            if count(id, en) ~= count(s, de) or (en ~= de and count(s, en) > 0) then
                bad[#bad + 1] = id .. " -> " .. s
            end
        end
        if count(s, "LP") > 0 then bad[#bad + 1] = id .. " -> " .. s end
    end)
    none(bad)
    assert(seen > 10, "only " .. seen .. " values found")
end)

test("German: skills, items, jobs and stats by the game's words", function()
    -- the game has Fertigkeiten, Objekte, Laufbahnen, Genauigkeit, elementarer Angriff and
    -- physische / elementare Verteidigung; it uses none of these for them
    local bad = {}
    each(cats.de, function(id, s)
        for _, w in ipairs({ "Fähigkeit", "Gegenst", "Beruf", "[Aa]bwehr", "Treffsicher", "Elementarangriff" }) do
            if s:find(w) then bad[#bad + 1] = id .. " -> " .. s end
        end
    end)
    none(bad)
end)

test("Chinese: the same letters as in English", function()
    local bad = {}
    each(cats.zh_cn, function(id, s)
        for _, v in ipairs({ "HP", "SP", "BP", "JP" }) do
            if count(id, v) ~= count(s, v) then bad[#bad + 1] = id .. " -> " .. s end
        end
        if count(s, "LBP") > 0 then bad[#bad + 1] = id .. " -> " .. s end
    end)
    none(bad)
end)

test("English: no value has a German name", function()
    local bad = {}
    each(cats.de, function(id)
        for _, v in ipairs({ "GP", "FP", "LBP", "ERF" }) do
            if count(id, v) > 0 then bad[#bad + 1] = id end
        end
    end)
    none(bad)
end)

test("no value is named in the code past the translation", function()
    -- (the skills list said ', 398 LBP' in every language)
    local bad, n = {}, 0
    for line in source:gmatch("([^\n]*)\n") do
        n = n + 1
        if not line:match("^%s*%-%-") then
            for lit in line:gsub("%s%-%-%s.*$", ""):gmatch('"([^"]*)"') do
                for _, v in ipairs({ "GP", "FP", "LBP", "ERF" }) do
                    if count(lit, v) > 0 then bad[#bad + 1] = n .. ": " .. lit end
                end
            end
        end
    end
    none(bad)
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
