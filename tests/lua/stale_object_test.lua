-- Unit test of the object checks by address (main.lua, M.obj_live, M.live_ptr, class_name_of,
-- M.poll_action_popup). A crash (user 2026-12-20, Tressa's scene with Kapitän Leon): the
-- scene had begun at a door's "Öffnen" prompt and built the town anew. At its end the
-- prompt's TargetActor still pointed at the freed door, UE4SS's IsValid said yes, and
-- GetClass():GetFName() took the class from the freed memory (6) -- an access violation
-- inside UE4SS (GetNamePrivate read 0x1e) that pcall can't catch. Such a pointer is now
-- checked with the shim's SEH-guarded reads before UE4SS touches it.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\stale_object_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: stale_object_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local function cut(pat, what)
    local s = source:match(pat)
    assert(s, "no " .. what .. " in main.lua")
    return s
end
local obj_live = cut("(M%.obj_live = function%(a%).-\nend)\n", "M.obj_live")
local live_ptr = cut("(M%.live_ptr = function%(o, off%).-\nend)\n", "M.live_ptr")
local addr_of = cut("(M%.addr_of = function%(o%).-\nend)\n", "M.addr_of")
local cls_of = cut("(local function class_name_of%(uobject%).-\nend)\n", "class_name_of")
local popup = cut("(M%.POPUP_TARGET = [^\n]+\nM%.poll_action_popup = function%(%).-\nend)\n", "M.poll_action_popup")

-- the game's memory as the shim reads it: address -> value; nil = unreadable (SEH)
local mem = {}
local shim = { Peek = function(a, kind) return mem[a] end }
local said, logged = {}, {}
local M = {}
local env = { M = M, shim = shim, math = math, pcall = pcall, type = type, os = os, utf8 = utf8,
    string = string, tostring = tostring,
    FindFirstOf = function() error("FindFirstOf: the prompt is kept") end,
    log = function(s) logged[#logged + 1] = s end,
    speak = function(s) said[#said + 1] = s end,
    tr = function(s) return s end,
    trf = function(fmt, ...) return string.format(fmt, ...) end }
for _, chunk in ipairs({ obj_live, live_ptr, addr_of, popup }) do
    assert(load(chunk, "=main", "t", env))()
end
env.class_name_of = assert(load(cls_of .. "\nreturn class_name_of", "=class_name_of", "t", env))()

-- the class "Class" (its class is itself), BlueprintGeneratedClass, two BP classes
local CLASS, BPGC, DOORCLS, NPCCLS = 0x10000000, 0x10001000, 0x10002000, 0x10003000
mem[CLASS + 8], mem[CLASS + 0x10] = 0, CLASS
mem[BPGC + 8], mem[BPGC + 0x10] = 0, CLASS
mem[DOORCLS + 8], mem[DOORCLS + 0x10] = 0, BPGC
mem[NPCCLS + 8], mem[NPCCLS + 0x10] = 0, BPGC
local names = { [DOORCLS] = "HouseEnterTriggerBP_C", [NPCCLS] = "KSFieldNPCCharacter_C", [CLASS] = "Class" }

-- a UE4SS object wrapper; touching a freed one's class is the crash
local touched = {}
local function wrap(a)
    return {
        GetAddress = function() return a end,
        IsValid = function() return true end,   -- (as UE4SS's said for the freed door)
        GetClass = function()
            local c = mem[a + 0x10]
            if not names[c] then touched[#touched + 1] = a; error("GetClass on a freed object") end
            return { GetFName = function() return { ToString = function() return names[c] end } end }
        end,
    }
end
local function object(a, cls, flags)
    mem[a + 8], mem[a + 0x10] = flags or 0, cls
    return wrap(a)
end
local LIVE, FREED, DYING, NATIVE = 0x20000000, 0x20001000, 0x20002000, 0x20003000
local live_door = object(LIVE, DOORCLS)
local freed_door = object(FREED, 6)              -- the freed memory's "class": 6
local dying = object(DYING, DOORCLS, 0x8000)     -- RF_BeginDestroyed
object(NATIVE, CLASS)                            -- an object of a native class

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

test("M.obj_live: live objects yes; freed, being destroyed, a chain that never ends at Class no", function()
    assert(M.obj_live(LIVE) == true, "a BP object")
    assert(M.obj_live(NATIVE) == true, "a native class's object")
    assert(M.obj_live(DOORCLS) == true, "a class itself")
    assert(M.obj_live(FREED) == false, "freed: class 6")
    assert(M.obj_live(DYING) == false, "being destroyed")
    local X, Y, Z = 0x30000000, 0x30001000, 0x30002000
    mem[X + 0x10], mem[Y + 0x10], mem[Z + 0x10] = Y, Z, X
    mem[0x31000000 + 8], mem[0x31000000 + 0x10] = 0, X
    assert(M.obj_live(0x31000000) == false, "a chain going round")
    assert(M.obj_live(0x7FF00000) == false, "unreadable memory")
    assert(M.obj_live(0) == false and M.obj_live(nil) == false and M.obj_live(6) == false, "no address")
end)

test("class_name_of: a freed object gives nil, its class never read through UE4SS", function()
    touched = {}
    assert(env.class_name_of(freed_door) == nil)
    assert(env.class_name_of(dying) == nil)
    assert(#touched == 0, "GetClass was called on a freed object")
    assert(env.class_name_of(live_door) == "HouseEnterTriggerBP_C")
end)

test("M.live_ptr: a pointer field, read raw", function()
    local holder = object(0x40000000, DOORCLS)
    mem[0x40000000 + 0x268] = LIVE
    assert(M.live_ptr(holder, 0x268) == true)
    mem[0x40000000 + 0x268] = FREED
    assert(M.live_ptr(holder, 0x268) == false, "freed")
    mem[0x40000000 + 0x268] = 0
    assert(M.live_ptr(holder, 0x268) == false, "unset")
end)

-- the action prompt: "Öffnen" with the E key's glyph
local WA = 0x50000000
local target_read = 0
local target = FREED
local w = setmetatable({
    isEnable = true, Visibility = 0,
    Image_Text = { Text = { ToString = function() return "Ⓔ" end } },
    ShowHorizontalBox = { Slots = { ForEach = function(_, fn)
        fn(1, { get = function() return { Content = { Text = { ToString = function() return "Öffnen" end } } } end })
    end } },
    GetAddress = function() return WA end,
}, { __index = function(_, k)
    if k == "TargetActor" then target_read = target_read + 1; return wrap(target) end
end })
object(WA, DOORCLS)
M.kept = function() return w end

test("the prompt after a scene: its target freed -- the prompt is said, the freed door never read", function()
    said, touched, target_read = {}, {}, 0
    target, mem[WA + 0x268] = FREED, FREED
    M.popup_said = nil
    M.poll_action_popup()
    assert(said[1] == "Öffnen, Enter", "said: " .. tostring(said[1]))
    assert(target_read == 0, "TargetActor was read through UE4SS")
    assert(#touched == 0, "the freed door's class was read")
    assert(M.popup_target_cls == nil and M.popup_target_addr == nil)
end)

test("a live target: its class, as before", function()
    said, touched, target_read = {}, {}, 0
    target, mem[WA + 0x268] = LIVE, LIVE
    M.popup_said = nil
    M.poll_action_popup()
    assert(said[1] == "Öffnen, Enter", "said: " .. tostring(said[1]))
    assert(target_read == 1)
    assert(M.popup_target_cls == "HouseEnterTriggerBP_C" and M.popup_target_addr == LIVE)
end)

test("without the shim: as before (the checks can't tell)", function()
    local peek = shim.Peek
    shim.Peek = nil
    assert(M.obj_live(FREED) == true and M.live_ptr(w, 0x268) == true)
    shim.Peek = peek
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
