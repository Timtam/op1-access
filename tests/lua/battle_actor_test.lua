-- Unit test of whose name goes in front of a battle action (main.lua, M.bt_action_who and
-- M.help_names). A player's report (2026-11-30, 0.2.0): "When using a skill in battle, the
-- name of the skill is read out instead of the enemy attacking" -- "Olberic: Level Slash",
-- then a Frost Bear's attack as "Level Slash: Attack" (nine times), "Defend: Attack",
-- "Thousand Spears: Attack". The rule for what a command calls (H'aanit's beast, a follower)
-- found the enemy's "Attack" in a help line ("Attack a single foe with an equipped
-- weapon.") and named the command instead. Tressa's hireling came out as the enemy's
-- ("Hoary Bear: Swordplay") or nameless.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\battle_actor_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: battle_actor_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local M = {}
for _, name in ipairs({ "help_names", "help_has_name", "bt_action_who" }) do
    local fn = source:match("(M%." .. name .. " = function%(.-\nend)\n")
    assert(fn, "no M." .. name .. " in main.lua")
    assert(load(fn, "=" .. name, "t", { M = M, ipairs = ipairs }))()
end

local failed, passed = 0, 0
local function test(name, f)
    local ok, err = pcall(f)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(got, want, what)
    assert(got == want, string.format("%s: %s, not %s", what or "name", tostring(got), tostring(want)))
end

-- characters (addresses as the battle manager gives them)
local OLB, TRE, HAA, OPH, BEAR, BEAST, NEWEN = 0x10, 0x20, 0x30, 0x40, 0x100, 0x200, 0x300

test("the report: a Frost Bear's attack after Level Slash is the bear's (the manager names it)", function()
    local prev = { name = "Level Slash", mine = true, t = 10, item = "Level Slash", actor = OLB,
        help = nil }   -- (the top row's help was said, not Level Slash's: not this row's)
    local who, mine = M.bt_action_who("Attack", { kind = "enemy", name = "Frost Bear", addr = BEAR, active = BEAR },
        prev, 14.1, 0, nil)
    eq(who, "Frost Bear"); eq(mine, false, "mine")
end)

test("the report without the manager: neither a stale help nor Thousand Spears' own names the attack", function()
    local a = { kind = "guess", name = "Townsperson" }
    for _, h in ipairs({ "Attack a single foe with an equipped weapon.",
                         "Attack random foes with a polearm 5 to 10 times." }) do
        local prev = { name = "Thousand Spears", mine = true, t = 10, item = "Thousand Spears", help = h }
        eq(M.bt_action_who("Attack", a, prev, 16.5, 0, nil), "Townsperson")
        prev = { name = "Defend", mine = true, t = 10, item = "Defend", help = h }
        eq(M.bt_action_who("Attack", a, prev, 11.1, 0, nil), "Townsperson")
    end
end)

test("our own command is ours", function()
    local who, mine = M.bt_action_who("Level Slash", { kind = "party", name = "Olberic", addr = OLB, active = OLB, mine = true },
        { name = "Attack", mine = false, t = 3 }, 10, 0, nil)
    eq(who, "Olberic"); eq(mine, true, "mine")
end)

test("Tressa's hireling: its attack goes by the row it was hired from", function()
    local prev = { name = "Veteran Soldier", mine = true, t = 10, item = "Veteran Soldier", actor = TRE }
    -- the manager may name Tressa (her turn), nobody, or the hireling itself
    eq(M.bt_action_who("Swordplay", { kind = "party", name = "Tressa", addr = TRE, active = TRE }, prev, 11.12, 0, nil),
        "Veteran Soldier")
    eq(M.bt_action_who("Swordplay", { kind = "none", addr = 0, active = TRE }, prev, 11.12, 0, nil), "Veteran Soldier")
    eq(M.bt_action_who("Swordplay", { kind = "other", addr = 0x999, active = TRE }, prev, 11.12, 0, nil),
        "Veteran Soldier")
end)

test("H'aanit's beast: its skill goes by the beast's row", function()
    local prev = { name = "Linde", mine = true, t = 10, item = "Linde", actor = HAA,
        help = "Feger (Schwertangriff). Anspringen (Stangenwaffenangriff)" }
    eq(M.bt_action_who("Anspringen", { kind = "other", addr = BEAST, active = HAA }, prev, 10.2, 0, nil), "Linde")
    eq(M.bt_action_who("Feger", { kind = "party", name = "H'aanit", addr = HAA, active = HAA }, prev, 10.2, 0, nil),
        "Linde")
    -- without the manager: by the help line (the duel's lone "Junger Jäger" got it before)
    eq(M.bt_action_who("Feger", { kind = "guess", name = "Junger Jäger" }, prev, 10.2, 0, nil), "Linde")
end)

test("someone new in another's turn is no follow-up (an enemy just called in)", function()
    local prev = { name = "Level Slash", mine = true, t = 10, item = "Level Slash", actor = OLB }
    eq(M.bt_action_who("Attack", { kind = "other", addr = NEWEN, active = NEWEN }, prev, 11, 0, nil), nil)
end)

test("a traveler acting again later or after someone else keeps her own name", function()
    local prev = { name = "Level Slash", mine = true, t = 10, item = "Level Slash", actor = OLB }
    eq(M.bt_action_who("Attack", { kind = "party", name = "Olberic", addr = OLB, active = OLB }, prev, 20, 0, nil),
        "Olberic")
    eq(M.bt_action_who("Counter", { kind = "party", name = "Cyrus", addr = 0x50, active = BEAR }, prev, 11, 0, nil),
        "Cyrus")
end)

test("a follower: by the manager, or by her row's help when it can't be read", function()
    local prev = { name = "Rufen", mine = true, t = 10, item = "Meryls Mutter", actor = OPH, sup_n = 0,
        help = "Physischer Boost" }
    eq(M.bt_action_who("Gebet", { kind = "follower", name = "Kleriker", addr = 0x60, active = OPH }, prev, 12.3, 1,
        "Kleriker"), "Kleriker")
    eq(M.bt_action_who("Physischer Boost", { kind = "guess", name = "Ghisarma" }, prev, 12.3, 1, "Meryls Mutter"),
        "Meryls Mutter")
    -- (her list unreadable: the row)
    eq(M.bt_action_who("Physischer Boost", { kind = "guess", name = "Ghisarma" }, prev, 12.3, 0, nil), "Meryls Mutter")
end)

test("a message has no name in front", function()
    eq(M.bt_action_who("Ihr habt die Bestie gefangen!", { kind = "enemy", name = "Murmeltier", addr = BEAR }, nil, 1, 0,
        nil), nil)
    eq(M.bt_action_who("You collected ⑳3,958!", { kind = "party", name = "Tressa", addr = TRE }, nil, 1, 0, nil), nil)
end)

test("before the first menu nobody is guessed", function()
    eq(M.bt_action_who("Study Foe", nil, nil, 1, 0, nil), nil)
    eq(M.bt_action_who("Gegner studieren", { kind = "none", addr = 0, active = 0 }, nil, 1, 0, nil), nil)
end)

test("help lines: a beast's skills, a follower's ability, no names in a sentence", function()
    local n = M.help_names("Feger (Schwertangriff). Anspringen (Stangenwaffenangriff)")
    eq(#n, 2, "count"); eq(n[1], "Feger"); eq(n[2], "Anspringen")
    n = M.help_names("Physischer Boost")
    eq(#n, 1, "count"); eq(n[1], "Physischer Boost")
    eq(#M.help_names("Attack a single foe with an equipped weapon."), 0, "a sentence")
    eq(#M.help_names("Go on the defensive to reduce damage taken, and act earlier next turn."), 0, "a sentence")
    n = M.help_names("横扫（剑攻击）。猛扑（枪攻击）")
    eq(#n, 2, "count (full-width)"); eq(n[1], "横扫"); eq(n[2], "猛扑")
    eq(M.help_has_name("Attack random foes with a polearm 5 to 10 times.", "Attack"), false, "Attack in a sentence")
end)

-- THE GAME'S OWN EXTRA ACTIONS (M.bt_doer; user 2026-12-21: "Geduld" said as Ophilia's,
-- Cyrus's or "Angriff: Geduld" -- always Therion's -- and "Angriff: Doppelschlag" 52 times).
-- The battle manager in fake memory: its ActionParam (the action it plays) and its turn
-- order (BattleActionOrderBP, ActionOrder).
local D = {}   -- the doer's code in its own table, with the memory it reads
do
    local function grab(pat, what)
        local s = source:match(pat)
        assert(s, "no " .. what .. " in main.lua")
        return s
    end
    local code = table.concat({
        grab("M%.BT_ACTIVE, M%.BT_ORDER, M%.BT_ROUND, M%.BT_NEXT = [^\n]+", "M.BT_ORDER"),
        grab("M%.BT_PARAM, M%.BT_PARAM_ID, [^\n]+", "M.BT_PARAM"),
        grab("M%.BT_EXTRA = %b{}", "M.BT_EXTRA"),
        grab("M%.BT_LAST_ACT = \"[^\"]+\"", "M.BT_LAST_ACT"),
        grab("(M%.bt_array = function%(.-\nend)\n", "M.bt_array"),
        grab("(M%.bt_first_again = function%(.-\nend)\n", "M.bt_first_again"),
        grab("(M%.bt_doer = function%(.-\nend)\n", "M.bt_doer"),
    }, "\n")
    D.mem = {}
    D.shim = { Peek = function(a, ty) return D.mem[a] end }
    D.M = { bt = { mgr_h = "h" }, kept = function(h) return h and "mgr" or nil end,
        addr_of = function(o) return o == "mgr" and D.MGR or nil end,
        game_lang = function() return "de" end,
        gt_label = function(l) return l == "BT_ABI_NAME_144" and "Geduld" or nil end,
        gametext = function(c, n) return D.texts[c] end,
        bt_enemies = function() return D.enemies end, bt_party = function() return D.party end }
    assert(load(code, "=doer", "t", { M = D.M, shim = D.shim, ipairs = ipairs, table = table }))()
end
local THE, CYR, OPH2, HAA2, OLB2, WOLF = 0x1000, 0x1100, 0x1200, 0x1300, 0x1400, 0x2000
D.MGR, D.ORD, D.ARR = 0x10000, 0x20000, 0x30000
D.party = { { addr = CYR, name = "Cyrus" }, { addr = THE, name = "Therion" }, { addr = OPH2, name = "Ophilia" },
    { addr = HAA2, name = "H'aanit" }, { addr = OLB2, name = "Olberic" } }
D.enemies = { { addr = WOLF, name = "Ergrauter Heuler" } }
D.texts = { [11] = "Doppelschlag", [12] = "Auge um Auge", [13] = "Anspringen", [14] = "Wunden heilen" }
-- the round's order as the manager holds it
local function order(list)
    D.mem[D.MGR + D.M.BT_ORDER] = D.ORD
    D.mem[D.ORD + D.M.BT_ROUND], D.mem[D.ORD + D.M.BT_ROUND + 8] = D.ARR, #list
    for i, a in ipairs(list) do D.mem[D.ARR + 8 * (i - 1)] = a end
end
-- the action it plays: doer, AbilityID, its name's label (a text id here), an extra action?
local function param(doer, id, name, extra)
    D.mem[D.MGR + D.M.BT_PARAM] = doer
    D.mem[D.MGR + D.M.BT_PARAM_ID] = id
    D.mem[D.MGR + D.M.BT_PARAM_NAME], D.mem[D.MGR + D.M.BT_PARAM_NAME + 4] = name, 0
    D.mem[D.MGR + D.M.BT_PARAM_ADD] = extra and 1 or 0
end

test("Geduld: the traveler put first in the round's order, not whoever acted last", function()
    D.M.bt_la_lang = nil
    param(OPH2, 2001, 14, false)   -- (Ophilia's Wunden heilen still in the ActionParam)
    order({ THE, CYR, WOLF, THE, OPH2, HAA2 })
    local who, why = D.M.bt_doer("Geduld")
    eq(who, "Therion"); eq(why, "first in the order", "why")
end)

test("Geduld for two: both put first, the later one in front", function()
    order({ HAA2, THE, CYR, WOLF, THE, OPH2, HAA2 })
    eq(D.M.bt_doer("Geduld"), "H'aanit, Therion")
    -- (one who doesn't come again later wasn't put first: the round's own start)
    order({ THE, CYR, WOLF, THE, OPH2, HAA2 })
    eq(D.M.bt_doer("Geduld"), "Therion")
end)

test("Geduld without a traveler first in the order: no doer (the usual rules)", function()
    order({ WOLF, THE, CYR })
    eq(D.M.bt_doer("Geduld"), nil)
end)

test("Doppelschlag after Therion's attack: Therion's (the action's own doer)", function()
    param(THE, 1003, 11, true)
    local who, why = D.M.bt_doer("Doppelschlag")
    eq(who, "Therion"); eq(why, "extra action 1003", "why")
end)

test("a counter in an enemy's turn: the traveler who counters", function()
    param(OLB2, 1001, 12, true)
    eq(D.M.bt_doer("Auge um Auge"), "Olberic")
end)

test("a beast's skill, an ordinary action, a banner of something else: no doer from here", function()
    param(HAA2, 5012, 13, true)   -- (H'aanit's beast: an extra action of hers, its own ID)
    eq(D.M.bt_doer("Anspringen"), nil, "the beast's skill")
    param(OPH2, 1004, 14, false)
    eq(D.M.bt_doer("Wunden heilen"), nil, "not an extra action")
    param(THE, 1003, 11, true)
    eq(D.M.bt_doer("Ihr habt die Bestie gefangen!"), nil, "the banner isn't the action's")
    D.mem[D.MGR + D.M.BT_PARAM] = 0x7777
    eq(D.M.bt_doer("Doppelschlag"), nil, "a doer no list knows")
end)

test("no manager: no doer", function()
    D.M.bt.mgr_h = nil
    eq(D.M.bt_doer("Geduld"), nil)
    D.M.bt.mgr_h = "h"
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
