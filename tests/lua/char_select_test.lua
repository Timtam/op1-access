-- Unit test of the character select (main.lua, poll_character_select and M.cs_*). The user
-- (2026-12-23) still didn't like what it said, and the README spoke of a momentum the screen
-- doesn't have. The game's side is played here as its Blueprint does it (TitlePlayerSelect_C:
-- UpdateInputMove, SetCursorOffset, AddPlayerPosition, SelectButton ... frame by frame, 60 a
-- second), the mod's polls run on top of it every 50 ms, and a hand presses keys: what is
-- said, when, and whether following it leads to the traveler.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\char_select_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: char_select_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local function cut(what, pattern) return (assert(source:match(pattern), "main.lua has no " .. what)) end
local function between(what, from, to)
    local i = assert(source:find(from, 1, true), "main.lua has no " .. what)
    local j = assert(source:find(to, i, true), "main.lua: no end of " .. what)
    return source:sub(i, j - 1)
end
local PARTS = {
    cut("M.TRAVELERS", "\n(M%.TRAVELERS = {.-}\n)"),
    cut("ends_lower_word", "\n(M%.ends_lower_word = function%(.-\nend)\n"),
    cut("last_char", "\n(M%.last_char = function%(.-\nend)\n"),
    cut("ends_in_pause", "\n(M%.ends_in_pause = function%(.-\nend)\n"),
    cut("goes_on", "\n(M%.goes_on = function%(.-\nend)\n"),
    cut("join_text", "\n(M%.join_text = function%(.-\nend)\n"),
    cut("join_sentences", "\n(M%.join_sentences = function%(.-end)\n"),
    cut("HINT_DELAY", "\n(M%.HINT_DELAY = %d+)"),
    "read_text_block = " .. cut("read_text_block", "\nlocal (function read_text_block%(.-\nend)\n"):gsub("function read_text_block", "function", 1),
    between("the character select", "M.CS_FAST = ", "-- Page Up/Down serve several screens from ONE binding"),
    "poll_active_menu = " .. cut("poll_active_menu", "\nlocal (function poll_active_menu%(.-\nend)\n"):gsub("function poll_active_menu", "function", 1),
}

-- the eight, in the order the game goes through them: number (EPlayableCharacterID, from 1),
-- where they stand on the map
local EIGHT = {
    { "Ophilia", 7, -60, -280 }, { "Cyrus", 3, 160, -120 }, { "Tressa", 2, 510, 270 }, { "Olberic", 1, 480, 700 },
    { "Primrose", 4, -50, 600 }, { "Alfyn", 8, -740, 440 }, { "Therion", 6, -870, 184 }, { "H'aanit", 5, -500, -340 },
}
local VK = { left = 0x25, up = 0x26, right = 0x27, down = 0x28, w = 0x57, a = 0x41, s = 0x53, d = 0x44 }
local DIR = { left = { -1, 0 }, right = { 1, 0 }, up = { 0, -1 }, down = { 0, 1 }, a = { -1, 0 }, d = { 1, 0 }, w = { 0, -1 }, s = { 0, 1 } }

local function setup()
    local T = { now = 100, said = {}, held = {}, stick = nil, frame = 0, hooks = {}, sounds = 0 }
    local function text(get) return { GetText = function() return { ToString = function() return get() end } end } end
    local function ft(s) return { ToString = function() return s end } end

    -- THE GAME: the screen
    local cur, scroll, items = { X = 0, Y = 0 }, { X = 0, Y = 0 }, {}
    for i, e in ipairs(EIGHT) do items[i - 1] = { X = e[3], Y = e[4] } end
    local shown = 0           -- whose texts the panel holds (0: the design's "1234")
    local function panel(get) return text(function() return shown == 0 and "1234" or get(EIGHT[shown]) end) end
    local W = { Sequence = 3, SelectButtonCheck = false, FindingPlayer = false, Select = 0, PlayerPositionMoved = scroll,
        PlayerSelectCursor_41 = { RenderTransform = { Translation = cur } },
        PlayerPanel_147 = { NameText = panel(function(e) return e[1] end), JobText = panel(function(e) return "Job of " .. e[1] end),
            FieldCommandText = text(function() return "Path Action" end), FieldCommand = panel(function(e) return "Act" .. e[2] end),
            SpecificText = text(function() return "Talent" end), Specific = panel(function(e) return "Gift" .. e[2] end),
            PlayerDetail = panel(function(e) return "Your name is " .. e[1] .. ".\n\nYou live by the\nsea of tests." end) },
        IsValid = function() return true end }
    W.ItemPlayerPosition = { ForEach = function(_, fn)
        for i = 0, 7 do fn(i + 1, { get = function() return items[i] end }) end
    end }
    T.W, T.cur, T.scroll, T.items = W, cur, scroll, items
    local first, jump, zoom = true, false, 0     -- FirstSelect, SelectCharacter, AnimationTime
    local function add_position(x, y)
        if x > 0 and not jump and scroll.X < -600 or x <= 0 and not jump and scroll.X > 1000 then x = 0 end
        if y > 0 and not jump and scroll.Y < -700 or y <= 0 and not jump and scroll.Y > 350 then y = 0 end
        for i = 0, 7 do items[i].X, items[i].Y = items[i].X - x, items[i].Y - y end
        scroll.X, scroll.Y = scroll.X - x, scroll.Y - y
    end
    local function cursor_offset(x, y)
        local nx, ny = 100, -100
        if not jump then nx, ny = math.max(math.min(x, 100), -100), math.max(math.min(y, 100), -100) end
        add_position(x - nx, y - ny)
        jump = false
        return nx, ny
    end
    local function tick(dt)
        if W.Sequence == 3 then
            zoom = zoom + dt
            if zoom >= 0.6 then W.Sequence = 0 end
        elseif W.Sequence == 0 then
            W.SelectButtonCheck = true
            local ix, iy = 0, 0
            for k in pairs(T.held) do ix, iy = ix + DIR[k][1], iy + DIR[k][2] end
            if T.stick then ix, iy = T.stick[1], T.stick[2] end
            local x, y = cur.X, cur.Y
            if not jump then x, y = x + ix * dt * 500, y + iy * dt * 500 end
            x, y = cursor_offset(x, y)
            local find = false
            for i = 0, 7 do
                local dx, dy = items[i].X - x, items[i].Y - y
                if math.sqrt(dx * dx + dy * dy) < 45 then
                    x, y = x + (dx + 20) * 0.05, y + (dy - 40) * 0.05
                    W.Select, find = i, true
                    break
                end
            end
            cur.X, cur.Y = x, y
            if W.FindingPlayer ~= find then
                shown, first, W.FindingPlayer = W.Select + 1, false, find
            end
        elseif W.Sequence == 1 and not T.dialog then
            W.Sequence = T.answer == 0 and 4 or 0
        end
    end
    local function select_button(i)
        if not W.SelectButtonCheck then return end
        W.Select, shown = i, i + 1
        cur.X, cur.Y = items[i].X, items[i].Y
        T.sounds, W.SelectButtonCheck, first = T.sounds + 1, false, false
    end
    W.SelectDownMove = function() select_button(first and 0 or (W.Select + 1) % 8); jump = true end
    W.SelectUpMove = function() select_button(first and 0 or (W.Select - 1) % 8); jump = true end

    -- THE MOD
    local M = { handle_ok = function() return true end, sw_ok = function() return true end, fg_guard = function(fn) return fn end,
        gt_label = function(l)
            if l == "TITLE_PLAYER_HELP_DETAIL" then return "Choose a traveler to begin your journey." end
            local id = tonumber(l:match("^ePLAYABLE_CHARA_NAME_0(%d)$"))
            for _, e in ipairs(EIGHT) do if e[2] - 1 == id then return e[1] end end
        end }
    M.get_active_screen = function() if T.dialog then return T.dialog, "UICommonDialogBP_C" end end
    T.M = M
    local env = setmetatable({ M = M, OP1_NO_CS = false, dlg_visible = false, POLL_ANNOUNCE_SETTLE = 4, pending_polled_n = 0,
        TITLE_FLOW = { TitlePlayerSelect_C = true }, scene_widgets = { { W, "TitlePlayerSelect_C", "Character select", 1, 1 } },
        widget_is_visible = function() return T.hidden ~= true end, class_name_of = function() return nil end,
        poll_title_selection = function() end, N_ = function(s) return s end, tr = function(s) return s end,
        trf = function(s, ...) return string.format(s, ...) end, log = function() end,
        ftext_to_string = function(v) return v and v:ToString() or "" end,
        value_to_string = function(v) return v and v:ToString() end,
        speak = function(s, interrupt) T.said[#T.said + 1] = { s = s, t = T.now, cuts = interrupt ~= false } end,
        RegisterHook = function(path, fn) T.hooks[path:match(":(%w+)$")] = fn end,
        shim = { KeyScan = function(vks)
            local mask = 0
            for i, vk in ipairs(vks) do for k in pairs(T.held) do if VK[k] == vk then mask = mask | (1 << (i - 1)) end end end
            return mask
        end },
        os = setmetatable({ clock = function() return T.now end }, { __index = os }) }, { __index = _G })
    env.M.TRAVELERS = nil
    for i, p in ipairs(PARTS) do assert(load(p, "=part " .. i, "t", env))() end
    T.env = env

    -- time goes on: the game's frames, the mod's polls on every third (T.phase: which)
    T.phase = 0
    T.run = function(seconds)
        for _ = 1, math.floor(seconds * 60 + 0.5) do
            T.frame, T.now = T.frame + 1, T.now + 1 / 60
            tick(1 / 60)
            if T.dialog and T.dialog.FocusIndex < 0 then T.dialog.FocusIndex = 1 end
            if T.frame % 3 == T.phase then env.poll_active_menu() end
        end
    end
    T.press = function(key, seconds)     -- a movement key, held so long
        if VK[key] >= 0x25 and VK[key] <= 0x28 and M.cs then M.cs.press = true end   -- (the mod's own bind of the arrow keys)
        T.held[key] = true; T.run(seconds); T.held[key] = nil
    end
    T.enter = function()
        if T.dialog then T.answer = T.dialog.FocusIndex; T.dialog = nil; return end
        if T.hooks.OnMenuDecide then T.hooks.OnMenuDecide() end
        if W.Sequence == 0 and W.FindingPlayer then
            W.Sequence = 1
            local yesno = { ForEach = function(_, fn) fn(1, ft("Yes")); fn(2, ft("No")) end }
            T.dialog = { FocusIndex = -1, AnswerNum = 2, NowParam = { CaptionText = ft(""),
                DetailText = ft("Begin your adventure as " .. EIGHT[W.Select + 1][1] .. "?"), DefaultButton = 1, ButtonText = yesno } }
        end
    end
    T.lines = function()                 -- what was said since the last call
        local l = {}
        for i, e in ipairs(T.said) do l[i] = e.s end
        T.said = {}
        return l
    end
    return T
end
local function open()                    -- the screen, opened and listened to
    local T = setup()
    T.run(3)
    T.lines()
    return T
end

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, what)
    if a ~= b then error((what or "value") .. ": '" .. tostring(a) .. "' instead of '" .. tostring(b) .. "'", 2) end
end
local function says(T, want, what)
    local got = T.lines()
    eq(table.concat(got, " | "), table.concat(want, " | "), what or "said")
end
local function full(name)
    for _, e in ipairs(EIGHT) do
        if e[1] == name then
            return string.format("%s. Job of %s. Path Action: Act%d. Talent: Gift%d. Your name is %s. You live by the sea of tests.",
                name, name, e[2], e[2], name)
        end
    end
end

test("opening: the screen, the game's own line, who is nearest and which way", function()
    local T = setup()
    T.run(3)
    for i, e in ipairs(T.said) do eq(e.cuts, i == 1, "line " .. i .. " cuts off the one before") end
    says(T, { "Character select", "Choose a traveler to begin your journey.", "Nearest: Cyrus, right and a little up" })
end)

test("the hint on Page Up / Page Down after 20 s with nothing done, once", function()
    local T = open()
    T.run(16)
    says(T, {}, "after 19 s")
    T.run(5)
    eq(#T.said, 1); eq(T.said[1].cuts, false, "cuts off")
    says(T, { "Page Up and Page Down go from one traveler to the next." })
    T.run(60)
    says(T, {}, "a minute later")
    -- not for who uses them already
    T = open()
    T.M.cs_key("down"); T.run(1); T.lines()
    T.run(40)
    says(T, {}, "after Page Down")
end)

test("a step: one line, once the cursor stands", function()
    local T = open()
    T.press("up", 0.1)
    says(T, {}, "while the key is down")
    T.run(1)
    says(T, { "right and a little up" }, "the same traveler as before: only the way")
    T.press("left", 0.3); T.run(1)
    says(T, { "Ophilia, up and a little right" }, "another one is nearest: with the name")
    T.run(12); T.press("left", 0.05); T.run(1)
    says(T, { "Ophilia, up and a little right" }, "with the name again after a while")
end)

test("a tap shorter than the time between two polls", function()
    for phase = 0, 2 do
        local T = open()
        T.phase = phase
        T.press("up", 1 / 60); T.run(1)
        eq(#T.lines(), 1, "lines, phase " .. phase)
    end
end)

test("following what is said leads to the traveler named, from anywhere", function()
    local HOLD = { ["a little "] = 0.08, [""] = 0.35, ["far "] = 0.85 }
    math.randomseed(7)
    local most, sum, n = 0, 0, 0
    for try = 1, 300 do
        local T = open()
        T.phase = try % 3
        for _ = 1, 4 do T.press(({ "left", "right", "up", "down" })[math.random(4)], math.random() * 1.6) end
        T.run(1)
        T.lines()
        local name, presses = nil, 0
        if not T.W.FindingPlayer then
            T.enter(); T.run(0.3)
            local l = T.lines()
            name = l[#l]:match("Nearest: ([%a']+), ")
            assert(name, "Enter said " .. l[#l])
            local way = l[#l]:match("Nearest: [%a']+, (.*)")
            while true do
                local much, key = way:match("^(a little )(%a+)")
                if not key then much, key = way:match("^(far )(%a+)") end
                if not key then much, key = "", way:match("^(%a+)") end
                assert(VK[key], "no way in '" .. way .. "'")
                presses = presses + 1
                assert(presses <= 12, name .. " not reached: " .. way)
                T.press(key, HOLD[much]); T.run(0.4)
                l = T.lines()
                local last = l[#l]
                name = last:gsub("^%a+ edge of the map%. ", ""):gsub("^%a+ edge of the map%. ", ""):match("^(%u[%a']+), ") or name
                if last == full(name) then break end
                for _, e in ipairs(EIGHT) do assert(last ~= full(e[1]), "led to " .. e[1] .. " instead of " .. name) end
                way = last:gsub("^%a+ edge of the map%. ", ""):gsub("^%a+ edge of the map%. ", ""):gsub("^[%u][%a']+, ", "")
            end
            most, sum, n = math.max(most, presses), sum + presses, n + 1
        end
    end
    print(string.format("     (%d walks, %.1f presses on average, %d at most)", n, sum / n, most))
    assert(n > 200)
end)

test("a key held across a traveler: the name in passing, the rest only at rest", function()
    local T = open()
    T.M.cs_key("down"); T.run(1); T.M.cs_key("down"); T.run(1)      -- on Cyrus
    T.press("left", 0.5); T.press("down", 0.08); T.run(1); T.lines()   -- off, to the left, level with him
    T.press("right", 0.9); T.run(1)
    local l = T.lines()
    eq(l[1], "Cyrus", "in passing"); eq(#l, 2, "lines")
    assert(l[2]:find("^Cyrus, "), "then where it stands: " .. l[2])
end)

test("a traveler is said when the key is let go, never into a key that is held", function()
    for i = 0, 40 do
        local T = open()
        T.phase = i % 3
        T.press("up", 0.24); T.run(0.5); T.lines()                 -- level with Cyrus
        T.press("right", 0.15 + i * 0.01)
        for _, e in ipairs(T.said) do assert(#e.s < 12, "said with the key down: " .. e.s) end
        T.run(1.5)
        local l = T.lines()
        eq(l[#l] == full("Cyrus"), T.W.FindingPlayer, "on Cyrus after " .. (0.15 + i * 0.01) .. " s, said '" .. tostring(l[#l]) .. "'")
        assert(#l <= 2, "chatter: " .. table.concat(l, " | "))
    end
end)

test("a tap that doesn't get away from a traveler: the name again", function()
    local T = open()
    T.M.cs_key("down"); T.run(2); T.lines()
    T.press("down", 0.05); T.run(1)
    eq(T.W.FindingPlayer, true, "still on Ophilia")
    says(T, { "Ophilia" })
    T.run(10)
    says(T, {}, "and no more")
end)

test("the edge of the map", function()
    local T = open()
    T.press("left", 4)
    for _, e in ipairs(T.said) do assert(not e.s:find("edge"), "said into the held key") end
    T.lines(); T.run(1)
    local l = T.lines()
    eq(#l, 1); assert(l[1]:find("^left edge of the map%. %a+, "), l[1])
    T.press("left", 0.1); T.run(1)
    l = T.lines()
    eq(#l, 1); assert(l[1]:find("^left edge of the map%. "), "a tap against it: " .. tostring(l[1]))
    T.press("up", 3); T.run(1)
    l = T.lines()
    assert(l[#l]:find("^left edge of the map%. upper edge of the map%. "), l[#l])
    T.press("right", 5); T.press("down", 4); T.run(1)
    l = T.lines()
    assert(l[#l]:find("^right edge of the map%. lower edge of the map%. "), l[#l])
end)

test("Page Down / Page Up: straight to the next one, everything about them, once", function()
    local T = open()
    for i = 1, 9 do
        T.M.cs_key("down"); T.run(0.1)
        says(T, { full(EIGHT[(i - 1) % 8 + 1][1]) }, "press " .. i)
        T.run(2)
        says(T, {}, "after press " .. i)
        eq(T.W.FindingPlayer, true)
    end
    T.M.cs_key("up"); T.run(2)
    says(T, { full("H'aanit") }, "back")
end)

test("Page Down while the map still zooms in is not lost", function()
    local T = setup()
    T.run(0.3)
    eq(T.W.Sequence, 3)
    T.M.cs_key("down"); T.run(2)
    local l = T.lines()
    eq(l[#l], full("Ophilia"))
end)

test("the game's own O and Q (RB and LB) are heard too, and the stick", function()
    local T = open()
    T.W.SelectDownMove(); T.run(1)
    says(T, { full("Ophilia") }, "O")
    T.W.SelectDownMove(); T.run(1)
    says(T, { full("Cyrus") }, "O again")
    T.W.SelectUpMove(); T.run(1)
    says(T, { full("Ophilia") }, "Q")
    T.stick = { 0.7, -0.4 }; T.run(0.5); T.stick = nil; T.run(1)
    local l = T.lines()
    eq(#l, 1); assert(l[1]:find("^%a+, "), l[1])
end)

test("the question stands alone, and No leads back to the traveler", function()
    local T = open()
    T.M.cs_key("down"); T.run(1); T.lines()
    T.enter(); T.run(1)
    says(T, { "Begin your adventure as Ophilia? No" })
    T.enter(); T.run(3)                                    -- No
    says(T, { "Character select. Ophilia. Job of Ophilia" })
    -- Escape with "Yes" in focus is a No as well
    T.enter(); T.run(0.5); T.dialog.FocusIndex = 0; T.run(0.5); T.lines()
    T.dialog, T.answer = nil, 1
    T.run(3)
    says(T, { "Character select. Ophilia. Job of Ophilia" }, "Escape")
end)

test("Yes begins the adventure, and nothing more is said", function()
    local T = open()
    T.M.cs_key("down"); T.run(1); T.enter(); T.run(0.5)
    T.dialog.FocusIndex = 0; T.run(0.3); T.lines()
    T.enter(); T.run(0.2)
    T.W.FindingPlayer = false                              -- (its End event)
    T.run(3)
    says(T, {})
    eq(T.W.Sequence, 4)
end)

test("Page Down under the question changes nothing: the adventure is the one asked about", function()
    local T = open()
    T.M.cs_key("down"); T.run(1); T.enter(); T.run(0.5); T.lines()
    T.M.cs_key("down"); T.M.cs_key("list"); T.run(1)
    eq(T.W.Select, 0, "the traveler selected")
    says(T, {})
    T.enter(); T.run(3)
    says(T, { "Character select. Ophilia. Job of Ophilia" }, "after No")
    eq(T.W.Select, 0, "the traveler selected, after No")
end)

test("Enter where no one stands says so", function()
    local T = open()
    T.enter(); T.run(1)
    says(T, { "No traveler here. Nearest: Cyrus, right and a little up" })
end)

test("N: all eight and where they are, the nearest first", function()
    local T = open()
    T.M.cs_key("list"); T.run(0.2)
    says(T, { "Cyrus, right and a little up. Ophilia, up and a little left. Tressa, far right and down. Primrose, far down and a little left. "
        .. "H'aanit, far left and up. Olberic, far down and far right. Alfyn, far left and far down. Therion, far left and down" })
    T.M.cs_key("down"); T.run(1); T.lines()
    T.M.cs_key("list"); T.run(0.2)
    local l = T.lines()
    assert(l[1]:find("^Ophilia, here%. Cyrus, "), l[1])
end)

test("gone from the screen: silent, and new when it is back", function()
    local T = open()
    T.hidden = true; T.run(2)
    T.M.cs_key("down"); T.run(1)
    says(T, {})
    eq(T.M.cs, nil, "kept")
    T.hidden = false; T.run(2)
    says(T, { "Character select", "Choose a traveler to begin your journey.", "Nearest: Cyrus, right and a little up" })
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
