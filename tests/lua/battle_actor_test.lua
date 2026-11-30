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

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
