-- Unit test of the mod's own menu, the list of its sounds (main.lua, "LEARN GAME SOUNDS").
-- User, 2026-12-24: "please look into whether a menu of our own can be brought into the game.
-- I'd like a learn game sounds menu in which one can listen to the mod's sounds, to learn what
-- they mean." The game's side is played here as its Blueprints do it: the title menu
-- (TitleMainMenu_01_C: ItemList, Select, MAX_BUTTON_COUNT, the hidden LoadFromTrial entry, an
-- Enter that knows the entries 0 to 3), the UI stack whose top gets every key, the controller's
-- input mode, the common dialog's class; lists behave as UE4SS's do (a look past their end adds
-- an entry), and the sound manager's volume of the music, faded with every frame. The mod's own
-- readers of the title run beside the menu, every 50 ms.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\learn_sounds_test.lua scripts\Mods\OP1Access\Scripts\main.lua <temp dir>

local main_path = assert(arg[1], "usage: learn_sounds_test.lua <main.lua> <temp dir>")
local temp = (arg[2] or os.getenv("TEMP") or "."):gsub("[/\\]$", "") .. "\\learn_sounds_test_"
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local function cut(what, pattern) return (assert(source:match(pattern), "main.lua has no " .. what)) end
local function between(what, from, to)
    local i = assert(source:find(from, 1, true), "main.lua has no " .. what)
    local j = assert(source:find(to, i, true), "main.lua: no end of " .. what)
    return source:sub(i, j - 1)
end
-- a chunk-local function, as a global of the test's environment
local function fn(name)
    return name .. " = " .. cut(name, "\nlocal (function " .. name .. "%(.-\nend)\n"):gsub("function " .. name, "function", 1)
end
local PARTS = {
    cut("BLOCKING_CLASSES", "\nlocal (BLOCKING_CLASSES = {.-\n})"),
    cut("SELECT_INDEX_MENUS", "\nlocal (SELECT_INDEX_MENUS = {.-\n})"),
    cut("M.say_item", "\n(M%.say_item = function%(.-\nend)\n"),
    cut("HINT_DELAY", "\n(M%.HINT_DELAY = %d+)"),
    cut("M.handle", "\n(M%.handle = function%(.-\nend)\n"),
    cut("M.handle_ok", "\n(M%.handle_ok = function%(.-\nend)\n"),
    cut("M.kept", "\n(M%.kept = function%(.-\nend)\n"),
    cut("M.wtext", "\n(M%.wtext = function%(.-\nend)\n"),
    cut("M.ctrl_state", "\n(M%.ctrl_state = function%(.-\nend)\n"),
    cut("key names", "\n(M%.keys = {[^\n]+})") .. "\n" .. cut("KEY_MODBIT", "\n(M%.KEY_MODBIT = {[^\n]+})"),
    cut("M.key_register", "\n(M%.key_register = function%(.-\nend)\n"),
    cut("M.key_poll", "\n(M%.key_poll = function%(.-\nend)\n"),
    "RegisterKeyBind = M.key_register",
    cut("M.fg_guard", "\n(    M%.fg_guard = function[^\n]+)"),
    fn("widget_is_visible"), fn("value_to_string"), fn("tarray_at"), fn("resolve_menu_item_label"),
    cut("M.get_active_screen", "\n(M%.get_active_screen = function%(.-\nend)\n"),
    cut("M.get_active_screen_raw", "\n(M%.get_active_screen_raw = function%(.-\nend)\n"),
    fn("poll_title_selection"), fn("poll_active_menu"),
    cut("BUMP_CUE", "\nlocal (BUMP_CUE = %d+)") .. "; " .. cut("DOOR_CUE", "\nlocal (DOOR_CUE = %d+)"),
    cut("the cues of a person in front", "\n(M%.PATH_CUE, M%.TALK_CUE = %d+, %d+)"),
    cut("CAT_CUE", "\nlocal (CAT_CUE = {[^\n]+})"),
    cut("M.WALLS", "\n(M%.WALLS = {.-\n})"),
    cut("M.ENV_WALLS", "\n(M%.ENV_WALLS = {[^\n]+})") .. "\n" .. cut("M.env", "\n(M%.env = {[^\n]+})"),
    cut("M.OCC_OPEN", "\n(M%.OCC_OPEN = %d+)") .. "\n" .. cut("M.OCC_MAT", "\n(M%.OCC_MAT = {.-\n})"),
    cut("M.ROOM_ALPHA", "\n(M%.ROOM_ALPHA = {.-\n})"),
    cut("M.ECHO_LEVEL", "\n(M%.ECHO_LEVEL = [%d.]+)") .. "\n" .. cut("M.ECHO_MAT", "\n(M%.ECHO_MAT = {.-\n})"),
    cut("M.ECHO_STRENGTH", "\n(M%.ECHO_STRENGTH = [%d.]+)") .. "\n" .. cut("M.echo", "\n(M%.echo = {[^\n]+})"),
    cut("M.echo_tap", "\n(M%.echo_tap = function%(.-\nend)\n"),
    cut("M.wall_close", "\n(M%.wall_close = function%(.-\nend)\n"),
    cut("M.space", "\n(M%.space = {[^\n]+})"),
    cut("M.room_phys", "\n(M%.room_phys = function%(.-end)\n"),
    cut("M.audio_start", "\n(M%.audio_start = function%(.-\nend)\n"),
    between("the menu", "-- ===== LEARN GAME SOUNDS", "-- Install the native GetTalkText hook"),
}

local VK = { up = 0x26, down = 0x28, enter = 0x0D, back = 0x08, escape = 0x1B, f2 = 0x71 }
local DIALOG = "/Game/UI/Dialog/UICommonDialogBP.UICommonDialogBP_C"
local TITLE = "/Game/UI/Title/BP/Scene/TitleMainMenu_01.TitleMainMenu_01_C"

-- a list as UE4SS hands it to Lua: a look past its end adds an entry (nothing in it)
local NOTHING = { IsValid = function() return false end, GetAddress = function() return 0 end }
local function tarray(t)
    return setmetatable({}, { __len = function() return #t end,
        __index = function(_, i)
            assert(type(i) == "number", "a list has no " .. tostring(i))
            while #t < i do t[#t + 1] = NOTHING end
            return t[i]
        end,
        __newindex = function(_, i, v)
            while #t < i do t[#t + 1] = NOTHING end
            t[i] = v
        end })
end

-- o: title (as it starts: { trial, deaf = the game's events don't come }), field (exploring),
-- hooks = "fail", create = "fail", note = what learn_try.txt holds, audio = "fail", music = "fail"
local function setup(o)
    o = o or {}
    local T = { now = 100, said = {}, logs = {}, hooks = {}, down = {}, tapped = {}, stack = {}, mem = {}, objects = {}, mode = o.field and 0 or 1,
        src = {}, pings = {}, cues = {}, se = {}, rooms = {}, calls = 0 }
    -- objects with an address, a class and a place in memory (shim.Peek)
    local next_a = 0x10000
    local function object(cls, fields)
        next_a = next_a + 0x1000
        local a = next_a
        local w = fields or {}
        w.GetAddress = function() return a end
        w.IsValid = function() return T.mem[a] ~= nil end
        w.GetClass = function() return { GetFName = function() return { ToString = function() return cls end } end } end
        T.mem[a] = { vt = 7, cls = cls }
        T.objects[a] = w
        w.free = function() T.mem[a] = nil end
        return w
    end
    local function text(s)
        local t = { s = s }
        t.GetText = function(self) return { ToString = function() return self.s end } end
        t.SetText = function(self, v) assert(type(v) == "table" and v.ftext, "SetText wants an FText"); self.s = v.ftext end
        t.SetVisibility = function(self, v) self.vis = v end
        return t
    end
    T.text = text

    -- THE TITLE MENU, as its Construct leaves it
    T.title = function(trial)
        local list = {}
        local function entry(s)
            return { IsValid = function() return true end, Text_Content = text(s), vis = 0,
                SetVisibility = function(self, v) self.vis = v end,
                Init = function(self, name) assert(name.fname, "Init wants an FName"); self.Text_Content.s, self.on = "game:" .. name.fname, true end }
        end
        for i, s in ipairs({ "New Game", "Continue", "Options", "Quit" }) do list[i] = entry(s) end
        local w = object("TitleMainMenu_01_C", { Select = 0, MAX_BUTTON_COUNT = 4, ExistsTrialData = false, LoadFromTrial = entry("Trial") })
        w.LoadFromTrial.vis = 1
        if trial then
            list[4] = w.LoadFromTrial
            w.ExistsTrialData, w.LoadFromTrial.vis = true, 0
        end
        w.ItemList, w.list = tarray(list), list
        w.IsVisible = function() return w.gone ~= true end
        w.step = function(d) w.Select = (w.Select + d) % w.MAX_BUTTON_COUNT end
        w.events = { OnCursorUpRepeat = function() w.step(-1) end, OnCursorDownRepeat = function() w.step(1) end,
            OnMenuDecide = function() if w.Select <= 3 then w.chosen = w.Select end end, OnMenuCancel = function() end }
        w.language = function(words)   -- ChangeLanguageEvent
            for i, s in ipairs(words) do if list[i] then list[i].Text_Content.s = s end end
        end
        T.stack[#T.stack + 1], T.w = w, w
        return w
    end

    -- THE COMMON DIALOG's class: DialogStatus 0, so its events do nothing
    local function dialog()
        if o.create == "fail" then return NOTHING end
        local w = object("UICommonDialogBP_C", { CaptionText = text("design"), TextArea = text("design"), OpenDialogAnimation = "open", vis = 1 })
        for _, n in ipairs({ "CaptionSpacer", "CaptionVertical", "Separation", "DetailSpacer", "AnswerArea" }) do w[n] = text("") end
        w.SetVisibility = function(self, v) self.vis = v end
        w.AddToViewport = function(self, z) if o.viewport == "fail" then error("no viewport") end; self.z = z end
        w.RemoveFromParent = function(self) self.z = nil end
        w.PlayAnimation = function(self, a, at, loops, mode, speed) self.played = a .. at .. loops .. mode .. speed end
        w.events = { OnCursorUpRepeat = function() end, OnCursorDownRepeat = function() end, OnMenuDecide = function() end, OnMenuCancel = function() end }
        T.window = w
        return w
    end
    local ui = object("KSUIManager")
    ui.GetActiveStack = function() return T.stack[#T.stack] or NOTHING end
    ui.GetActiveStackCount = function() return #T.stack end
    ui.PushActive = function(_, w) T.stack[#T.stack + 1] = w; T.mode = 1; return #T.stack end
    ui.DeleteStack = function(_, w) for i = #T.stack, 1, -1 do if T.stack[i] == w then table.remove(T.stack, i) end end end
    local pc = object("KSPlayerControllerBP_C")
    pc.SetKSInputMode = function(_, m) T.mode = m end
    T.pc, T.ui = pc, ui
    -- the sound manager: a fade starts from where the volume is and takes its time, evenly
    T.music, T.fades, T.asked = { at = 1, to = 1, left = 0 }, {}, 0
    local sounds = object("SoundManager")
    sounds.GetCategoryVolume = function(_, c) assert(c == 0, "not the music"); return T.music.at end
    sounds.SetFadeCategoryVolume = function(_, c, to, time)
        assert(c == 0 and (to == 0 or to == 1) and time > 0, "SetFadeCategoryVolume")
        T.music.to, T.music.left = to, time
        T.fades[#T.fades + 1] = { to = to, time = time, t = T.now }
        return true
    end
    T.fade = function(dt)
        local m = T.music
        m.at = m.left <= dt and m.to or m.at + (m.to - m.at) * dt / m.left
        m.left = math.max(0, m.left - dt)
    end

    -- THE MOD
    local M = { MOD_DIR = temp, build = { version = "9.9" }, fast_run = nil }
    os.remove(temp .. "Scripts\\learn_try.txt")
    T.note = temp .. "note.txt"
    os.remove(T.note)
    if o.note then local n = assert(io.open(T.note, "wb")); n:write(o.note); n:close() end
    M.fg_ok = function() return true end
    M.silence = function() T.said[#T.said + 1] = { s = "(silence)", t = T.now } end
    M.sw_ok = function() return true end
    M.load_cues = function() T.loaded = true end
    M.audio_set_ranges = function() T.ranged = true end
    M.explore_now = o.field and true or false
    T.M = M
    local env
    local function off(i) T.src[i] = nil end
    env = setmetatable({ M = M, scene_widgets = {}, TITLE_FLOW = { TitleMainMenu_01_C = true }, POLL_ANNOUNCE_SETTLE = 4, pending_polled_n = 0,
        audio_inited = false, POLL = 0,
        Key = { F2 = 0x71 },
        class_name_of = function(w) return w:GetClass():GetFName():ToString() end,
        FindFirstOf = function(c) return c == "KSUIManager" and ui or c == "KSPlayerControllerBP_C" and pc or nil end,
        StaticFindObject = function(p)
            if p == "/Script/UMG.Default__WidgetBlueprintLibrary" then
                return { IsValid = function() return true end, Create = function(_, world, cls, owner)
                    assert(world == pc and owner == pc and cls.path == DIALOG, "Create")
                    return dialog()
                end }
            elseif p == DIALOG then return { IsValid = function() return true end, path = p }
            elseif p == "/Game/Library/LibSound.Default__LibSound_C" then
                T.lib = T.lib or object("LibSound_C", { PlayMenuSe = function(_, n, world) assert(world:IsValid()); T.se[#T.se + 1] = n end })
                return T.lib
            elseif p == "/Script/Octopath_Traveler.Default__SoundManager" then
                T.asked = T.asked + 1
                return { GetInstance = function() return o.music == "fail" and NOTHING or sounds end }
            end
            error("StaticFindObject " .. p)
        end,
        RegisterHook = function(path, h)
            if o.hooks == "fail" and path:find("OnMenuCancel", 1, true) then error("no such function") end
            T.hooks[path] = h
        end,
        FText = function(s) return { ftext = s } end, FName = function(s) return { fname = s } end,
        N_ = function(s) return s end, tr = function(s) return T.words and T.words[s] or s end,
        trf = function(s, ...) return string.format(T.words and T.words[s] or s, ...) end,
        log = function(s) T.logs[#T.logs + 1] = s end,
        speak = function(s, cuts) T.said[#T.said + 1] = { s = s, t = T.now, cuts = cuts ~= false } end,
        shim = {
            Peek = function(a, kind)
                local at = T.mem[a] and a or T.mem[a - 8] and a - 8 or T.mem[a - 0x10] and a - 0x10 or nil
                if at == nil then
                    if a == pc:GetAddress() + 0x6C0 then return T.mode elseif a == pc:GetAddress() + 0x6C1 then return T.mode == 0 and 1 or 0 end
                    return nil
                end
                return a == at and 7 or a == at + 8 and 0 or T.mem[at].cls
            end,
            KeyScan = function(vks)
                local mask = 0
                for i, vk in ipairs(vks) do if T.down[vk] or T.tapped[vk] then mask = mask | (1 << (i - 1)) end end
                T.tapped = {}
                return mask
            end,
            KeyModifiers = function() return false, false, false end,
            AudioInit = function() T.inits = (T.inits or 0) + 1; return o.audio ~= "fail" end,
            AudioStatus = function() return o.audio or "running" end,
            AudioSetListener = function(x, y, z) assert(x == 0 and y == 0 and z == 0, "the listener at the middle") end,
            AudioSetSource = function(i, on, x, y, z, cue)
                if not on then off(i); return end
                local s = T.src[i] or { since = T.now, g = 1, fc = 21000 }
                s.x, s.y, s.z, s.cue = x, y, z, cue
                T.src[i] = s
            end,
            AudioSetOcclusion = function(i, g, fc) assert(T.src[i], "a source that is off"); T.src[i].g, T.src[i].fc = g, fc end,
            AudioPingNow = function(i) assert(T.src[i], "a source that is off"); T.pings[#T.pings + 1] = { i = i, t = T.now, cue = T.src[i].cue, x = T.src[i].x, y = T.src[i].y, fc = T.src[i].fc } end,
            AudioPlayCue = function(c) T.cues[#T.cues + 1] = { cue = c, t = T.now } end,
            AudioRoomEnergy = function() return 1 end,
            AudioSetRoom = function(r, l, m, h, pre, size, cutoff, wet, weight, flat)
                assert(l and m and h and pre and size and cutoff and wet and weight and flat, "a room's values")
                T.rooms[r] = { mid = m, wet = wet, weight = weight }
            end,
            AudioSetSendFalloff = function(a, b) assert(a == 0 and b == 0) end,
            AudioSetRoomWalls = function(...) assert(select("#", ...) == 7); T.close = (...) end,
            AudioEchoCount = function() return 26 end,
            AudioSetEcho = function(i, x, y, z, delay, gain, fc)
                assert(fc, "an echo's values")
                T.echo = T.echo or {}
                T.echo[i] = gain
            end,
            AudioSpaceCount = function() return 2 end,
            AudioSetSpace = function(...) assert(select("#", ...) == 17, "a space's values: " .. select("#", ...)) end,
        },
        io = setmetatable({ open = function(p, m) return io.open(p:find("learn_try", 1, true) and T.note or p, m) end }, { __index = io }),
        os = setmetatable({ clock = function() return T.now end, remove = function(p) return os.remove(p:find("learn_try", 1, true) and T.note or p) end },
            { __index = os }),
    }, { __index = _G })
    T.env = env
    if not o.field then
        local w = T.title(o.trial)
        env.scene_widgets[1] = { w, "TitleMainMenu_01_C", "Title menu", w:GetAddress(), nil }
    end
    for i, p in ipairs(PARTS) do
        if p:find("^    M%.fg_guard") then p = p:gsub("^%s+", "") end
        assert(load(p, "=part " .. i, "t", env))()
        if i == 5 and not o.field then env.scene_widgets[1][5] = M.handle(T.w) end
    end

    -- TIME: the game's frames, 60 a second; the mod looks at its keys on every one, its polls
    -- run on every third
    local frame = 0
    T.run = function(seconds)
        for _ = 1, math.floor(seconds * 60 + 0.5) do
            frame, T.now = frame + 1, T.now + 1 / 60
            T.fade(1 / 60)
            M.key_poll()
            if frame % 3 == 0 then
                M.fast_run = {}
                M.learn_step()
                env.poll_active_menu()
                M.fast_run = nil
            end
            if T.each then T.each() end
        end
    end
    -- the top of the stack gets the key, its hooks hear of it (UE4SS: after the function ran)
    T.event = function(name)
        local w = T.stack[#T.stack]
        if not (w and w.events) then return end
        w.events[name]()
        local h = T.hooks[(w:GetClass():GetFName():ToString() == "UICommonDialogBP_C" and DIALOG or TITLE) .. ":" .. name]
        if h and not o.deaf then h() end
    end
    local EVENT = { up = "OnCursorUpRepeat", down = "OnCursorDownRepeat", enter = "OnMenuDecide", back = "OnMenuCancel", escape = "OnMenuCancel" }
    T.key = function(name, wait)     -- a key of the keyboard, tapped
        T.tapped[VK[name]] = true
        M.key_poll()
        if EVENT[name] then T.event(EVENT[name]) end
        T.run(wait or 0.2)
    end
    T.pad = function(name, wait) T.event(EVENT[name]); T.run(wait or 0.2) end
    T.lines = function()
        local l = {}
        for i, e in ipairs(T.said) do l[i] = e.s end
        T.said = {}
        return l
    end
    T.logged = function(what) for _, l in ipairs(T.logs) do if l:find(what, 1, true) then return true end end return false end
    return T
end
-- the title menu, up for a while; with the menu open
local function title(o)
    local T = setup(o)
    T.run(1.5)
    T.lines()
    return T
end
local function open(o)
    local T = title(o)
    T.key("up"); T.lines()
    T.key("enter", 0.5); T.lines()
    assert(T.M.learn.h, "the menu isn't open")
    return T
end

local failed, passed = 0, 0
local function test(name, fnc)
    local ok, err = pcall(fnc)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, what)
    if a ~= b then error((what or "value") .. ": '" .. tostring(a) .. "' instead of '" .. tostring(b) .. "'", 2) end
end
local function says(T, want, what) eq(table.concat(T.lines(), " | "), table.concat(want, " | "), what or "said") end
local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end return n end
local function read_note(T) local n = io.open(T.note, "rb"); if not n then return nil end local s = n:read("a"); n:close(); return s end

local CHEST = "Chest. A treasure chest you have not opened yet."

test("the title menu gets a fifth entry, once, and its own four stay as they are", function()
    local T = setup()
    T.run(1.5)
    says(T, { "Title menu", "New Game" }, "the title menu")
    local w = T.w
    eq(#w.list, 5); eq(w.MAX_BUTTON_COUNT, 5); eq(w.ExistsTrialData, true); eq(w.LoadFromTrial.vis, 0, "shown")
    eq(w.list[5], w.LoadFromTrial); eq(w.LoadFromTrial.Text_Content.s, "Learn game sounds"); eq(w.LoadFromTrial.on, true, "enabled")
    T.run(5)
    eq(#w.list, 5, "entries later")
    for i, s in ipairs({ "Continue", "Options", "Quit", "Learn game sounds", "New Game" }) do T.key("down"); says(T, { s }, "down " .. i) end
    T.key("down"); T.key("enter")
    eq(w.chosen, 1, "Enter on the game's own entries"); eq(T.M.learn.h, nil, "no menu of ours for them")
end)

test("another text language renames the entries: ours has its name again", function()
    local T = title()
    T.words = { ["Learn game sounds"] = "Geräusche kennenlernen" }
    T.w.language({ "Neues Spiel", "Fortsetzen", "Optionen", "Ende", "Soundeffekte" })
    T.run(1)
    eq(T.w.LoadFromTrial.Text_Content.s, "Geräusche kennenlernen")
    T.key("up"); says(T, { "Geräusche kennenlernen" })
end)

test("with a trial version's save the entry is the game's; F2 opens the list", function()
    local T = title({ trial = true })
    eq(#T.w.list, 4); eq(T.w.MAX_BUTTON_COUNT, 4); eq(T.w.LoadFromTrial.Text_Content.s, "Trial")
    T.key("f2"); says(T, { "Learn game sounds", CHEST })
    T.key("back", 0.5); eq(T.M.learn.h, nil)
end)

test("the title menu comes up anew (back from the game): the new one gets the entry too", function()
    local T = title()
    local old = T.w
    old.gone = true; T.stack = {}; T.run(0.5); old.free()
    local w = T.title()
    T.env.scene_widgets[1] = { w, "TitleMainMenu_01_C", "Title menu", w:GetAddress(), T.M.handle(w) }
    T.run(1.5)
    eq(#w.list, 5); eq(#old.list, 5, "the old one's entries")
end)

test("the title menu builds its list anew: the entry comes back", function()
    local T = title()
    local w = T.w
    for i = #w.list, 5, -1 do w.list[i] = nil end
    w.MAX_BUTTON_COUNT, w.ExistsTrialData, w.LoadFromTrial.vis = 4, false, 1
    T.run(1)
    eq(#w.list, 5); eq(w.MAX_BUTTON_COUNT, 5); eq(w.LoadFromTrial.vis, 0)
    T.key("up"); T.key("enter", 0.5); assert(T.M.learn.h, "it opens the list")
end)

test("Enter on it opens the list: its name, then the first sound; the title says nothing more", function()
    local T = title()
    T.key("up"); T.lines()
    T.key("enter", 0.5)
    eq(#T.stack, 2); eq(T.stack[2], T.window); eq(T.window.z, 1200, "on the viewport"); eq(T.window.vis, 0, "visible")
    eq(T.said[1].cuts, true); eq(T.said[2].cuts, false, "the first entry waits for the name")
    says(T, { "Learn game sounds", CHEST })
    eq(T.window.CaptionText.s, "Learn game sounds")
    eq(T.window.TextArea.s, "Chest\nA treasure chest you have not opened yet.")
    eq(T.window.AnswerArea.vis, 1, "no answers"); eq(T.window.played, "open0101")
    eq(T.se[1], 0, "the game's sound for Enter")
    eq(T.w.chosen, nil, "the title chose nothing"); eq(T.inits, 1, "the sound engine started"); eq(T.loaded and T.ranged, true)
    T.run(5); says(T, {}, "later")
end)

test("down and up go through the list, round its ends", function()
    local T = open()
    T.key("down"); says(T, { "Exit. The way into another area, or a passage within this one." }); eq(T.window.TextArea.s:match("^[^\n]+"), "Exit")
    T.key("up"); says(T, { CHEST })
    T.key("up"); says(T, { "Where you are. The echo tells you what kind of place you are in. Here a chest on a field, in a house and in a cave." })
    T.key("down"); says(T, { CHEST })
    local n = 0
    repeat T.key("down", 0.1); n = n + 1 until T.M.learn.i == 1 or n > 99
    eq(n, #T.M.LEARN_LIST, "entries")
    eq(T.w.Select, 4, "the title's cursor beneath")
    eq(T.se[#T.se], 3, "the game's cursor sound")
end)

test("Enter plays the chest where the radar would: soon, in the middle ahead, then silence", function()
    local T = open()
    T.key("enter", 0.6)
    says(T, { "(silence)" }, "the words make room")
    eq(#T.pings, 1); eq(T.pings[1].cue, 0); eq(T.src[0].x, 250); eq(T.src[0].y, 0); eq(count(T.src), 1)
    assert(T.pings[1].t - (T.now - 0.6) < 0.55, "late: " .. T.pings[1].t - (T.now - 0.6))   -- (the music goes out first)
    eq(T.rooms[0].wet, 0, "no reverb"); eq(T.rooms[1].weight, 0)
    T.run(2.4); eq(count(T.src), 1, "still")
    T.run(0.8); eq(count(T.src), 0, "over"); eq(T.M.learn.demo, nil)
    -- again, and off with the next key
    T.key("enter", 0.6); eq(count(T.src), 1)
    T.key("down", 0.1); eq(count(T.src), 0, "after moving on")
    T.key("enter", 0.6); eq(T.src[0].cue, 1, "the exit's")
    eq(#T.M.learn.q, 0)
end)

test("every entry plays its own sound", function()
    local T = open()
    local CUES = { Chest = "0", Exit = "1", Building = "3", Shop = "4", Person = "2", Marker = "13", ["Marked person"] = "2 13",
        ["Wall ahead"] = "5", ["Wall on the right"] = "10", ["Wall on the left"] = "12", ["Wall behind you"] = "11",
        Bump = "6", Door = "7", Talk = "9", ["Path action"] = "8", ["Coming closer"] = "0", Directions = "0 0 0 0",
        ["Behind a wall"] = "0 0", ["Where you are"] = "0 0 0" }
    local seen = 0
    for i, e in ipairs(T.M.LEARN_LIST) do
        eq(T.M.learn.i, i)
        T.pings, T.cues = {}, {}
        T.key("enter", 0.1)
        local limit = T.now + 15
        while T.M.learn.demo do T.run(0.05); assert(T.now < limit, e[1] .. " doesn't end") end
        local got = {}
        for _, p in ipairs(T.pings) do got[#got + 1] = p.cue end
        for _, c in ipairs(T.cues) do got[#got + 1] = c.cue end
        eq(table.concat(got, " "), assert(CUES[e[1]], e[1] .. " is new: add it here"), e[1])
        eq(count(T.src), 0, e[1] .. ": sources left on")
        seen = seen + 1
        T.key("down", 0.1)
    end
    eq(seen, count(CUES))
end)

-- the list's entry by its name
local function go(T, name)
    for _ = 1, 40 do
        if T.M.LEARN_LIST[T.M.learn.i][1] == name then T.lines(); return end
        T.key("down", 0.1)
    end
    error("no entry " .. name)
end

test("Enter lets the music go out, then the sound plays; after it the music comes back", function()
    local T = open()
    T.each = function()
        local m = T.music.at
        if T.src[0] and m > 0 then T.over = m end   -- (a sound over the music)
        if m < 1 then T.first = T.first or T.now end
    end
    eq(#T.fades, 0); eq(T.music.at, 1, "before")
    T.key("enter", 0.2); assert(T.music.at > 0.3 and T.music.at < 0.7, "halfway: " .. T.music.at); eq(#T.pings, 0)
    T.run(0.4)
    eq(T.music.at, 0, "out"); eq(#T.pings, 1); assert(T.pings[1].t - T.first < 0.5, "the sound waits too long")
    T.run(2.4); eq(T.music.at, 0, "out until the end"); assert(T.M.learn.demo)
    while T.M.learn.demo do T.run(0.05) end
    T.run(0.5); assert(T.music.at > 0.3 and T.music.at < 0.7, "on its way back: " .. T.music.at)
    T.run(0.7); eq(T.music.at, 1, "back")
    eq(T.over, nil, "the sound over the music"); eq(#T.fades, 2, "asked for once each way")
    -- the arrows leave it alone
    T.key("down"); T.key("up"); eq(#T.fades, 2)
end)

test("the music goes out under a step's words, stays out between the steps, and costs no time", function()
    local function first(o)
        local T = open(o)
        go(T, "Directions")
        T.pings = {}
        T.key("enter", 0)
        local from = T.now
        T.run(11.2)
        eq(#T.pings, 4)
        return T.pings[1].t - from, T
    end
    local plain = first({ music = "fail" })
    local t, T = first()
    assert(math.abs(t - plain) < 0.02, "later than without: " .. t - plain)
    eq(#T.fades, 1); eq(T.music.at, 0, "still out before the last one ends")
    T.run(2); eq(#T.fades, 2); eq(T.music.at, 1)
end)

test("whatever ends a sound: the music comes back", function()
    local ways = {
        ["another entry"] = function(T) T.key("down", 0) end,
        ["Backspace"] = function(T) T.key("back", 0) end,
        ["F2"] = function(T) T.key("f2", 0) end,
        ["an error"] = function(T) T.M.learn.demo.steps = nil end,
        ["a screen of the game's"] = function(T)
            T.stack[#T.stack + 1] = { IsValid = function() return true end, GetAddress = function() return 5 end,
                GetClass = function() return { GetFName = function() return { ToString = function() return "MainMenuWidget_C" end } end } end }
        end,
    }
    for name, way in pairs(ways) do
        for _, field in ipairs({ false, true }) do
            local T
            if field then T = setup({ field = true }); T.run(0.3); T.key("f2", 0.5) else T = open() end
            T.key("enter", 1)
            eq(T.music.at, 0, name .. ": out"); assert(T.M.learn.demo, name .. ": plays")
            way(T)
            T.run(1.6)
            eq(T.M.learn.demo, nil, name); eq(T.music.at, 1, name .. ": back"); eq(#T.fades, 2, name .. ": fades")
        end
    end
end)

test("Enter again: during the sound at once, while the music comes back from where it is", function()
    local T = open()
    T.key("enter", 1); T.pings = {}
    T.key("enter", 0.2); eq(#T.pings, 1, "at once, the music is out"); eq(#T.fades, 1)
    T.key("down", 0.5)
    local m = T.music.at
    assert(m > 0.2 and m < 0.7, "on its way back: " .. m)
    T.pings = {}
    T.key("enter", 0.5)
    eq(#T.fades, 3); eq(T.fades[3].to, 0); assert(T.fades[3].time < 0.4 * 0.7, "less to go, less time: " .. T.fades[3].time)
    eq(#T.pings, 1); eq(T.music.at, 0)
end)

test("no sound manager: the sound plays as before, asked for again once a second, said once in the log", function()
    local T = open({ music = "fail" })
    T.key("enter", 0.3)
    eq(#T.pings, 1, "at once")
    T.run(2); assert(T.asked >= 2 and T.asked <= 4, "asked " .. T.asked .. " times")
    local n = 0
    for _, l in ipairs(T.logs) do if l:find("the music stays as it is", 1, true) then n = n + 1 end end
    eq(n, 1, "log lines")
    T.run(3); local asked = T.asked
    T.run(5); eq(T.asked, asked, "nothing to bring back"); assert(T.M.learn.h, "the list stays open")
end)

test("the walls come from where they stand, right beside you", function()
    local T = open()
    for name, at in pairs({ ["Wall ahead"] = { 60, 0 }, ["Wall on the right"] = { 0, 60 }, ["Wall on the left"] = { 0, -60 }, ["Wall behind you"] = { -60, 0 } }) do
        go(T, name)
        T.key("enter", 0.6)
        eq(T.src[0].x, at[1], name .. " x"); eq(T.src[0].y, at[2], name .. " y")
        T.run(3)
    end
end)

test("coming closer: from 15 metres to right beside you, evenly", function()
    local T = open()
    go(T, "Coming closer")
    T.key("enter", 0.2)
    local last, first = nil, nil
    T.each = function()
        local s = T.src[0]
        if not s then return end
        first = first or s.x
        assert(not last or s.x <= last, "away again")
        assert(not last or last - s.x < 30, "in steps")
        last = s.x
    end
    T.run(10.1)
    assert(first > 1400, "from " .. tostring(first)); eq(last, 100, "to")
    eq(count(T.src), 0, "over"); eq(#T.pings, 1, "asked for a ping once: the rest in its own time")
end)

test("directions: each named before its sound", function()
    local T = open()
    go(T, "Directions")
    T.pings = {}
    T.key("enter", 13)
    local seq = {}
    for _, s in ipairs(T.said) do seq[#seq + 1] = { t = s.t, s = s.s } end
    for _, p in ipairs(T.pings) do seq[#seq + 1] = { t = p.t, s = string.format("%.0f,%.0f", p.x, p.y) } end
    table.sort(seq, function(a, b) return a.t < b.t end)
    local got = {}
    for i, e in ipairs(seq) do got[i] = e.s end
    eq(table.concat(got, " | "), "(silence) | ahead | 250,0 | right | 0,250 | behind | -250,0 | left | 0,-250")
end)

test("behind a wall: muffled first, then open", function()
    local T = open()
    go(T, "Behind a wall")
    T.pings = {}
    T.key("enter", 7)
    says(T, { "(silence)", "with the wall", "without the wall" })
    eq(#T.pings, 2); eq(T.pings[1].fc, 800); eq(T.pings[2].fc, 21000)
end)

test("where you are: field, house, cave, and the plain sounds dry again", function()
    local T = open()
    go(T, "Where you are")
    local rooms = {}
    T.each = function()
        local r = T.rooms[0]
        if T.src[0] and rooms[#rooms] ~= r then rooms[#rooms + 1] = r; r.echo, r.close = T.echo[0], T.close end
    end
    T.key("enter", 11.5)
    says(T, { "(silence)", "on a field", "in a house", "in a cave" })
    eq(#rooms, 3); eq(rooms[1].mid, 0.25); eq(rooms[2].mid, 0.50); eq(rooms[3].mid, 1.23)
    eq(rooms[1].echo, 0, "a field's echo"); assert(rooms[2].echo > 0.05 and rooms[3].echo > 0.05, "walls echo")
    assert(rooms[1].close == 0 and rooms[2].close > 0.1 and rooms[3].close > 0.1)
    T.key("down"); T.key("enter", 0.6)
    eq(T.rooms[0].wet, 0); eq(T.echo[0], 0); eq(T.echo[4], 0)
end)

test("Backspace closes: the title is named again, on our entry, and all is as before", function()
    local T = open()
    T.key("enter", 0.5)
    T.key("back", 0.05)
    eq(T.M.learn.h, nil); eq(#T.stack, 1); eq(T.stack[1], T.w); eq(T.window.z, nil, "off the viewport"); eq(T.mode, 1, "the title's input mode")
    eq(count(T.src), 0); eq(T.se[#T.se], 5, "the game's sound for back")
    T.lines()
    T.run(1); says(T, { "Title menu", "Learn game sounds" })
    T.key("down"); says(T, { "New Game" })
    -- and once more
    T.key("up"); T.key("enter", 0.5); eq(#T.stack, 2); eq(#T.w.list, 5)
end)

test("F2 before the title menu has said its name: only the list speaks", function()
    local T = setup()
    T.run(0.1); T.key("f2", 1.5)
    says(T, { "Learn game sounds", CHEST })
    T.key("back", 1); says(T, { "(silence)", "Title menu", "New Game" })
end)

test("the gamepad moves, plays and closes", function()
    local T = title()
    T.pad("up"); T.lines()
    T.pad("enter", 0.5); says(T, { "Learn game sounds", CHEST })
    T.pad("down"); says(T, { "Exit. The way into another area, or a passage within this one." })
    T.pad("enter", 0.6); eq(T.src[0].cue, 1)
    T.pad("back"); eq(T.M.learn.h, nil)
end)

test("in the field: F2 opens and closes, the character gets the keys back, the radar its acoustics", function()
    local T = setup({ field = true })
    T.run(0.5); says(T, {})
    T.M.env.sent, T.M.env.t, T.M.echo.sent, T.M.space.sent = { "x" }, 99, { "x" }, { "x" }
    T.key("f2", 0.5)
    says(T, { "Learn game sounds", CHEST }); eq(#T.stack, 1); eq(T.mode, 1, "the keys are the menu's")
    eq(T.M.menu_now, true, "a running walk stops"); eq(T.M.explore_now, false)
    T.key("down"); says(T, { "Exit. The way into another area, or a passage within this one." })
    T.key("back", 0.1)
    eq(#T.stack, 0); eq(T.mode, 0, "the character's keys")
    eq(next(T.M.env.sent), nil); eq(T.M.env.t, -1); eq(next(T.M.echo.sent), nil); eq(next(T.M.space.sent), nil)
    T.M.explore_now = true   -- (the pump)
    T.run(1); T.lines()
    T.key("f2", 0.5); T.lines(); eq(T.mode, 1)
    T.key("f2", 0.1); eq(#T.stack, 0, "F2 again"); eq(T.mode, 0)
end)

test("an arrow held on from before does nothing until let go", function()
    local T = setup({ field = true })
    T.down[VK.up] = true
    T.run(0.5)
    T.key("f2", 0.3); T.lines()
    for _ = 1, 4 do T.pad("up", 0.15) end   -- (the game repeats it)
    says(T, {}, "while held"); eq(T.M.learn.i, 1)
    T.down[VK.up] = nil; T.run(0.1)
    T.key("up"); eq(T.M.learn.i, #T.M.LEARN_LIST)
end)

test("F2 elsewhere (a battle, a scene, another menu): only says where", function()
    local T = title()
    T.stack[#T.stack + 1] = { IsValid = function() return true end, GetAddress = function() return 5 end,
        GetClass = function() return { GetFName = function() return { ToString = function() return "TitleLoadScene_C" end } end } end }
    T.key("f2"); says(T, { "You can listen to the sounds in the title menu and while exploring" }); eq(T.M.learn.h, nil)
    T = title(); T.M.menu_unsafe = true
    T.key("f2"); says(T, { "You can listen to the sounds in the title menu and while exploring" })
    T = setup({ field = true }); T.M.explore_now = false; T.run(0.3)
    T.key("f2"); says(T, { "You can listen to the sounds in the title menu and while exploring" }); eq(T.mode, 0)
end)

test("the game's events don't come: the keyboard does it all the same", function()
    local T = title({ deaf = true })
    T.key("up"); T.lines()
    T.key("enter", 0.6); says(T, { "Learn game sounds", CHEST })
    T.key("down", 0.4); says(T, { "Exit. The way into another area, or a passage within this one." })
    T.key("enter", 0.8); eq(T.src[0].cue, 1); T.lines()
    T.key("escape", 0.4); eq(T.M.learn.h, nil); eq(#T.stack, 1)
end)

test("each key counts once, though the mod hears it twice", function()
    local T = open()
    for i = 2, 6 do T.key("down", 0.25); eq(T.M.learn.i, i) end
    -- (the mod's own look at the key a poll later than the game's event)
    for i = 7, 9 do
        T.pad("down", 0.1); T.tapped[VK.down] = true; T.run(0.4)
        eq(T.M.learn.i, i, "heard late")
    end
    eq(T.logged("by the keyboard"), false)
end)

test("a screen of the game's comes over it, or takes it off the stack: it goes, and quietly", function()
    local T = open()
    T.key("enter", 0.3)
    T.stack[#T.stack + 1] = { IsValid = function() return true end, GetAddress = function() return 5 end,
        GetClass = function() return { GetFName = function() return { ToString = function() return "MainMenuWidget_C" end } end } end }
    T.run(0.5)
    eq(T.M.learn.h, nil); eq(#T.stack, 2, "ours is off, the other one stays"); eq(count(T.src), 0); eq(T.window.z, nil)
    T = setup({ field = true }); T.run(0.3); T.key("f2", 0.5)
    T.stack = {}
    T.run(0.5)
    eq(T.M.learn.h, nil); eq(T.mode, 0, "the character's keys")
end)

test("it can't be opened: says so, and nothing is left behind", function()
    for _, o in ipairs({ { field = true, hooks = "fail" }, { field = true, create = "fail" }, { field = true, viewport = "fail" } }) do
        local T = setup(o)
        T.run(0.3)
        T.key("f2", 0.5)
        says(T, { "The list of sounds could not be opened" })
        eq(T.M.learn.h, nil); eq(#T.stack, 0); eq(T.mode, 0)
        T.run(1.5); eq(read_note(T), nil, "the note")
    end
end)

test("an error in the open list closes it", function()
    local T = setup({ field = true })
    T.run(0.3); T.key("f2", 0.5)
    T.M.LEARN_LIST[2] = nil
    T.M.LEARN_LIST[2] = { "Exit" }   -- (no meaning, no sound)
    T.key("down", 0.3)
    eq(T.M.learn.h, nil); eq(#T.stack, 0); eq(T.mode, 0); eq(T.logged("LEARN failed"), true)
end)

test("no sound engine: says why, the words stay", function()
    local T = open({ audio = "fail" })
    T.key("enter", 0.5)
    says(T, { "Audio init failed: fail" }); eq(count(T.src), 0); eq(#T.fades, 0, "the music goes on")
    T.key("down"); says(T, { "Exit. The way into another area, or a passage within this one." })
end)

test("the hint after 20 s with nothing done, once", function()
    local T = open()
    T.run(18); says(T, {})
    T.run(3); says(T, { "Enter plays the sound, Backspace closes the list" })
    T.run(60); says(T, {})
end)

test("the note: there while a step is young, gone a second later", function()
    local T = setup()
    T.run(0.3); eq(read_note(T), "9.9/1 entry\n")
    T.run(1.5); eq(read_note(T), nil)
    T.key("up"); T.key("enter", 0.3); eq(read_note(T), "9.9/1 window\n")
    T.run(1.5); eq(read_note(T), nil)
    -- closed within the second: gone at once
    T.key("back"); T.key("enter", 1.2); T.key("back"); eq(read_note(T), nil)
end)

test("the game ended over the title's entry: left out from then on, until the next version", function()
    local T = setup({ note = "9.9/1 entry\n" })
    T.run(1.5)
    eq(#T.w.list, 4); eq(T.logged("left out"), true); eq(read_note(T), "9.9/1 entry\n", "it stays noted")
    T.key("f2", 0.3); assert(T.M.learn.h, "F2 opens it")
    eq(read_note(T), "9.9/1 entry window\n"); T.run(1.5); eq(read_note(T), "9.9/1 entry\n")
    T = setup({ note = "9.8/1 entry\n" })
    T.run(3); eq(#T.w.list, 5); eq(read_note(T), nil)
    T = title({ note = "9.9/1 window\n" })
    T.key("up"); T.lines(); T.key("enter", 0.3); says(T, { "The list of sounds could not be opened" }); eq(#T.stack, 1)
end)

test("the window's lines: 46 letters at most, no word lost, a Chinese sign as wide as two", function()
    local T = open()
    local function widths(s)
        local most = 0
        for line in s:gmatch("[^\n]+") do
            local w = 0
            for _, c in utf8.codes(line) do w = w + (c >= 0x2E80 and 2 or 1) end
            most = math.max(most, w)
        end
        return most
    end
    for i, e in ipairs(T.M.LEARN_LIST) do
        local body = T.window.TextArea.s:match("\n(.*)")
        assert(widths(body) <= 46, e[1] .. ": " .. widths(body))
        eq((body:gsub("\n", " ")), e[2], "the text")
        T.key("down", 0.1)
    end
    T.words = { [T.M.LEARN_LIST[2][2]] = "通往其他区域的道路，或本区域内部的通道。通往其他区域的道路，或本区域内部的通道。" }
    T.key("down", 0.1)
    local body = T.window.TextArea.s:match("\n(.*)")
    assert(body:find("\n", 1, true) and widths(body) <= 46, "Chinese: " .. widths(body))
    eq((body:gsub("\n", "")), T.words[T.M.LEARN_LIST[2][2]])
end)

test("the title's entry fails: the title menu goes on without it", function()
    local T = setup()
    T.w.LoadFromTrial.Init = function() error("no Init") end
    T.run(3)
    eq(T.logged("the title menu's entry"), true)
    T.key("down"); T.lines()
    T.run(3); says(T, {})
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
