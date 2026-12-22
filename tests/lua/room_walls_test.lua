-- Unit test of the radar's room and walls (main.lua, "The room and the walls" block): the
-- reverb chosen from the game's level data (cave flag, kind, region, inside a house), the
-- muffling by walls between you and a sound (two rays, materials by name), the echoes and
-- the fixed levels (light reverb with clear walls, strong echoes; no keys, no settings
-- file). The traces run against boxes in a mock world.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\room_walls_test.lua scripts\Mods\OP1Access\Scripts\main.lua <temp dir>

local main_path = assert(arg[1], "usage: room_walls_test.lua <main.lua> <temp dir>")
local tmp = assert(arg[2], "usage: room_walls_test.lua <main.lua> <temp dir>")
if not tmp:find("[\\/]$") then tmp = tmp .. "\\" end
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local block = source:match("(%-%- ===== The room and the walls.-)\n%-%- ===== Pillar B v1")
assert(block, "no room/walls block in main.lua")

-- names <-> fake FName indices (cmp, num 0)
local NAMES, IDX = {}, {}
local function fname(s)
    if not IDX[s] then NAMES[#NAMES + 1] = s; IDX[s] = #NAMES end
    return IDX[s], 0
end

-- the mock world: boxes { x1, x2, y1, y2, z1, z2, mesh = name }
local WORLD = {}
-- -> the entry fraction t and the face's normal { x, y, z }, or nil
local function seg_box(sx, sy, sz, ex, ey, ez, b)
    local t0, t1 = 0, 1
    local s, d = { sx, sy, sz }, { ex - sx, ey - sy, ez - sz }
    local lo, hi = { b[1], b[3], b[5] }, { b[2], b[4], b[6] }
    local axis
    for i = 1, 3 do
        if math.abs(d[i]) < 1e-9 then
            if s[i] < lo[i] or s[i] > hi[i] then return nil end
        else
            local a, c = (lo[i] - s[i]) / d[i], (hi[i] - s[i]) / d[i]
            if a > c then a, c = c, a end
            if a > t0 then t0, axis = a, i end
            if c < t1 then t1 = c end
            if t0 > t1 then return nil end
        end
    end
    local n = { 0, 0, 0 }
    if axis then n[axis] = d[axis] > 0 and -1 or 1 end
    return t0, n
end
-- (b.unseen: an invisible wall, which channel 0 doesn't see, but the camera's channel 1 and
-- the player's own profile, -1, do; b.follower: someone who walks along with you, who stops
-- only the camera's)
local function trace(sx, sy, sz, ex, ey, ez, ch)
    local best, bb, bn
    for _, b in ipairs(WORLD) do
        local t, n
        if not (b.unseen and ch ~= 1 and ch ~= -1) and not (b.follower and ch ~= 1) then t, n = seg_box(sx, sy, sz, ex, ey, ez, b) end
        if t and (not best or t < best) then best, bb, bn = t, b, n end
    end
    if not best then return false end
    local len = math.sqrt((ex - sx) ^ 2 + (ey - sy) ^ 2 + (ez - sz) ^ 2)
    return true, best * len, bb, bn
end

-- Reverb.h's energy table (op1rev::energy) x REV_CAL^2, as the shim's AudioRoomEnergy
local E_RT, E_SIZE = { 0.3, 0.6, 1.0, 2.0, 4.0, 8.0 }, { 0.2, 0.4, 0.8, 1.6 }
local E_TAB = {
    { 4.155, 6.318, 8.736, 13.586, 20.988, 32.080 }, { 2.965, 4.207, 5.691, 8.809, 13.744, 21.331 },
    { 2.156, 2.744, 3.534, 5.309, 8.266, 12.966 }, { 1.924, 2.151, 2.537, 3.534, 5.338, 8.335 },
}
function mock_energy(rt, size)
    local function locate(xs, x)
        if x <= xs[1] then return 1, 0 end
        if x >= xs[#xs] then return #xs - 1, 1 end
        local i = 1
        while i < #xs - 1 and x > xs[i + 1] do i = i + 1 end
        return i, (math.log(x) - math.log(xs[i])) / (math.log(xs[i + 1]) - math.log(xs[i]))
    end
    local ir, tr = locate(E_RT, rt)
    local is, ts = locate(E_SIZE, size)
    local function at(si, ri) return math.log(E_TAB[si][ri]) end
    local a = at(is, ir) + (at(is, ir + 1) - at(is, ir)) * tr
    local b = at(is + 1, ir) + (at(is + 1, ir + 1) - at(is + 1, ir)) * tr
    return 0.4891 * 0.4891 * math.exp(a + (b - a) * ts)
end

local function setup(opts)
    opts = opts or {}
    local said, binds, reverb, occl, logs, echoes, tilts, paths = {}, {}, {}, {}, {}, {}, {}, {}
    -- (binds: a key the block would bind -- none any more)
    local rooms, walls, falloffs, spaces, searches = {}, {}, {}, {}, {}
    local clock = 100
    local traces = 0
    local rows = opts.rows or {}
    local shim = {
        DtFind = function(dt, kc, kn) return rows[NAMES[kc]] and (0x100000 * kc) or nil end,
        PeekFName = function(a)
            if opts.names and opts.names[a] then return fname(opts.names[a]) end   -- (memory(), below)
            local r = opts.rowof and opts.rowof(a)
            if r then return fname(r.name) end
        end,
        Peek = function(a, kind)
            if opts.mem and opts.mem[a] ~= nil then return opts.mem[a] end
            -- the LevelTable rows: kind @0x10, area @0x11, torch @0x84, reverb @0x85
            for id, r in pairs(rows) do
                local base = 0x100000 * IDX[id]
                if a == base + 0x10 then return r.kind end
                if a == base + 0x11 then return r.area end
                if a == base + 0x84 then return r.torch and 1 or 0 end
                if a == base + 0x85 then return r.reverb and 1 or 0 end
            end
            return nil
        end,
        AudioSetRoom = function(r, ...)
            local t = { ... }
            local q = { r = r, rtL = t[1], rtM = t[2], rtH = t[3], pre = t[4], size = t[5], cut = t[6], wet = t[7], w = t[8],
                        flat = t[9] }
            rooms[#rooms + 1] = q
            if r == 0 then reverb[#reverb + 1] = q end
        end,
        AudioSetRoomWalls = function(f, r, b, l, base, eref, lean) walls[#walls + 1] = { f, r, b, l, base = base, eref = eref, lean = lean } end,
        AudioSetSendFalloff = function(ref, slope) falloffs[#falloffs + 1] = { ref = ref, slope = slope } end,
        AudioSetOcclusion = function(slot, g, fc) occl[#occl + 1] = { slot = slot, g = g, fc = fc } end,
        Trace = function(ctx, sx, sy, sz, ex, ey, ez, ch)
            traces = traces + 1
            local hit, d = trace(sx, sy, sz, ex, ey, ez, ch)
            return true, hit, d
        end,
        TraceHit = function(ctx, sx, sy, sz, ex, ey, ez, ch, bounds)
            traces = traces + 1
            local hit, d, b, n = trace(sx, sy, sz, ex, ey, ez, ch)
            if not hit then return true, false, 0 end
            local mc, mn = fname(b.mesh or "SM_Thing")
            local ac, an = fname(b.actor or "StaticMeshActor_1")
            local pc, pn
            if b.phys then pc, pn = fname(b.phys) end
            if not bounds then return true, true, d, mc, mn, ac, an, n[1], n[2], n[3], pc, pn end
            -- the drawn bounds: the box's own, or b.top over its collision (the levels' meshes
            -- collide lower than they are drawn)
            return true, true, d, mc, mn, ac, an, n[1], n[2], n[3], pc, pn,
                b[5], b.top or b[6], (b[2] - b[1]) / 2, (b[4] - b[3]) / 2
        end,
        ObjArraySetup = function() return 0x7FF600001000, true, not opts.nobounds end,
        AudioSetEcho = function(i, dx, dy, dz, delay, gain, fc) echoes[i] = { dx = dx, dy = dy, dz = dz, delay = delay, gain = gain, fc = fc } end,
        AudioEchoCount = function() return 26 end,
        -- the shim's network energy (Reverb.h's table x REV_CAL^2), only when asked for: the
        -- level by the critical distance
        AudioRoomEnergy = opts.phys and function(rt, size) return mock_energy(rt, size) end or nil,
        AudioSetRoomTilt = function(t) tilts[#tilts + 1] = t end,
        AudioSetSpace = function(i, ...) spaces[i] = table.pack(...) end,   -- (x, y, z, half, area, rtL, rtM, rtH,
        AudioSpaceCount = function() return 2 end,                        --  pre, size, cut, wet, flMs, flFb, flGain, flFc)
        AudioSetSourcePath = function(slot, x, y, z, len, g, fc)
            paths[slot] = { x = x, y = y, z = z, len = len, g = g, fc = fc }
            paths.n = (paths.n or 0) + 1
        end,
    }
    local env = setmetatable({
        speak = function(t) said[#said + 1] = t end,
        tr = function(s) return s end,
        N_ = function(s) return s end,
        log = function(s) logs[#logs + 1] = s end,
        shim = shim,
        read_actor_pos = function(o) return o.x, o.y, o.z end,
        RegisterKeyBind = function(key, a, b)
            local mods, fn = a, b
            if type(a) == "function" then mods, fn = nil, a end
            binds[#binds + 1] = { key = key, shift = mods ~= nil, fn = fn }
            return true
        end,
        Key = { R = 0x52, T = 0x54 },
        ModifierKey = { SHIFT = 0x10 },
        StaticFindObject = function() return { GetAddress = function() return 0x51BC6CA600 end } end,
        FindAllOf = function(cls) searches[cls] = (searches[cls] or 0) + 1; return opts.actors and opts.actors[cls] end,
        os = setmetatable({ clock = function() return clock end }, { __index = os }),
    }, { __index = _G })
    local doors = opts.doors or {}
    local M = {
        level_id = function() return opts.level end,
        area_said = "Area",
        fa_cache = {},
        find_all = function(cls)
            return cls == "HouseEnterTriggerBP_C" and doors
                or cls == "FoliageInstancedStaticMeshComponent" and opts.foliage or {}
        end,
        -- (kept objects: every door here stays alive)
        handle = function(o)
            local a = 0
            pcall(function() a = o:GetAddress() end)
            return a ~= 0 and { o = o, a = a } or nil
        end,
        handle_ok = function(h) return h ~= nil end,
        house_is_zone = function(a) return a == 0xDEAD end,
        house_entered = function(a) return opts.inside == a end,
        dt_addr = function() return 0x5000 end,
        fname_of = function(s) return fname(s) end,
        fname_str = function(c, n) return NAMES[c] or "?" end,
        mod_dir_abs = function() return tmp end,
        tr_native = true, tr_addr = 0x7000,
    }
    env.M = M
    local chunk = assert(load(block, "=room-walls", "t", env))
    chunk()
    return {
        M = M, said = said, binds = binds, reverb = reverb, occl = occl, logs = logs,
        echoes = echoes, tilts = tilts, paths = paths, rooms = rooms, walls = walls, falloffs = falloffs, spaces = spaces,
        set_clock = function(t) clock = t end, opts = opts, searches = searches,
        traces = function() return traces end,
    }
end

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function near(a, b) return math.abs(a - b) < 1e-6 end

-- ---------------------------------------------------------------- the room
test("the room by the level", function()
    local T = setup()
    local M = T.M
    local n, p = M.env_room_for({ kind = 2, area = 3, reverb = true })
    assert(n == "cave" and p.rt == 3.3 and p.pre == 10 and p.cut == 8100, n)
    n = M.env_room_for({ kind = 2, area = 7, reverb = false })
    assert(n == "ruins", n)
    n = M.env_room_for({ kind = 0, area = 1, reverb = false })
    assert(n == "town", n)
    n = M.env_room_for({ kind = 1, area = 1, reverb = false })
    assert(n == "field", n)
    n = M.env_room_for({ kind = 0, area = 3, reverb = true })   -- a town part with the flag: a built hall
    assert(n == "interior", n)
    n = M.env_room_for({ kind = 2, area = 3, reverb = true })   -- a dungeon with the flag
    assert(n == "cave", n)
    n = M.env_room_for(nil)
    assert(n == "default", n)
    n = M.env_room_for({ kind = 2, reverb = true }, true)   -- a room inside: the house wins
    assert(n == "house", n)
end)

test("regions shade towns and fields, not caves", function()
    local T = setup()
    local M = T.M
    local _, p = M.env_room_for({ kind = 0, area = 0 })   -- a snow town
    assert(near(p.rt, 1.1 * 0.8) and near(p.rth, 0.65 * 0.8 * 0.6) and near(p.wet, 0.9 * 0.9), p.rt .. " " .. p.rth)
    _, p = M.env_room_for({ kind = 2, area = 0, reverb = true })   -- a snow cave: the game's
    assert(p.rt == 3.3 and p.rth == 2.4, p.rt)
    for _, lv in ipairs({ { kind = 0, area = 7 }, { kind = 1, area = 6 }, { kind = 1, area = 4 } }) do
        _, p = M.env_room_for(lv)
        assert(p.rth <= p.rt, "highs never decay slower than the lows")
    end
end)

test("the level row: kind, area, the cave flag", function()
    local T = setup({ level = 21, rows = { ["21"] = { name = "D_Mount_1_1", kind = 2, area = 3, reverb = true, torch = true } },
                      rowof = function(a) if a == 0x100000 * IDX["21"] + 8 then return { name = "D_Mount_1_1" } end end })
    fname("21")
    local lv = T.M.env_level_info(21)
    assert(lv and lv.kind == 2 and lv.area == 3 and lv.reverb == true and lv.torch == true, "row")
    assert(lv.name == "D_Mount_1_1", lv.name)
    assert(T.M.env_level_info(21) == lv, "cached")
    assert(T.M.env_level_info(99) == nil, "no row: nil")
end)

test("env_step: the cave's reverb once, then only on a change", function()
    fname("21")
    local T = setup({ level = 21, rows = { ["21"] = { name = "D_Mount_1_1", kind = 2, area = 3, reverb = true } } })
    local M = T.M
    M.env_step(100, 0, 0, 0)
    assert(#T.reverb == 1, "sent once")
    local r = T.reverb[1]
    assert(r.rtM == 3.3 and r.rtH == 2.4 and r.pre == 10 and r.size == 1.6 and r.cut == 8100 and near(r.wet, 1.4 * M.ENV_WET)
        and r.w == 1, "cave values")
    M.env_step(100.2, 0, 0, 0)
    T.set_clock(101)
    M.env_step(101, 0, 0, 0)
    assert(#T.reverb == 1, "the same room: nothing new")
    T.opts.level = nil   -- a fade: the last level holds
    M.env_step(102, 0, 0, 0)
    assert(#T.reverb == 1, "in a fade: the same")
    assert(T.logs[1]:find("ROOM cave", 1, true), T.logs[1])
end)

test("env_step: inside a house, a small room; a lighting zone is no house", function()
    fname("40")
    local doors = { { x = 100, y = 0, z = 0, GetAddress = function() return 0xA1 end },
                    { x = 50, y = 0, z = 0, GetAddress = function() return 0xDEAD end } }
    local T = setup({ level = 40, rows = { ["40"] = { name = "T_Plain_L_A", kind = 0, area = 1 } }, doors = doors })
    local M = T.M
    M.env_step(100, 0, 0, 0)
    assert(T.reverb[#T.reverb].rtM == 1.1 and T.reverb[#T.reverb].w == 1, "town first")
    T.opts.inside = 0xDEAD   -- the zone's flag: not a house
    M.env_step(101, 0, 0, 0)
    assert(#T.reverb == 1, "a zone changes nothing")
    local nrooms = #T.rooms
    T.opts.inside = 0xA1
    M.env_step(102, 0, 0, 0)
    local h
    for k = nrooms + 1, #T.rooms do if T.rooms[k].r == 1 then h = T.rooms[k] end end
    assert(h and h.rtM == 0.55 and h.size == 0.3 and h.w == 1, "the house: room 1, all of it")
    assert(T.reverb[#T.reverb].w == 0, "the street: silent")
    T.opts.inside = 0xA1
    M.env_step(103, 9000, 0, 0)   -- that door 9000 away: not yours
    assert(T.reverb[#T.reverb].rtM == 1.1 and T.reverb[#T.reverb].w == 1, "far door: town again")
end)

test("the levels are fixed: no keys, no settings file", function()
    fname("40")
    local T = setup({ level = 40, rows = { ["40"] = { name = "T_Plain_L_A", kind = 0, area = 1 } } })
    local M = T.M
    assert(#T.binds == 0, "no key bound")
    assert(M.ENV_WET == 0.6 and M.ECHO_STRENGTH == 1.8 and M.ECHO_LEVEL == 0.3, "light reverb, strong echoes")
    M.env_step(100, 0, 0, 0)
    assert(near(T.reverb[1].wet, 0.9 * 0.6), "a town's reverb at the light level: " .. T.reverb[1].wet)
    local fh = io.open(tmp .. "settings.txt", "rb")
    if fh then fh:close() end
    assert(fh == nil, "no settings.txt written")
end)

-- ---------------------------------------------------------------- the walls
test("materials by name", function()
    local M = setup().M
    local cases = {
        { "ObjMD_Grass_Wall_Short_B", nil, "light" },
        { "Co_BPI_Mount_Fence_E", nil, "light" },
        { "ObjMD_Tree_H", nil, "light" },
        { "MrmMD_Anim_Door_A", nil, "wood" },
        { "ObjMD_Box_A", nil, "wood" },
        { "ObjMD_Barrel_A", nil, "wood" },
        { "KSMapEditorBP_T_Mount_L_A_T_Cliff_0", nil, "stone" },
        { "BPI_Pillar_A_S", nil, "stone" },
        { "Co_Com_F_Chip_J", nil, "stone" },
        { "MbdMD_Mount_add_Window_room", nil, "house" },
        { "ObjMD_Rock_Reef_A", nil, "stone" },
        { "ObjMD_Snowman_A", nil, "snow" },
        { "", "KSMapEditorBP_T_Mount_L_A_T_Collision", "light" },
        { "SM_Unknown", "Wooden_Hut_3", "wood" },
        { "", "", "wall" },
    }
    for _, c in ipairs(cases) do
        local m = M.occ_classify(c[1], c[2])
        assert(m == c[3], c[1] .. "/" .. tostring(c[2]) .. " -> " .. m)
    end
end)

test("the effect of walls, never silent", function()
    local M = setup().M
    local g, fc = M.occ_effect(0, nil)
    assert(g == 1 and fc == 21000, "open")
    g, fc = M.occ_effect(1, "stone")
    assert(g == 0.5 and fc == 800, "stone")
    g, fc = M.occ_effect(1, "light")
    assert(g == 0.85 and fc == 5000, "a hedge")
    g, fc = M.occ_effect(2, "stone")
    assert(near(g, 0.325) and near(fc, 480), "two stone walls " .. g .. " " .. fc)
    g, fc = M.occ_effect(1.5, "stone")
    assert(near(g, 0.5 * 0.65 ^ 0.5) and near(fc, 800 * 0.6 ^ 0.5), "a thicker one: between them " .. g .. " " .. fc)
    g, fc = M.occ_effect(2, "house")
    assert(g == 0.6 and fc == 1500, "nothing comes through a house, so its back wall takes no more")
    M.OCC_MORE = { g = 0.1, fc = 0.1 }
    g, fc = M.occ_effect(2, "stone")
    assert(g == 0.3 and fc == 400, "floored")
end)

-- you at (0, 0, 82) (capsule center, floor 0), objects at x = 1000
local function wall(x1, x2, h, mesh) return { x1, x2, -500, 500, 0, h, mesh = mesh } end
test("rays: open, one wall, a fence, an open door, two walls, a thick cliff, close by", function()
    local M = setup().M
    local obj = { x = 1000, y = 0, z = 0 }
    WORLD = {}
    assert(M.occ_trace(0, 0, 82, obj) == 0, "open")
    WORLD = { wall(500, 520, 600, "KSMapEditorBP_T_Plain_L_A_T_Cliff_3") }
    M.occ_objs = true
    local w, m = M.occ_trace(0, 0, 82, obj)
    assert(w == 1 and m == "stone", "a house wall: " .. tostring(w) .. " " .. tostring(m))
    WORLD = { wall(500, 520, 120, "Co_BPI_Mount_Fence_E") }
    assert(M.occ_trace(0, 0, 82, obj) == 0, "a fence: the high ray passes over")
    -- a wall with an open door: the lintel above 200 blocks the high ray, the low one passes
    WORLD = { { 500, 520, -500, -60, 0, 600 }, { 500, 520, 60, 500, 0, 600 }, { 500, 520, -60, 60, 200, 600 } }
    assert(M.occ_trace(0, 0, 82, obj) == 0, "an open door lets it through")
    WORLD = { wall(300, 320, 600, "MbdMD_House"), wall(700, 720, 600, "MbdMD_House") }
    w = M.occ_trace(0, 0, 82, obj)
    assert(w == 2, "two walls with a room between: " .. tostring(w))
    WORLD = { wall(400, 700, 600, "Rock_Cliff") }
    w = M.occ_trace(0, 0, 82, obj)
    assert(w == 2, "a 300 thick cliff counts as more")
    WORLD = { wall(500, 580, 600, "Stone_Wall") }
    w = M.occ_trace(0, 0, 82, obj)
    assert(w == 1, "an 80 thick wall: one")
    WORLD = { wall(400, 610, 600, "Rock_Cliff") }
    local mid
    w, m, mid = M.occ_trace(0, 0, 82, obj)
    assert(math.abs(w - 1.5) < 1e-6 and math.abs(mid - 505) < 1, "210 thick: one and a half, 5 m off: " .. w .. " " .. mid)
    -- what lets a sound through before it or behind it is no second wall; nor are two of them
    WORLD = { wall(300, 320, 600, "ObjMD_Grass_Wall_A"), wall(500, 700, 600, "Rock_Cliff") }
    w, m = M.occ_trace(0, 0, 82, obj)
    assert(w == 1 and m == "stone", "a hedge before a cliff: the cliff, " .. w .. " " .. m)
    WORLD = { wall(300, 500, 600, "Rock_Cliff"), wall(700, 720, 600, "ObjMD_Grass_Wall_A") }
    w, m = M.occ_trace(0, 0, 82, obj)
    assert(w == 1 and m == "stone", "a hedge behind it: " .. w .. " " .. m)
    WORLD = { { 300, 800, -500, 500, 0, 600, mesh = "", actor = "KSMapEditorBP_T_Desert_S_A_F_Collision_C_0" } }
    w, m = M.occ_trace(0, 0, 82, obj)
    assert(w == 1 and m == "light", "an invisible box of the level editor, 5 m deep: " .. w .. " " .. m)
    WORLD = { wall(50, 60, 600) }
    assert(M.occ_trace(0, 0, 82, { x = 120, y = 0, z = 0 }) == 0, "within 150: never muffled")
    -- the chest's own box at its spot: the rays stop 70 short of it
    WORLD = { { 960, 1040, -40, 40, 0, 300, mesh = "TreasureBox" } }
    assert(M.occ_trace(0, 0, 82, obj) == 0, "the object itself is no wall")
    -- in a house: a bench low on the way (at 3 m), a shelf's top high on it (at 7 m): no wall
    WORLD = { { 290, 330, -100, 100, 0, 90, mesh = "ObpMD_Co_Bench_A" },
              { 690, 730, -100, 100, 200, 300, mesh = "ObjMD_Bookshelf_A" } }
    assert(M.occ_trace(0, 0, 82, obj) == 0, "a bench here and a shelf there are no wall")
    -- a table in front of a wall still counts the wall
    WORLD = { { 420, 480, -100, 100, 0, 80, mesh = "ObjMD_Table_A" }, wall(500, 520, 600, "Stone_Wall") }
    w = M.occ_trace(0, 0, 82, obj)
    assert(w == 1, "a table right before a wall: the wall")
end)

test("occ_step: new ones first, a few per pump, only changes sent", function()
    local T = setup()
    local M = T.M
    M.occ_objs = nil
    local p = { GetAddress = function() return 0x7000 end }
    WORLD = { wall(500, 520, 600, "Stone_Wall") }
    local inrange, slotof = {}, {}
    for i = 1, 12 do
        inrange[i] = { x = 1000, y = (i - 6) * 10, z = 0, cat = "chest" }
        slotof[i] = i - 1
    end
    M.occ_step(100, p, 0, 0, 82, inrange, slotof)
    assert(M.occ_objs == true, "object array set up once")
    assert(#T.occl == 8, "8 per pump: " .. #T.occl)
    assert(T.occl[1].g == 0.5 and T.occl[1].fc == 800, "stone wall sent")
    M.occ_step(100.1, p, 0, 0, 82, inrange, slotof)
    assert(#T.occl == 12, "the other 4 next pump: " .. #T.occl)
    local n = T.traces()
    M.occ_step(100.2, p, 0, 0, 82, inrange, slotof)
    assert(T.traces() == n, "not due yet: no traces")
    M.occ_step(100.6, p, 0, 0, 82, inrange, slotof)
    assert(#T.occl == 12, "traced again, unchanged: nothing sent")
    WORLD = {}
    M.occ_step(101.2, p, 0, 0, 82, inrange, slotof)
    M.occ_step(101.3, p, 0, 0, 82, inrange, slotof)
    assert(#T.occl == 24 and T.occl[24].g == 1 and T.occl[24].fc == 21000, "the wall gone: open again")
    -- another player object (a level change): wait for wall_step's traces
    local before = T.traces()
    M.occ_step(103, { GetAddress = function() return 0x9999 end }, 0, 0, 82, inrange, slotof)
    assert(T.traces() == before, "another player: no traces")
    -- an object back in range in a new slot: its walls at once
    WORLD = { wall(500, 520, 600, "Stone_Wall") }
    M.occ_reset()
    M.occ_step(104, p, 0, 0, 82, { [1] = inrange[1] }, { [1] = 5 })
    local c = #T.occl
    M.occ_resend(1, 9)
    assert(#T.occl == c + 1 and T.occl[c + 1].slot == 9 and T.occl[c + 1].g == 0.5, "resent to the new slot")
end)

-- ---------------------------------------------------------------- the echoes
test("an echo: delay there and back, gain by distance, angle, material", function()
    local M = setup().M
    local d, g, fc = M.echo_tap(343, 1, "stone", 1)
    assert(near(d, 20), "3.43 m: 20 ms, got " .. d)
    assert(near(g, 0.3 * 0.9 * 150 / (150 + 686)), "gain " .. g)
    assert(near(fc, 12000 * (1 - 343 / 5000)), "air")
    local _, g2 = M.echo_tap(343, 0.5, "stone", 1)
    assert(near(g2, g * 0.25), "cos^2: a glancing wall answers less")
    local _, g3 = M.echo_tap(343, 1, "light", 1)
    assert(g3 < g / 2, "a hedge reflects little")
    local _, g4 = M.echo_tap(1000, 1, "stone", 1)
    assert(g4 < g, "farther: quieter")
    local _, g5 = M.echo_tap(343, 1, "stone", 0)
    assert(g5 == 0, "echoes off")
end)

-- the ring from (0, 0, 82): rays at head height, z = 152
local function ring(T, x, y)
    local M = T.M
    M.echo.t = -1
    M.echo_step(200, { GetAddress = function() return 0x7000 end }, x or 0, y or 0, 82)
end
test("the ring: a wall on the right answers from the right, the tail leans right", function()
    local T = setup()
    WORLD = { { -2000, 2000, 150, 170, 0, 600, mesh = "Stone_Wall" } }   -- right: +Y, 1.5 m away
    ring(T)
    local e = T.echoes
    -- ray 5 (index 4) points straight right (+Y)
    assert(e[4] and e[4].gain > 0 and near(e[4].dy, 1), "the right ray answers")
    assert(math.abs(e[4].delay - 2 * 150 / 34.3) < 0.01, "after 8.7 ms: " .. e[4].delay)
    assert(e[12] and e[12].gain == 0, "the left ray: nothing there")
    assert(e[0] and e[0].gain == 0, "straight ahead: open")
    assert(e[3].gain < e[4].gain and e[3].delay > e[4].delay, "a slanted ray: weaker and later")
    local w = T.walls[#T.walls]
    assert(w and w[2] > 0.3 and w[4] == 0, string.format("the tail leans right: %.2f / %.2f", w[2], w[4]))
    assert(T.M.echo_wetmul > 0.75, "closed in on one side")
    -- a corridor: both sides, the tail stays in the middle
    WORLD[2] = { -2000, 2000, -170, -150, 0, 600, mesh = "Stone_Wall" }
    ring(T)
    w = T.walls[#T.walls]
    assert(T.echoes[12].gain > 0 and math.abs(w[2] - w[4]) < 0.05, "corridor: balanced")
end)

test("the ring: head height, open field, only changes sent", function()
    local T = setup()
    WORLD = { { -2000, 2000, 150, 170, 0, 120, mesh = "Co_BPI_Mount_Fence_E" } }   -- a fence, below the head
    ring(T)
    for i = 0, 15 do assert(T.echoes[i] and T.echoes[i].gain == 0, "a fence under the rays: no echo") end
    assert(T.M.echo_wetmul == 0.75, "open: the tail at 0.75")
    local n = 0
    for _ in pairs(T.echoes) do n = n + 1 end
    T.echoes[0] = nil
    ring(T)
    assert(T.echoes[0] == nil, "nothing changed: nothing sent again")
end)

test("the echoes ring at the strong level", function()
    local T = setup()
    WORLD = { { -2000, 2000, 150, 170, 0, 600, mesh = "Stone_Wall" } }
    ring(T)
    local _, g1 = T.M.echo_tap(150, 1, "stone", 1)
    local _, g18 = T.M.echo_tap(150, 1, "stone", 1.8)
    assert(near(g18, g1 * 1.8), "strong: 1.8 times")
    assert(near(T.echoes[4].gain, g18), "the right wall's echo: " .. T.echoes[4].gain .. ", not " .. g18)
end)

test("the tail's level follows how closed in you are", function()
    fname("40")
    local T = setup({ level = 40, rows = { ["40"] = { name = "T_Plain_L_A", kind = 0, area = 1 } } })
    local M = T.M
    M.env_step(100, 0, 0, 0)
    assert(near(T.reverb[1].wet, 0.9 * M.ENV_WET), "town")
    M.echo_wetmul = 1.25
    M.env_step(101, 0, 0, 0)
    assert(near(T.reverb[2].wet, 0.9 * M.ENV_WET * 1.25), "enclosed: louder tail")
end)

-- ---------------------------------------------------------------- around the corner
-- a short wall between you (0, 0) and the object (1000, 0): its ends at y -300 and 300
local SHORT = { 500, 520, -300, 300, 0, 600, mesh = "Stone_Wall" }
test("a way round the end of a wall", function()
    local T = setup()
    WORLD = { SHORT }
    ring(T)
    local o = { x = 1000, y = 0, z = 0 }
    local way = T.M.portal_find(0, 0, 82, o)
    assert(way, "found")
    assert(math.abs(way.y) > 300 and way.x > 300 and way.x < 700, string.format("past the end: (%.0f,%.0f)", way.x, way.y))
    assert(way.extra > 0 and way.extra < 600, "a bit longer: " .. way.extra)
    local deg = math.deg(way.bend)
    assert(deg > 50 and deg < 110, "bent: " .. deg)
    local g, fc = T.M.portal_effect(way)
    assert(g < 0.85 and g > 0.5 and fc < 9000 and fc > 4000, string.format("%.2f %.0f", g, fc))
    -- asked again with that way: the same, not its mirror on the other end
    local again = T.M.portal_find(0, 0, 82, o, way)
    assert(again and near(again.x, way.x) and near(again.y, way.y), "kept")
    -- a wall with no end in reach: no way round
    WORLD = { { 500, 520, -3000, 3000, 0, 600, mesh = "Stone_Wall" } }
    ring(T)
    assert(T.M.portal_find(0, 0, 82, o) == nil, "none")
    -- a ring from somewhere else: no guess
    WORLD = { SHORT }
    ring(T, 0, 0)
    assert(T.M.portal_find(400, 0, 82, o) == nil, "the ring is 400 away")
end)

test("occ_step: the way round sounds, the part through the wall gets quieter", function()
    local T = setup()
    local M = T.M
    local p = { GetAddress = function() return 0x7000 end }
    WORLD = { SHORT }
    ring(T)
    local inrange, slotof = { [1] = { x = 850, y = 0, z = 0, cat = "chest" } }, { [1] = 4 }
    M.occ_step(100, p, 0, 0, 82, inrange, slotof)
    local w = T.paths[4]
    assert(w and w.g > 0.5 and math.abs(w.y) > 300 and w.len > 1000, "the way sent")
    assert(near(T.occl[#T.occl].g, 0.5 * 0.6), "through the wall: " .. T.occl[#T.occl].g)
    -- back in range in another slot: the way along with the walls
    M.occ_resend(1, 7)
    assert(T.paths[7] and T.paths[7].g == w.g, "resent")
    -- the wall gone: open, no way
    WORLD = {}
    ring(T)
    M.occ_step(101, p, 0, 0, 82, inrange, slotof)
    assert(T.paths[4].g == 0, "no way any more")
    assert(T.occl[#T.occl].g == 1, "open")
    -- far sounds get none
    WORLD = { SHORT }
    ring(T)
    M.occ_reset()
    local far = { [1] = { x = 1500, y = 0, z = 0, cat = "exit" } }
    local n = T.paths.n
    M.occ_step(102, p, 0, 0, 82, far, { [1] = 2 })
    assert(T.paths[2] == nil or T.paths[2].g == 0, "beyond PORTAL_RANGE")
end)

test("how hidden: by how much longer the way round is", function()
    local M = setup().M
    assert(M.occ_deep(0) == 0 and M.occ_deep(-1) == 0 and M.occ_deep(150) == 1 and M.occ_deep(900) == 1, "0 to 1")
    assert(M.occ_deep(nil) == 1 and M.occ_deep(false) == 1, "no way known: in full")
    local last = 0
    for way = 1, 150 do
        local k = M.occ_deep(way)
        assert(k > last and k - last < 0.06, "a little more with every bit: " .. way)
        last = k
    end
    -- the direct sound: at the edge as in the open, a way on in between, far round in full
    local function sound(...) return M.occ_sound(...) end
    local g, fc, ga = sound(1, "stone", 0, 0, nil, 500, "chest")
    assert(g == 1 and fc == 21000 and ga == 0, "at the wall's edge: open")
    g, fc = sound(1, "stone", 25, 0, nil, 500, "chest")
    assert(g < 0.8 and g > 0.6 and fc < 6000 and fc > 2000, string.format("a step behind it: %.2f %.0f", g, fc))
    g, fc = sound(1, "stone", 200, 0, nil, 500, "chest")
    assert(g == 0.5 and fc == 800, "deep behind it")
    g, fc = sound(1, "stone", false, 0, nil, 500, "chest")
    assert(g == 0.5 and fc == 800, "no way round it")
    g, fc = sound(0, nil, nil, 200, nil, 500, "chest")
    assert(g == 0.6 and fc == 1500, "deep behind a house")
    g, fc = sound(1, "light", false, 200, nil, 500, "chest")
    assert(g == 0.6 and fc == 1500, "a hedge and a house: the house")
    -- the way round the corner: as much as the wall takes from the sound; not for far ones
    local way = { x = 300, y = 300, cost = 900, extra = 100, bend = 0 }
    g, fc, ga = sound(1, "stone", false, 0, way, 800, "chest")
    assert(near(g, 0.5 * 0.6) and near(ga, 0.85), "hidden: from the corner")
    g, fc, ga = sound(1, "stone", 0, 0, way, 800, "chest")
    assert(g == 1 and ga == 0, "at the edge: from where it is")
    g, fc, ga = sound(1, "light", false, 0, way, 800, "chest")
    assert(g > 0.6 and ga < 0.45, "behind a hedge: mostly from where it is")
    g, fc, ga = sound(1, "stone", false, 0, way, 1050, "chest")
    assert(near(ga, 0.85 / 2) and near(g, 0.5 * 0.8), "10.5 m off: half of it")
    g, fc, ga = sound(1, "stone", false, 0, way, 1200, "chest")
    assert(ga == 0 and g == 0.5, "12 m off: none")
    -- the shop's sound is all high up
    g, fc = sound(1, "stone", false, 0, nil, 500, "shop")
    assert(fc == 4000, "cut five times higher")
end)

test("the way round a wall the rays met: the smallest free bow, over it only outdoors", function()
    local M = setup().M
    M.occ_objs = true
    WORLD = { SHORT }   -- 5 m off, its ends at y -300 and 300
    local function round(y, sky)
        local o = { x = 1000, y = y, z = 0 }
        local w, _, mid = M.occ_trace(0, y, 82, o)
        return w > 0 and M.wall_round(0, y, 82, o, mid, sky), w
    end
    local last = 0
    for y = 299, 0, -20 do
        local way = round(y)
        assert(way and way >= last, "farther in, longer round: " .. y .. " " .. tostring(way))
        assert(M.occ_deep(way) - M.occ_deep(last) < 0.3, "never much more at once: " .. y)
        last = way
    end
    assert(round(299) < 2 and round(0) > 150, "1 off its end, in its middle")
    assert(round(310) == false and select(2, round(310)) == 0, "past its end: no wall")
    WORLD = { { 500, 520, -3000, 3000, 0, 600, mesh = "Stone_Wall" } }
    assert(round(0) == false, "a long wall: none")
    assert(round(0, true) == false, "nor over it, 6 m high")
    WORLD = { { 500, 520, -3000, 3000, 0, 300, mesh = "Stone_Wall" } }
    assert(round(0) == false and round(0, true) > 0 and round(0, true) < 30, "3 m high: over it, under the sky")
end)

test("occ_step: the searches take turns; who has just gone behind a wall waits for his", function()
    local T = setup()
    local M = T.M
    M.occ_objs = true
    local p = { GetAddress = function() return 0x7000 end }
    local inrange, slotof = {}, {}
    for i = 1, 7 do inrange[i], slotof[i] = { x = 1500, y = (i - 4) * 30, z = 0, cat = "exit" }, i - 1 end
    WORLD = {}
    M.occ_step(100, p, 0, 0, 82, inrange, slotof)
    assert(#T.occl == 7 and T.occl[7].g == 1, "all open")
    WORLD = { { 700, 720, -3000, 3000, 0, 600, mesh = "Stone_Wall" } }
    local function muffled()
        local n = 0
        for i = 1, 7 do if M.occ_state.by[i].g < 1 then n = n + 1 end end
        return n
    end
    M.occ_step(101, p, 0, 0, 82, inrange, slotof)
    assert(muffled() == M.OCC_SEARCHES, "three looked up, the rest as they were: " .. muffled())
    M.occ_step(101.1, p, 0, 0, 82, inrange, slotof)
    assert(muffled() == 2 * M.OCC_SEARCHES, "the next three: " .. muffled())
    M.occ_step(101.2, p, 0, 0, 82, inrange, slotof)
    assert(muffled() == 7, "all: " .. muffled())
    -- on: who waited longest first
    local seen = {}
    for k = 1, 3 do
        M.occ_step(101.2 + k, p, 0, 0, 82, inrange, slotof)
        for i = 1, 7 do if M.occ_state.by[i].searched == 101.2 + k then seen[i] = (seen[i] or 0) + 1 end end
    end
    for i = 1, 7 do assert(seen[i], "never again: " .. i) end
    -- a wall that comes in range with its sound: muffled from the first look on
    M.occ_reset()
    M.occ_step(110, p, 0, 0, 82, inrange, slotof)
    assert(muffled() == 7, "new ones: at once " .. muffled())
end)

-- ---------------------------------------------------------------- the room, measured
-- a room of walls: x from x1 to x2, y from y1 to y2 (cm), walls 20 thick, h high
local function room_walls(x1, x2, y1, y2, h, mesh)
    return {
        { x1 - 20, x2 + 20, y1 - 20, y1, 0, h, mesh = mesh }, { x1 - 20, x2 + 20, y2, y2 + 20, 0, h, mesh = mesh },
        { x1 - 20, x1, y1, y2, 0, h, mesh = mesh }, { x2, x2 + 20, y1, y2, 0, h, mesh = mesh },
    }
end
local function measure(T, ctx_house, cave, floor)
    local M = T.M
    M.env.inhouse = ctx_house
    M.env.lv = cave and { id = 21, reverb = true, kind = 2 } or { id = 40, kind = 0 }
    M.echo.floor = floor
    M.room_now = nil
    for _ = 1, 30 do ring(T) end   -- (30 rings: smoothed in)
    return M.room_now
end
test("the room by its size: a hut, a cathedral, a cave, a tunnel", function()
    local T = setup()
    WORLD = room_walls(-200, 200, -250, 250, 400, "Wood_Wall")   -- a 4 x 5 m wooden hut
    local hut = measure(T, true, false, "wood")
    WORLD = room_walls(-3000, 3000, -750, 750, 2500, "Stone_Wall")   -- a nave 60 x 15 m
    local cat = measure(T, true, false, "stone")
    WORLD = room_walls(-750, 750, -1000, 1000, 1500, "Rock_Cliff")   -- a cave chamber 15 x 20 m
    local cave = measure(T, false, true, "rock")
    WORLD = room_walls(-3500, 3500, -200, 200, 1500, "Rock_Cliff")   -- a tunnel 4 m wide
    local tun = measure(T, false, true, "rock")
    print(string.format("  hut %.2f/%.2f/%.2f s %.0f m2 %.1f m high; cathedral %.2f/%.2f/%.2f s %.0f m2 %.1f m high pre %.0f size %.2f; cave %.2f s; tunnel %.2f s",
        hut.rtL, hut.rtM, hut.rtH, hut.area, hut.H, cat.rtL, cat.rtM, cat.rtH, cat.area, cat.H, cat.pre, cat.size, cave.rtM, tun.rtM))
    assert(hut.rtM > 0.3 and hut.rtM < 0.9, "a hut: short")
    assert(hut.H < 3.5 and hut.area > 12 and hut.area < 22, "a hut: small and low")
    assert(cat.rtM > 3.5 and cat.rtM < 8, "a cathedral: long")
    assert(cat.rtL > cat.rtM and cat.rtH < cat.rtM, "  the lows longest, the highs shortest (the air)")
    assert(cat.pre > 20 and cat.size > hut.size, "  later and larger")
    assert(cave.rtM > 1.5 and cave.rtM < 5 and cave.cut == 8100, "a cave chamber: the game's darkness, ~3 s")
    assert(tun.rtM < cave.rtM, "a narrow tunnel: shorter than the chamber")
    assert(cat.ceil_mat == "stone" and cave.ceil_mat == "rock", "ceilings of the walls' stuff")
end)

test("outdoors by the walls around: an alley, a street, a field", function()
    local T = setup()
    local function out(world)
        WORLD = world
        return measure(T, false, false, "stone")
    end
    local alley = out({ { -4000, 4000, -170, -150, 0, 800, mesh = "Stone_Wall" }, { -4000, 4000, 150, 170, 0, 800, mesh = "Stone_Wall" },
        { 500, 520, -150, 150, 0, 800, mesh = "Stone_Wall" } })
    local street = out({ { -4000, 4000, -420, -400, 0, 800, mesh = "Stone_Wall" }, { -4000, 4000, 400, 420, 0, 800, mesh = "Stone_Wall" } })
    local field = out({})
    print(string.format("  alley %.2f s wet %.2f; street %.2f s wet %.2f; field %.2f s wet %.2f",
        alley.rtM, alley.wet, street.rtM, street.wet, field.rtM, field.wet))
    assert(field.rtM < 0.3 and field.wet <= 0.35, "a field: nearly dry")
    assert(street.rtM > 0.6 and street.rtM < 2.0, "a street: some")
    -- (an alley's walls answer more often, but each bounce loses as much to the sky: between
    -- walls farther apart the tail is longer, as for parallel walls in real life)
    assert(alley.rtM > 0.6 and alley.rtM < 2.0 and alley.pre < street.pre, "an alley: some, sooner")
    assert(not street.enclosed and street.H == nil, "no ceiling outdoors")
end)

test("an open side toward the camera (invisible wall) is no hall", function()
    local T = setup()
    -- a hut with three walls on channel 0; the fourth only stops the player (invisible)
    local w = room_walls(-200, 200, -250, 250, 400, "Wood_Wall")
    w[4].unseen = true   -- (the x = 200 side)
    WORLD = w
    local hut = measure(T, true, false, "wood")
    -- by channel 0 alone the ray east runs 40 m: this stays a hut only through the bound
    assert(hut.area < 60, "bounded: " .. hut.area)
end)

test("who walks along with you is no wall of the room", function()
    -- (user logs 2026-12-21/22: an old man guided through houses and caves, a lone wall 60 to
    -- 80 from the player in more than half of the rings)
    local function room(cave, behind)
        local T = setup()
        WORLD = room_walls(-300, 300, -400, 400, 500, cave and "Rock_Cliff" or "Wood_Wall")
        WORLD[4].unseen = not cave
        if behind then WORLD[#WORLD + 1] = { -100, -40, -40, 40, 0, 170, mesh = "CharacterMesh0", follower = true } end
        local r = measure(T, not cave, cave, cave and "rock" or "wood")
        return r, T.M.echo.free[9], T.echoes[8]   -- (ray 9 of 16, index 8: straight behind)
    end
    for _, cave in ipairs({ false, true }) do
        local what = cave and "cave" or "house"
        local r0, free0, e0 = room(cave, false)
        local r1, free1, e1 = room(cave, true)
        assert(near(free0, 300) and near(free1, 300), what .. ": the wall behind, 3 m: " .. free0 .. " / " .. free1)
        assert(near(e1.gain, e0.gain) and near(e1.delay, e0.delay), what .. ": its echo as without them")
        assert(near(r1.area, r0.area) and near(r1.rtM, r0.rtM), what .. ": the same room")
    end
end)

test("inside a house its room box bounds the ring (no front wall in the level)", function()
    local T = setup()
    local w = room_walls(-200, 200, -250, 250, 400, "Wood_Wall")
    table.remove(w, 4)   -- no wall at all toward +x (the camera's side)
    w[#w + 1] = { 1400, 1500, -2000, 2000, 0, 300, mesh = "ObjMD_Grass_Wall_Short_A" }   -- hedges outside, 14 m off
    WORLD = w
    T.M.env.home_box = { minx = -150, maxx = 150, miny = -200, maxy = 200 }
    local hut = measure(T, true, false, "wood")
    T.M.env.home_box = nil
    assert(hut.area < 40, "bounded by the box: " .. hut.area)
    assert(T.echoes[0].delay < 2 * 400 / 34.3, "the echo ahead comes from the box's wall, not the hedge")
end)

test("the network's size moves in steps, not at every step you take", function()
    local M = setup().M
    local a = M.room_size_step(0.83, nil)
    assert(M.room_size_step(0.88, a) == a, "within 12 %: kept")
    assert(M.room_size_step(1.2, a) ~= a, "a real change: a new size")
end)

test("measured rooms go to the shim; a preset when there is none", function()
    fname("40")
    local T = setup({ level = 40, rows = { ["40"] = { name = "T_Plain_L_A", kind = 0, area = 1 } } })
    local M = T.M
    M.env_step(100, 0, 0, 0)
    assert(T.reverb[1].rtM == 1.1, "no ring yet: the town preset")
    M.room_now = { key = "out:40", ctx = "out", rtL = 0.9, rtM = 0.8, rtH = 0.5, pre = 15, size = 0.6, cut = 12000, wet = 1.0 }
    M.env_step(101, 0, 0, 0)
    local r = T.reverb[#T.reverb]
    assert(r.rtM == 0.8 and r.rtL == 0.9 and r.pre == 15, "measured: as measured")
    -- a measured house is not used outside of it
    M.room_now = { key = "house:40", ctx = "house", rtL = 2, rtM = 2, rtH = 2, pre = 9, size = 1, cut = 12000, wet = 1 }
    M.env_step(102, 0, 0, 0)
    assert(T.reverb[#T.reverb].rtM == 1.1, "another context: the preset")
end)

test("the doorway: street and house blend across it, the open door leaks", function()
    fname("40")
    local door = { x = 0, y = 0, z = 0, GetAddress = function() return 0xB0 end }
    local T = setup({ level = 40, rows = { ["40"] = { name = "T_Plain_L_A", kind = 0, area = 1 } }, doors = { door } })
    local M = T.M
    M.house_plane = function() return { cx = 0, cy = 0, nx = 1, ny = 0 } end   -- the house lies at +x
    M.house_box = function() return { minx = 100, maxx = 900, miny = -400, maxy = 400 } end
    local function at(x)
        M.env.t = -1
        M.env_step(200 + x / 1000, x, 0, 0)
        local s0, s1
        for k = #T.rooms, 1, -1 do
            if T.rooms[k].r == 0 and not s0 then s0 = T.rooms[k] end
            if T.rooms[k].r == 1 and not s1 then s1 = T.rooms[k] end
        end
        return s0, s1
    end
    local s0, s1 = at(-500)
    assert(s0.w == 1 and s1.w > 0 and s1.w < 0.2, string.format("5 m out: the street, the house leaks %.2f", s1.w))
    assert(s1.rtM > 0.2 and s1.size < 1, "the house from its box: a room of its size")
    s0, s1 = at(0)
    assert(near(s0.w, 0.5) and near(s1.w, 0.5), "in the doorway: half and half")
    -- inside (the game's flag), 1.5 m in: the house, the street leaks a little
    T.opts.inside = 0xB0
    s0, s1 = at(150)
    assert(s1.w == 1 and s0.w > 0 and s0.w < 0.2, string.format("inside: the house, the street leaks %.2f", s0.w))
end)

test("the floor answers from below, a ceiling only indoors", function()
    local T = setup()
    WORLD = room_walls(-3000, 3000, -750, 750, 2500, "Stone_Wall")
    measure(T, true, false, "stone")
    local f, c = T.echoes[16], T.echoes[17]
    assert(f and f.dz == -1 and f.gain > 0 and near(f.delay, 2 * 152 / 34.3), "floor: below, ~9 ms")
    assert(c and c.dz == 1 and c.gain > 0 and c.delay > 50, "ceiling: above, late in a high hall")
    measure(T, false, false, "grass")
    assert(T.echoes[17].gain == 0, "outdoors: no ceiling")
    assert(T.echoes[16].gain < f.gain, "grass answers less than stone")
end)

test("a hall level: the context by its name; a house inside it, a flagged cave stay", function()
    local M = setup().M
    assert(M.room_ctx({ id = 64, kind = 0, name = "T_River_L_C" }, false) == "hall", "Heiligenbrueck's cathedral: a hall")
    assert(M.room_ctx({ id = 62, kind = 0, name = "T_River_L_A" }, false) == "out", "the town's streets: outdoors")
    assert(M.room_ctx({ id = 64, kind = 0, name = "T_River_L_C" }, true) == "house", "a room inside the hall: a house")
    assert(M.room_ctx({ id = 132, kind = 0, name = "T_Sea_L_C", reverb = true }, false) == "interior",
        "a town level with the game's reverb flag (the auction room): an interior")
    assert(M.room_ctx({ id = 21, kind = 2, name = "D_Mount_1_1", reverb = true }, false) == "cave",
        "a dungeon with the flag: a cave")
end)

test("a town level with the reverb flag: a stone hall as high as its floor suggests, not a cave", function()
    local M = setup().M
    local arena = { id = 166, kind = 0, area = 7, reverb = true, name = "T_Forest_L_C" }
    assert(M.room_ctx(arena, false) == "interior", "Victorskuhl's arena: an interior")
    assert(M.room_ctx(arena, true) == "house", "its side rooms: a house")
    local name, p = M.env_room_for(arena)
    assert(name == "interior" and p.rt < 2.0, "until measured: an interior's preset: " .. name)
    -- the arena's lobby, 12 x 13 m, its walls drawn 11 m high, a rock floor
    local function lobby(lv)
        local T = setup()
        WORLD = room_walls(-600, 600, -650, 650, 1100, "ObjMD_Coliseum_In")
        T.M.env.inhouse, T.M.env.lv = false, lv
        T.M.echo.floor = "rock"
        T.M.room_now = nil
        for _ = 1, 30 do ring(T) end
        return T.M.room_now
    end
    local cave = lobby({ id = 21, kind = 2, reverb = true, name = "D_Cave_Test" })
    local hall = lobby(arena)
    print(string.format("  the lobby as a cave: %.1f m high, %.2f s; as an interior: %.1f m high, %.2f s",
        cave.H, cave.rtM, hall.H, hall.rtM))
    assert(cave.ctx == "cave" and hall.ctx == "interior", cave.ctx .. " / " .. hall.ctx)
    assert(hall.H < 8 and hall.H < cave.H, "as high as its floor suggests")
    assert(hall.rtM < 0.85 * cave.rtM and hall.rtM > 1.2, "a stone hall: shorter than the cave, still a hall")
end)

test("a manor: furnished, as high as its floor suggests -- not a bare cave 15 m high", function()
    local M = setup().M
    local morlock = { id = 105, kind = 2, area = 6, reverb = true, name = "D_Cliff_2_1" }
    assert(M.room_ctx(morlock, false) == "manor", "Haus Morlock: a manor, its cave flag or not")
    assert(M.room_ctx(morlock, true) == "house", "its study rooms: a house")
    assert(M.room_ctx({ id = 21, kind = 2, name = "D_Mount_1_1", reverb = true }, false) == "cave", "a flagged cave stays")
    local name, p = M.env_room_for(morlock)
    assert(name == "manor" and p.rt < 1.5, "until measured: a manor's preset, not a cave's: " .. name)
    -- the same hall, 13 x 17 m, its walls drawn 15 m high, a carpet: as a cave and as a manor
    local function hall(lvname)
        local T = setup()
        WORLD = room_walls(-650, 650, -850, 850, 1500, "ObpMD_Co_D_Residence_Wall_A2")
        T.M.env.inhouse, T.M.env.lv = false, { id = 105, kind = 2, reverb = true, name = lvname }
        T.M.echo.floor = "carpet"
        T.M.room_now = nil
        for _ = 1, 30 do ring(T) end
        return T.M.room_now
    end
    local cave, manor = hall("D_Cave_Test"), hall("D_Cliff_2_1")
    print(string.format("  the hall as a cave: %.1f m high, %.2f s; as a manor: %.1f m high, %.2f s",
        cave.H, cave.rtM, manor.H, manor.rtM))
    assert(cave.ctx == "cave" and manor.ctx == "manor", cave.ctx .. " / " .. manor.ctx)
    assert(cave.H >= 14, "as a cave: as high as its walls are drawn")
    assert(manor.H < 10, "a manor: as high as its floor suggests")
    assert(manor.rtM < 0.6 * cave.rtM and manor.rtM < 2.0, "a manor rings much shorter")
end)

test("a hall with pews: the high ring finds its walls, it rings like a cathedral", function()
    local T = setup()
    local M = T.M
    -- a nave 30 x 18 m of stone, 15 m high; pews 1.7 m high 1.5 m on both sides of you
    local w = room_walls(-1500, 1500, -900, 900, 1500, "ObjMD_Daiseido_Wall_B")
    w[#w + 1] = { -1200, 1200, 150, 200, 0, 170, mesh = "ObpMD_Co_Bench_A" }
    w[#w + 1] = { -1200, 1200, -200, -150, 0, 170, mesh = "ObpMD_Co_Bench_A" }
    WORLD = w
    local function hall(name)
        M.env.inhouse = false
        M.env.lv = { id = 64, kind = 0, name = name }
        M.echo.floor = "stone"
        M.room_now = nil
        for _ = 1, 30 do ring(T) end
        return M.room_now
    end
    local h = hall("T_River_L_C")
    print(string.format("  hall %.2f/%.2f/%.2f s, %.0f m2, %.1f m wide, %.1f m high, pre %.0f ms, wet %.2f",
        h.rtL, h.rtM, h.rtH, h.area, h.width, h.H, h.pre, h.wet))
    assert(h.ctx == "hall" and h.enclosed, "a hall: enclosed")
    assert(h.width > 15 and h.area > 400, "the walls, not the pews: " .. h.width .. " m wide")
    assert(h.rtM > 3 and h.rtM < 7 and h.rtL > h.rtM and h.rtH < h.rtM, "rings like a cathedral: " .. h.rtM)
    assert(h.H > 10 and h.ceil_mat == "stone", "a high stone vault")
    -- the echoes stay at head height: the pew beside you answers
    assert(math.abs(T.echoes[4].delay - 2 * 150 / 34.3) < 0.05, "the pew's echo: " .. T.echoes[4].delay)
    -- the same place as a town (no hall): measured as wide, but under the sky
    local o = hall("T_River_L_A")
    assert(o.ctx == "out" and o.width > 15 and o.rtM < 0.6 * h.rtM, string.format("outdoors the same walls ring less: %.2f s", o.rtM))
    -- a carpet runner under you damps a hall only a little
    M.echo.floor = "carpet"
    local hc = hall("T_River_L_C")
    assert(hc.rtM > 0.7 * h.rtM, "carpet under you: " .. hc.rtM)
end)

test("the high ring: a garden wall under the open sky stays a wall", function()
    local T = setup()
    local M = T.M
    WORLD = { { -2000, 2000, 300, 320, 0, 200, mesh = "Stone_Wall" },        -- 2 m high, 3 m to the right
              { -2000, 2000, 1500, 1520, 0, 900, mesh = "Stone_Wall" } }     -- a house wall 15 m off, behind it
    M.env.inhouse = false
    M.env.lv = { id = 40, kind = 0 }
    for _ = 1, 8 do ring(T) end
    assert(math.abs(M.echo.shape[5] - 1500) < 30, "beyond a low wall the high ring's wall: " .. M.echo.shape[5])
    WORLD = { { -2000, 2000, 300, 320, 0, 200, mesh = "Stone_Wall" } }       -- nothing behind it
    for _ = 1, 8 do ring(T) end
    assert(math.abs(M.echo.shape[5] - 300) < 30, "open above it: the low wall stands: " .. M.echo.shape[5])
end)

test("the high ring: not in a house (its walls end below it, the street's walls behind)", function()
    local T = setup()
    local w = room_walls(-200, 200, -250, 250, 300, "Wood_Wall")             -- a hut's walls, 3 m high
    w[#w + 1] = { -2000, 2000, 1500, 1520, 0, 900, mesh = "Stone_Wall" }     -- the street's house walls
    w[#w + 1] = { -2000, 2000, -1520, -1500, 0, 900, mesh = "Stone_Wall" }
    WORLD = w
    local hut = measure(T, true, false, "wood")
    assert(hut.area < 30 and hut.rtM < 0.9, string.format("the hut stays a hut: %.0f m2, %.2f s", hut.area, hut.rtM))
end)

test("materials refined: curtains, banners, upholstery, bookshelves, pews, arches", function()
    local M = setup().M
    local cases = {
        { "ObpMD_Curtain_Plain_Castle_A2_1", nil, "cloth" },
        { "ObjMD_Daiseido_Flag_E", nil, "cloth" },
        { "ObjMD_Chair_F_Sofa", nil, "cloth" },
        { "ObjMD_Bookshelf_A", nil, "books" },
        { "ObpMD_Co_Bench_A_4_1", nil, "wood" },
        { "ObjMD_Daiseido_Arch", nil, "stone" },
        { "MbdMD_Plain_add_Window_1F_A", nil, "house" },   -- (a house's wall with a window: no pane)
    }
    for _, c in ipairs(cases) do
        local m = M.occ_classify(c[1], c[2])
        assert(m == c[3], c[1] .. " -> " .. m)
    end
    local g1, f1 = M.occ_effect(1, "cloth")
    local g2, f2 = M.occ_effect(1, "stone")
    assert(g1 > g2 and f1 > f2, "a curtain muffles less than stone")
    local _, ec = M.echo_tap(300, 1, "cloth", 1)
    local _, es = M.echo_tap(300, 1, "stone", 1)
    assert(ec < es / 3, "a curtain hardly echoes")
end)

-- a hall measured: walls and pillars that collide up to 5 m but are drawn 14 m high, pews
local function nave(top)
    local w = room_walls(-1200, 1200, -700, 700, 500, "ObjMD_Daiseido_Wall_B")
    for _, b in ipairs(w) do b.top = top end
    for _, x in ipairs({ -900, -300, 300, 900 }) do
        w[#w + 1] = { x - 50, x + 50, 400, 500, 0, 500, mesh = "ObjMD_Daiseido_Pillar_A", top = top }
        w[#w + 1] = { x - 50, x + 50, -500, -400, 0, 500, mesh = "ObjMD_Daiseido_Pillar_A", top = top }
    end
    w[#w + 1] = { -1000, 1000, 150, 200, 0, 170, mesh = "ObpMD_Co_Bench_A" }
    w[#w + 1] = { -1000, 1000, -200, -150, 0, 170, mesh = "ObpMD_Co_Bench_A" }
    return w
end
local function in_hall(T, name, floor)
    local M = T.M
    M.env.inhouse = false
    M.env.lv = { id = 64, kind = 0, name = name or "T_River_L_C" }
    M.echo.floor = floor or "stone"
    M.room_now = nil
    for _ = 1, 30 do ring(T) end
    return M.room_now
end

test("a hall's height measured from its walls' and pillars' drawn tops, not its collision", function()
    local T = setup()
    WORLD = nave(1400)
    local h = in_hall(T)
    print(string.format("  measured %.1f m (%d walls) -> %.1f m high (estimate %.1f), %.2f/%.2f/%.2f s",
        h.Hm or -1, h.Hn or 0, h.H, h.Hest or -1, h.rtL, h.rtM, h.rtH))
    assert(h.Hm and math.abs(h.Hm - 14) < 0.5, "the drawn tops: 14 m, not the 5 m collision")
    assert(math.abs(h.H - 14) < 0.5, "the nave as high as its pillars")
    local T2 = setup({ nobounds = true })   -- (the same without bounds from the shim: the estimate)
    local est = in_hall(T2)
    assert(est.Hm == nil and math.abs(est.H - est.Hest) < 0.1 * est.Hest, "no bounds: the estimate, as before")
    -- a nave twice as high rings longer
    local T3 = setup()
    WORLD = nave(2800)
    local hi = in_hall(T3)
    assert(hi.H > 27 and hi.rtM > h.rtM * 1.2, string.format("28 m high: %.2f s against %.2f s", hi.rtM, h.rtM))
    -- a low proxy mesh (drawn 3 m) doesn't make the nave a cellar: at least 0.6 x the estimate
    local T4 = setup()
    WORLD = nave(300)
    local px = in_hall(T4)
    assert(px.H >= 0.6 * px.Hest * 0.95, "a proxy's low top: kept at 0.6 x the estimate")
end)

test("outdoors: tall facades ring, garden walls of the same plan hardly", function()
    local function street(top)
        local T = setup()
        WORLD = { { -4000, 4000, -420, -400, 0, top, mesh = "Stone_Wall" }, { -4000, 4000, 400, 420, 0, top, mesh = "Stone_Wall" } }
        T.M.env.inhouse = false
        T.M.env.lv = { id = 40, kind = 0 }
        T.M.echo.floor = "stone"
        T.M.room_now = nil
        for _ = 1, 30 do ring(T) end
        return T.M.room_now
    end
    local tall, low = street(1000), street(200)
    print(string.format("  facades 10 m: %.2f s (closed %.2f -> %.2f); garden walls 2 m: %.2f s (closed %.2f -> %.2f)",
        tall.rtM, tall.closed, tall.closed_eff, low.rtM, low.closed, low.closed_eff))
    assert(tall.rtM > low.rtM * 1.5, "the facades ring longer")
    assert(low.closed_eff < 0.3 * low.closed, "a 2 m wall hides little sky")
end)

test("the floor measured round the room: a rug counts by its share", function()
    local function room(floor)
        local T = setup()
        local w = room_walls(-400, 400, -300, 300, 400, "Wood_Wall")
        for _, b in ipairs(floor) do w[#w + 1] = b end
        WORLD = w
        local r = measure(T, true, false, "stone")
        return r, T.M
    end
    local stone = room({ { -400, 400, -300, 300, -20, 0, phys = "FootStep_Stone", mesh = "Floor" } })
    local half = room({ { -400, 0, -300, 300, -20, 0, phys = "FootStep_Stone", mesh = "Floor" },
                        { 0, 400, -300, 300, -20, 0, phys = "FootStep_Carpet", mesh = "Floor" } })
    local carpet, Mc = room({ { -400, 400, -300, 300, -20, 0, phys = "FootStep_Carpet", mesh = "Floor" } })
    print(string.format("  stone %.2f s, half carpet %.2f s, carpet %.2f s (%s)", stone.rtM, half.rtM, carpet.rtM,
        Mc.floor_mix_str(Mc.echo)))
    assert(stone.rtM > half.rtM and half.rtM > carpet.rtM, "the more carpet, the shorter")
    assert(Mc.floor_mix_str(Mc.echo):find("carpet 100%", 1, true), "all carpet")
end)

test("the critical distance: a nave ~3 m, a house held at 2 m, a street farther, a field far", function()
    local function run(world, ctx, name, floor)
        local T = setup({ phys = true })
        WORLD = world
        local M = T.M
        M.env.inhouse = ctx == "house"
        M.env.lv = { id = 64, kind = 0, name = name }
        M.echo.floor = floor or "stone"
        M.room_now = nil
        for _ = 1, 30 do ring(T) end
        return M.room_now, M
    end
    local hall, M = run(nave(1400), "hall", "T_River_L_C")
    local hut = run(room_walls(-200, 200, -250, 250, 300, "Wood_Wall"), "house", "x", "wood")
    local street = run({ { -4000, 4000, -420, -400, 0, 800, mesh = "Stone_Wall" },
                         { -4000, 4000, 400, 420, 0, 800, mesh = "Stone_Wall" } }, "out", "x")
    local field = run({}, "out", "x", "grass")
    print(string.format("  critical distance: nave %.1f m (wet %.2f), hut %.1f m (wet %.2f), street %.1f m (wet %.2f), field %.1f m (wet %.2f)",
        hall.rc, hall.wet, hut.rc, hut.wet, street.rc, street.wet, field.rc, field.wet))
    -- (this nave, 24 x 14 x 14 m, rings ~4.7 s: physically 1.8 m, held at 2 m; Heiligenbrueck's
    -- nave, 790 m2 and 15 m high, ~2.8 m)
    assert(hall.rc >= 2.0 and hall.rc < 4.5, "a nave: 2-4 m")
    assert(hut.rc == 2.0, "a hut: held at 2 m (physically under 1 m)")
    assert(street.rc > hall.rc and field.rc > street.rc, "outdoors farther, an open field farthest")
    -- the level: the reverb as loud as the direct sound at the critical distance
    local e = mock_energy(hall.rtM, hall.size)
    local k = hall.wet * M.ROOM_SEND_FLAT * hall.rc * 100 * math.sqrt(e * M.ROOM_CH)
    assert(math.abs(k - 150) < 150 * 0.15, "wet x send x rc x sqrt(energy) = the radar's 150: " .. k)
    assert(field.wet < street.wet, "an open field: hardly any reverb")
end)

test("env_step: with the shim's energy the send is flat and the room's own level goes out", function()
    fname("40")
    local T = setup({ phys = true, level = 40, rows = { ["40"] = { name = "T_Plain_L_A", kind = 0, area = 1 } } })
    T.M.env_step(100, 0, 0, 0)
    assert(T.reverb[#T.reverb].flat == 1, "flat send")
    local T2 = setup({ level = 40, rows = { ["40"] = { name = "T_Plain_L_A", kind = 0, area = 1 } } })
    T2.M.env_step(100, 0, 0, 0)
    assert(T2.reverb[#T2.reverb].flat == 0, "an older shim: the rising send")
end)

test("flutter between two parallel walls: the echoes of the echoes, ever weaker", function()
    local T = setup()
    local M = T.M
    -- a corridor 3 m wide: walls 1 m to the right, 2 m to the left, stone
    WORLD = { { -4000, 4000, 100, 120, 0, 600, mesh = "Stone_Wall" }, { -4000, 4000, -220, -200, 0, 600, mesh = "Stone_Wall" } }
    M.env.inhouse, M.env.lv = false, { id = 40, kind = 0 }
    for _ = 1, 4 do ring(T) end
    local e = T.echoes
    assert(M.echo.flutter and math.abs(M.echo.flutter.W - 300) < 5, "the pair: 3 m across")
    -- shim echoes 18..25: orders 2..5, the right side (ray 5) then the left (ray 13)
    local W, a, b = 300, 100, 200
    local want = { 2 * W, 2 * W, 2 * W + 2 * a, 2 * W + 2 * b, 4 * W, 4 * W, 4 * W + 2 * a, 4 * W + 2 * b }
    for k = 0, 7 do
        local x = e[18 + k]
        assert(x and x.gain > 0, "flutter echo " .. k)
        assert(math.abs(x.delay - want[k + 1] / 34.3) < 0.3, string.format("echo %d after %.1f ms (want %.1f)", k, x.delay, want[k + 1] / 34.3))
    end
    assert(e[18].dy > 0.9 and e[19].dy < -0.9, "from the right wall, then the left")
    assert(e[18].gain > e[22].gain and e[22].gain > 0, "order 4 weaker than order 2")
    assert(e[18].gain < e[4].gain, "weaker than the wall's own echo")
    -- one wall only: no flutter; hedges: no flutter
    WORLD = { { -4000, 4000, 100, 120, 0, 600, mesh = "Stone_Wall" } }
    for _ = 1, 4 do ring(T) end
    assert(M.echo.flutter == nil and e[18].gain == 0, "one wall: none")
    WORLD = { { -4000, 4000, 100, 120, 0, 600, mesh = "ObjMD_Grass_Wall_Short_A" },
              { -4000, 4000, -220, -200, 0, 600, mesh = "ObjMD_Grass_Wall_Short_A" } }
    for _ = 1, 4 do ring(T) end
    assert(M.echo.flutter == nil, "hedges: none")
end)

test("a ray that starts inside a volume is no wall; a room needs walls round you", function()
    local T = setup()
    local M = T.M
    -- you inside an invisible volume (a level loading): every ray hits at once
    WORLD = { { -60, 60, -60, 60, 0, 300, unseen = true } }
    M.env.inhouse, M.env.lv = false, { id = 21, reverb = true, kind = 2 }
    M.room_now = nil
    for _ = 1, 5 do ring(T) end
    assert(M.room_now == nil, "no room from hits at 0")
    for i = 0, 15 do assert(T.echoes[i].gain == 0, "no echo from inside: " .. i) end
    -- the cave's walls: measured
    WORLD = room_walls(-750, 750, -1000, 1000, 1500, "Rock_Cliff")
    for _ = 1, 5 do ring(T) end
    assert(M.room_now and M.room_now.area > 200, "then the cave")
end)

test("the level follows the radar's own law: at 9 dB per doubling the reverb is set lower", function()
    local T = setup({ phys = true })
    local M = T.M
    local w6 = M.room_wet(4.9, 0.6, 2.8)
    M.RADAR_SLOPE = 9
    local w9 = M.room_wet(4.9, 0.6, 2.8)
    local e = mock_energy(4.9, 0.6)
    local direct = (150 / 280) ^ (9 / 6.0206)
    assert(math.abs(w9 * M.ROOM_SEND_FLAT * math.sqrt(e * M.ROOM_CH) - direct) < 1e-6, "as loud as the direct sound at rc")
    assert(w9 < w6, string.format("steeper law, lower level: %.2f < %.2f", w9, w6))
end)

test("outdoors open to the sky: the trapped share, a farther critical distance", function()
    local function street(top)
        local T = setup({ phys = true })
        WORLD = { { -4000, 4000, -420, -400, 0, top, mesh = "Stone_Wall" }, { -4000, 4000, 400, 420, 0, top, mesh = "Stone_Wall" } }
        T.M.env.inhouse, T.M.env.lv = false, { id = 40, kind = 0 }
        T.M.echo.floor = "stone"
        T.M.room_now = nil
        for _ = 1, 30 do ring(T) end
        return T.M.room_now, T
    end
    local tall = street(1200)
    local low = street(250)
    print(string.format("  facades 12 m: trapped %.2f, critical distance %.1f m; walls 2.5 m: trapped %.2f, %.1f m",
        tall.trap, tall.rc, low.trap, low.rc))
    assert(tall.trap > 0.5 and low.trap < 0.25, "tall facades keep the sound, low walls let it go up")
    assert(low.rc > tall.rc, "less trapped: the reverb farther off")
end)

test("outdoors far sounds feed the reverb less: the falloff beyond the critical distance", function()
    fname("40")
    local T = setup({ phys = true, level = 40, rows = { ["40"] = { name = "T_Plain_L_A", kind = 0, area = 1 } } })
    local M = T.M
    M.room_now = { key = "out:40", ctx = "out", rtL = 0.9, rtM = 0.8, rtH = 0.5, pre = 15, size = 0.6, cut = 12000,
                   wet = 0.6, rc = 5.5 }
    M.env_step(100, 0, 0, 0)
    local f = T.falloffs[#T.falloffs]
    assert(f and f.ref == 550 and f.slope > 6 and f.slope < 6.1, "outdoors: 6 dB per doubling beyond 5.5 m")
    -- in a house: none (one reverberant field for the whole room)
    local door = { x = 0, y = 0, z = 0, GetAddress = function() return 0xB0 end }
    local T2 = setup({ phys = true, level = 40, rows = { ["40"] = { name = "T_Plain_L_A", kind = 0, area = 1 } },
                       doors = { door }, inside = 0xB0 })
    T2.M.house_plane = function() return { cx = 0, cy = 0, nx = 1, ny = 0 } end
    T2.M.house_box = function() return { minx = -400, maxx = 400, miny = -400, maxy = 400 } end
    T2.M.env_step(100, 10, 0, 0)
    local f2 = T2.falloffs[#T2.falloffs]
    assert(f2 and f2.slope == 0, "in a house: none")
end)

test("flutter outdoors escapes over the walls; under a ceiling it stays", function()
    local function corridor(inhouse)
        local T = setup()
        WORLD = { { -4000, 4000, 100, 120, 0, 400, mesh = "Stone_Wall" }, { -4000, 4000, -220, -200, 0, 400, mesh = "Stone_Wall" } }
        T.M.env.inhouse, T.M.env.lv = inhouse, { id = 40, kind = 0 }
        for _ = 1, 6 do ring(T) end
        return T.echoes
    end
    local out, inside = corridor(false), corridor(true)
    assert(out[18].gain > 0 and out[18].gain < inside[18].gain * 0.8, "order 2 outdoors weaker")
    assert(out[24].gain < inside[24].gain * 0.4, "order 5 outdoors much weaker")
end)

test("the walls' distance around you goes to the shim (near sounds' echoes weaker)", function()
    local T = setup()
    WORLD = room_walls(-200, 200, -250, 250, 300, "Wood_Wall")   -- walls 2..3.2 m around
    ring(T)
    local e = T.walls[#T.walls].eref
    assert(e and e >= 200 and e <= 325, "the median wall: " .. tostring(e))
    WORLD = {}
    ring(T)
    assert(T.walls[#T.walls].eref == 300, "none around: 3 m")
end)

test("in a house the level editor's collision box is a wall; outdoors nothing you see or hear", function()
    -- (until 2026-12-22 a fence outdoors: up to 84 % of a town's rays ended at one)
    local function right_wall(inhouse, behind)
        local T = setup()
        WORLD = { { -2000, 2000, 30, 50, 0, 400, mesh = "", actor = "KSMapEditorBP_T_Cliff_M_A_F_Collision_C_0" }, behind }
        T.M.env.inhouse, T.M.env.lv = inhouse, { id = 101, kind = 0 }
        for _ = 1, 3 do ring(T) end
        return T.echoes[4], T.M.echo
    end
    local hin, ein = right_wall(true)
    assert(ein.hitmat[5] == "wall" and ein.free[5] == 30 and hin.gain > 0.1, "in a house: a wall's clear echo")
    local hout, eout = right_wall(false)
    assert(eout.hitmat[5] == nil and eout.free[5] == eout.free[13] and hout.gain == 0, "outdoors: open, no echo")
    hout, eout = right_wall(false, { -2000, 2000, 600, 620, 0, 400, mesh = "Stone_Wall" })
    assert(eout.hitmat[5] == "stone" and eout.free[5] == 600 and math.abs(hout.delay - 1200 / 34.3) < 0.01, "the wall behind it answers")
end)

test("the tail comes almost only from where the walls are, indoors and out", function()
    -- a wall on the right outdoors, a wooden room indoors: a low base and a hard lean both
    local T = setup()
    WORLD = { { -2000, 2000, 150, 170, 0, 600, mesh = "Stone_Wall" } }
    ring(T)
    local w = T.walls[#T.walls]
    assert(w.base == 0.05 and w.lean == 1.5, "outdoors: base " .. tostring(w.base) .. ", lean " .. tostring(w.lean))
    assert(w[2] > w[4], "it leans right")
    local T2 = setup()
    WORLD = room_walls(-200, 200, -250, 250, 300, "Wood_Wall")
    measure(T2, true, false, "wood")
    local w2 = T2.walls[#T2.walls]
    assert(w2.base == 0.05 and w2.lean == 1.5, "indoors: base " .. tostring(w2.base) .. ", lean " .. tostring(w2.lean))
end)

-- ---------------------------------------------------------------- the spaces beside you
-- (2026-12-04, user: walking past an alley, a person in front of it rings into it, and the
-- alley's reverb comes back out of it)
-- a street 7 m wide along x, you at (0, 0); on the right two houses, their fronts at y 300,
-- with an alley 2 m wide between them (x -100..100) up to its end wall at y 1500
local function street(alley_half, front_mesh)
    local h = alley_half or 100
    local m = front_mesh or "Stone_Wall"
    return {
        { -3000, -h, 300, 1500, 0, 600, mesh = m },   -- the left house
        { h, 3000, 300, 1500, 0, 600, mesh = m },     -- the right house
        { -h, h, 1500, 1520, 0, 600, mesh = "Stone_Wall" },   -- the alley's end
        { -3000, 3000, -420, -400, 0, 600, mesh = "Stone_Wall" },   -- across the street
    }
end
-- (the scan goes in parts, one or more per echo ring: rings until it is done)
local function space_ring(T, x, y)
    T.M.space.t, T.M.space.job = -1, nil
    for _ = 1, 8 do ring(T, x, y) end
end

test("space_probe, space_fronts: on the front, into the gap, its side, before it; the fronts", function()
    local M = setup().M
    local function tr(...) return M.trace_hit(...) end
    WORLD = street(100)
    local fr = { nx = 0, ny = -1, d = 300 }   -- (the houses' fronts, from (0, 0))
    assert(M.space_probe(0, 0, 152, 500, 300, fr, tr) == "on", "the house front")
    assert(M.space_probe(0, 0, 152, 0, 300, fr, tr) == "gap", "into the alley")
    -- (user 2026-12-04: from 5 m off a ray to the alley's far edge ends on its side wall 10
    -- behind the front -- it ended the old search, and the alley went unfound right before it)
    assert(M.space_probe(0, -200, 152, 98, 500, { nx = 0, ny = -1, d = 500 }, tr) == "gap", "the alley's side")
    WORLD[#WORLD + 1] = { 380, 420, 220, 260, 0, 600, mesh = "Stone_Wall" }   -- (on the way to (500, 300))
    assert(M.space_probe(0, 0, 152, 500, 300, fr, tr) == "block", "a pillar before the front")
    WORLD = street(100)
    local fronts = M.space_job(0, 0, 82, tr).fronts
    assert(#fronts == 2 and math.abs(fronts[1].d - 300) < 15 and fronts[1].ny < -0.99
        and math.abs(fronts[2].d - 400) < 15 and fronts[2].ny > 0.99, "the houses', then across: " .. #fronts)
    WORLD = street(100, "ObjMD_Grass_Wall_Short_B")
    fronts = M.space_job(0, 0, 82, tr).fronts
    assert(#fronts == 1 and fronts[1].ny > 0.99, "hedges are no front")
end)

test("an alley beside the street: found at its corners, its flutter, heard from its mouth", function()
    local T = setup()
    WORLD = street()
    T.M.env.inhouse, T.M.env.lv = false, { id = 40, kind = 0 }
    space_ring(T)
    local s = T.spaces[0]
    assert(s, "a space sent")
    local x, y, half, area, rtM, wet, flMs, flFb, flGain = s[1], s[2], s[4], s[5], s[7], s[12], s[13], s[14], s[15]
    print(string.format("  the alley: mouth (%.0f,%.0f) half %.0f, area %.0f, %.2f s, wet %.2f, flutter %.1f ms keeps %.2f gain %.2f",
        x, y, half, area, rtM, wet, flMs, flFb, flGain))
    assert(math.abs(x) < 30 and math.abs(y - 300) < 30, "the mouth between the corners, not inside the alley")
    assert(math.abs(half - 100) < 25, "2 m wide")
    assert(math.abs(flMs - 2 * 200 / 34.3) < 1.0, "the flutter between its walls 2 m apart")
    assert(flFb > 0.3 and flFb <= 0.85 and flGain > 0, "the flutter keeps a part each round trip")
    assert(wet > 0 and rtM > 0.15, "it rings")
    assert(area > 2 * 100 * 200 and area <= 2 * 100 * 800, "its mouth: its width x the walls' height")
    -- from the side, walking past: still found, the mouth where it is
    local T2 = setup()
    T2.M.env.inhouse, T2.M.env.lv = false, { id = 40, kind = 0 }
    space_ring(T2, -400, 0)
    local s2 = T2.spaces[0]
    assert(s2 and math.abs(s2[1]) < 40 and math.abs(s2[2] - 300) < 40,
        "4 m before it: the mouth at its corners " .. (s2 and string.format("(%.0f,%.0f)", s2[1], s2[2]) or "none"))
end)

test("an alley found walking past it: 10 m ahead and behind, 3 to 6 m off, 1 to 4 m wide", function()
    -- (user 2026-12-04: "you hear them from further off". The fan's fixed angles alone found a
    -- 2 m alley only within 5 m along the street, and not even right before it from 5 m off)
    local misses, n = {}, 0
    for _, y0 in ipairs({ 0, -200, -330 }) do   -- (3 m, 5 m and 6.3 m from the houses' fronts)
        for _, h in ipairs({ 50, 100, 200 }) do
            for xm = -10, 10 do
                local T = setup()
                WORLD = street(h)
                T.M.env.inhouse, T.M.env.lv = false, { id = 40, kind = 0 }
                space_ring(T, xm * 100, y0)
                local s = T.spaces[0]
                n = n + 1
                if not (s and s[12] > 0 and math.abs(s[1]) < 20 and math.abs(s[2] - 300) < 20 and math.abs(s[4] - h) < 15) then
                    misses[#misses + 1] = string.format("%.0f m wide, %.1f m off, %d m along%s", 2 * h / 100,
                        (300 - y0) / 100, xm, s and string.format(" (mouth %.0f,%.0f half %.0f)", s[1], s[2], s[4]) or "")
                end
            end
        end
    end
    assert(#misses == 0, #misses .. " of " .. n .. " missed: " .. table.concat(misses, "; "))
end)

test("no space in a wall, past hedges, at a square, or in a house", function()
    local function found(world, inhouse)
        local T = setup()
        WORLD = world
        T.M.env.inhouse, T.M.env.lv = inhouse or false, { id = 40, kind = 0 }
        space_ring(T)
        local s = T.spaces[0]
        return s ~= nil and s[12] > 0
    end
    assert(not found({ { -3000, 3000, 300, 1500, 0, 600, mesh = "Stone_Wall" }, { -3000, 3000, -420, -400, 0, 600, mesh = "Stone_Wall" } }),
        "a wall without a gap")
    assert(not found(street(100, "ObjMD_Grass_Wall_Short_B")), "a gap between hedges")
    assert(not found(street(600)), "12 m wide: a square, no alley")
    assert(not found(street(), true), "in a house: none")
end)

test("the spaces' slots: kept while found again, let go after a while, a second one beside", function()
    local M = setup().M
    local slots = { { on = false }, { on = false } }
    local a = { x = 0, y = 300 }
    assert(M.space_assign(slots, { a }, 10) and slots[1].on and slots[1].since == 10, "the first takes slot 1")
    assert(not M.space_assign(slots, { { x = 40, y = 310 } }, 10.3) and slots[1].x == 40 and slots[1].since == 10,
        "found again nearby: the same space, updated")
    M.space_assign(slots, { { x = 40, y = 310 }, { x = 2000, y = 300 } }, 10.6)
    assert(slots[2].on and slots[2].x == 2000, "a second one: slot 2")
    M.space_assign(slots, { { x = 40, y = 310 } }, 10.9)
    assert(slots[2].on, "not found once: kept a while")
    M.space_assign(slots, { { x = 40, y = 310 } }, 10.9 + M.SPACE_HOLD + 0.1)
    assert(slots[1].on and not slots[2].on, "not found for longer: let go")
end)

-- ---------------------------------------------------------------- snow, woods, houses
-- (2026-12-22, user: "snow swallows the reverb, and the snow hills would surely change it a
-- lot -- can we model that? And the trees in forests, the surroundings in general?")
local function is(a, b) return math.abs(a - b) < 0.01 end
test("the ground's name: the footsteps', a terrain's own", function()
    local M = setup().M
    for name, want in pairs({
        FootStep_Snow = "snow", FootStep_Rock2 = "rock", FootStep_Stone_Soft = "stone", FootStep_Carpet = "carpet",
        MlsMI_Snow_Grd_Snow_01 = "snow+", MmeMI_Forest_Grd_Rock_D_Forest = "rock+", MlsMI_Desert_Terrain_Sand_A = "sand+",
        MlsMI_Plain_Grd_Grass_02 = "grass+", DefaultPhysicalMaterial = "none", MlsMI_Snow_Cliff_A = "none",
    }) do
        local g, land = M.ground_of(name)
        local got = (g or "none") .. (land and "+" or "")
        assert(got == want, name .. " -> " .. got)
    end
    assert(M.ground_mat(nil) == nil, "none known")
end)

test("a hill of loose ground: snow on its slope, bare rock on its steep side; hard ground is what it is made of", function()
    local M = setup().M
    local function mat(mesh, phys, nz, actor)
        local mc, mn = fname(mesh)
        local ac, an = fname(actor or "StaticMeshActor_1")
        local pc, pn
        if phys then pc, pn = fname(phys) end
        return M.occ_material(mc, mn, ac, an, pc, pn, nz)
    end
    for _, c in ipairs({
        { "KSMapEditorBP_F_Snow_F_Cliff", "FootStep_Snow", 0.8, "snow", "a slope" },
        { "KSMapEditorBP_F_Snow_F_Cliff", "FootStep_Snow", 0.1, "stone", "its steep side" },
        { "ObjMD_Groundcover_Snow_A", "FootStep_Snow", 0.0, "snow", "a snow bank" },
        { "ObjMD_Unknown_A", "FootStep_Sand", 0.7, "sand", "a dune" },
        { "ObjMD_Unknown_A", "FootStep_Wood", 0.0, "wood", "a deck" },
        { "BPI_Pillar_A_S", "FootStep_Wood", 0.0, "wood", "a wooden pillar" },
        { "ObjMD_Unknown_B", "FootStep_Rock", 0.0, "stone", "a boulder" },
        { "MbdMD_T_Snow_M_A_Inn", "FootStep_Wood", 0.0, "house", "a house: its floor says nothing of its walls" },
        { "Co_BPI_Mount_Fence_E", "FootStep_Snow", 0.9, "light", "a fence" },
        { "ObjMD_Unknown_C", "DefaultPhysicalMaterial", 0.9, "wall", "nothing known" },
        { "", "MlsMI_Snow_Grd_Snow_01", 0.2, "snow", "a terrain at any slope", "Landscape_0" },
        { "", "MmeMI_Forest_Grd_Rock_D_Forest", 0.9, "stone", "a rocky one", "Landscape_0" },
    }) do
        local m = mat(c[1], c[2], c[3], c[6])
        assert(m == c[4], c[5] .. " -> " .. m)
    end
end)

test("a bowl of snow hills swallows what the same one of rock rings back", function()
    local T = setup({ phys = true })
    local function bowl(phys)
        local w = room_walls(-600, 600, -600, 600, 500, "Rock_Cliff")   -- 12 x 12 m, 5 m high
        for _, b in ipairs(w) do b.phys = phys end
        WORLD = w
        T.M.echo.floormix = {}
        local r = measure(T, false, false, nil)
        return { rt = r.rtM, wet = r.wet, rc = r.rc, echo = T.echoes[4].gain, side = T.walls[#T.walls][2], mat = T.M.echo.hitmat[5] }
    end
    local rock, snow = bowl(nil), bowl("MlsMI_Snow_Grd_Snow_01")
    print(string.format("  rock %.2f s, critical distance %.1f m, wet %.2f, its echo %.3f; snow %.2f s, %.1f m, %.2f, %.3f",
        rock.rt, rock.rc, rock.wet, rock.echo, snow.rt, snow.rc, snow.wet, snow.echo))
    assert(rock.mat == "stone" and snow.mat == "snow", tostring(rock.mat) .. " / " .. tostring(snow.mat))
    assert(snow.rt < 0.35 * rock.rt and snow.wet < 0.5 * rock.wet and snow.rc > 3 * rock.rc, "hardly any reverb between snow hills")
    assert(snow.echo < 0.3 * rock.echo, "and hardly an echo")
    assert(snow.side < 0.2 * rock.side, "the tail comes from elsewhere")
end)

test("outdoors a ray goes on behind what is thin; the fence answers, the wall behind it closes you in", function()
    local T = setup()
    local M = T.M
    local wall, fence = { -2000, 2000, 900, 920, 0, 600, mesh = "Stone_Wall" }, { -2000, 2000, 300, 304, 0, 300, mesh = "Co_BPI_Mount_Fence_E" }
    WORLD = { fence, wall }
    ring(T)
    assert(M.echo.free[5] == 900 and M.echo.hitmat[5] == "stone", "the wall behind it: " .. M.echo.free[5])
    WORLD = { fence }
    ring(T)
    assert(M.echo.free[5] == M.ECHO_RANGE and M.echo.hitmat[5] == nil, "nothing behind it: open")
    assert(math.abs(T.echoes[4].delay - 600 / 34.3) < 0.01 and T.echoes[4].gain > 0, "it answers by itself, 3 m off")
    -- a hedge 3 m thick: through it in bigger and bigger steps
    WORLD = { { -2000, 2000, 300, 600, 0, 300, mesh = "ObjMD_Grass_Wall_Short_B" }, wall }
    ring(T)
    assert(M.echo.free[5] == 900, "through a hedge: " .. M.echo.free[5])
    -- a thicket: given up, with nothing hard in sight, and no more than THIN_MAX + 1 traces
    WORLD = { wall }
    for i = 1, 12 do table.insert(WORLD, { -2000, 2000, 100 + 60 * i, 110 + 60 * i, 0, 300, mesh = "ObjMD_Bush_A" }) end
    local n = T.traces()
    local r, thin = M.trace_past(M.trace_hit, 0, 10, 152, 0, 4000, 152)
    assert(T.traces() - n == M.THIN_MAX + 1 and r[1] and not r[2], "given up after " .. T.traces() - n)
    assert(thin and thin.mat == "light" and thin.d == 150, "its first bush")
    -- in a house they stay
    WORLD = { { -2000, 2000, 300, 304, 0, 300, mesh = "ObpMD_Curtain_Plain_A" }, wall }
    M.env.inhouse, M.env.lv = true, { id = 40, kind = 0 }
    ring(T)
    assert(M.echo.free[5] == 300 and M.echo.hitmat[5] == "cloth", "a curtain in a room")
end)

test("a hill the high ring passes over is low, a taller one's height stays open", function()
    local T = setup()
    local M = T.M
    WORLD = { { -2000, 2000, 500, 900, 0, 200, mesh = "KSMapEditorBP_F_Snow_F_Cliff" } }
    M.env.inhouse, M.env.lv = false, { id = 40, kind = 1 }
    for _ = 1, 8 do ring(T) end
    assert(M.echo.free[5] == 500 and M.echo.shapetop[5] == M.ECHO_LOW_TOP, "2 m high: " .. tostring(M.echo.shapetop[5]))
    WORLD[1][6] = 900
    for _ = 1, 8 do ring(T) end
    assert(M.echo.free[5] == 500 and not M.echo.shapetop[5], "9 m high: not known")
end)

-- the game's memory as the readers of the houses and trees look into it, by hand (offsets
-- from the object dump, UE 4.18): W.mesh(name, its box's middle, half its size), W.comp(mesh,
-- the level it is in, { x, y, z, yaw, sx, sy, sz, parent, hidden, unseen, ahidden })
local function memory()
    local W, top = { mem = {}, names = {} }, 0x40000000
    local mem = W.mem
    function W.new() top = top + 0x10000; return top end
    function W.put(a, ...) for i, v in ipairs({ ... }) do mem[a + 4 * (i - 1)] = v end end
    function W.mesh(name, ...)
        local a = W.new()
        W.names[a + 0x18] = name
        W.put(a + 0x100, ...)
        return a
    end
    function W.comp(mesh, level, o)
        local a, actor, lv, world = W.new(), W.new(), W.new(), W.new()
        mem[a + 0x6C8], mem[a + 0x20], mem[actor + 0x20], mem[lv + 0x20] = mesh, actor, lv, world
        W.names[world + 0x18] = level
        mem[a + 0x1BC], mem[actor + 0x84] = (o.unseen and 0 or 0x10) | (o.hidden and 0x20 or 0), o.ahidden and 1 or 0
        W.put(a + 0x15C, o.x or 0, o.y or 0, o.z or 0)
        W.put(a + 0x168, 0, o.yaw or 0, 0)
        W.put(a + 0x174, o.sx or 1, o.sy or 1, o.sz or 1)
        mem[a + 0x100] = o.parent or 0
        return a
    end
    function W.objs(...)
        local t = {}
        for i, a in ipairs({ ... }) do t[i] = { GetAddress = function() return a end } end
        return t
    end
    return W
end

test("the houses, from the game's memory: place, turn and size; not the hidden, the parts, a battle's", function()
    local W = memory()
    local L = "T_Forest_S"
    local inn = W.mesh("MbdMD_T_Forest_S_Inn", 0, -50, 300, 400, 250, 300)   -- 8 x 5 x 6 m
    local root = W.comp(0, L, { x = 1000, y = 2000, z = 100, yaw = 90, sx = 2 })
    local actors = W.objs(W.comp(inn, L, { x = 100, y = 200, z = 50 }), W.comp(inn, L, { x = 100, parent = root }),
        W.comp(inn, L, { hidden = true }), W.comp(inn, L, { unseen = true }), W.comp(inn, L, { ahidden = true }),
        W.comp(inn, "B_Forest_1_1", {}), W.comp(0, L, {}),
        W.comp(W.mesh("MbdMD_Forest_add_Window_1F", 0, 0, 100, 400, 250, 300), L, {}),
        W.comp(W.mesh("MbdMD_T_Forest_S_Shed", 0, 0, 100, 100, 60, 100), L, {}),
        W.comp(W.mesh("ObjMD_Rock_A", 0, 0, 100, 400, 250, 300), L, {}))
    local T = setup({ mem = W.mem, names = W.names, actors = { StaticMeshComponent = actors } })
    local M = T.M
    local list = M.houses_read()
    assert(#list == 2, #list .. " houses")
    local a, b = list[1], list[2]
    assert(is(a.x, 100) and is(a.y, 150) and is(a.z0, 50) and is(a.z1, 650) and is(a.ux, 1) and is(a.hx, 400) and is(a.hy, 250),
        string.format("the first: (%.0f,%.0f) %.0f..%.0f", a.x, a.y, a.z0, a.z1))
    -- (the second: at (100, 0) of a place turned by 90 degrees and twice as wide, its middle 50 to its left)
    assert(is(b.x, 1050) and is(b.y, 2200) and is(b.z0, 100) and is(b.ux, 0) and is(b.uy, 1) and is(b.hx, 800) and is(b.hy, 250),
        string.format("the second: (%.0f,%.0f) half %.0f x %.0f", b.x, b.y, b.hx, b.hy))
    assert(M.houses_read() == list and T.searches.StaticMeshComponent == 1, "kept")
    M.fa_cache = {}   -- (the map may have changed)
    assert(M.houses_read() ~= list and T.searches.StaticMeshComponent == 2, "read again")
    -- a level that shows none yet: three looks, 20 s apart
    T.opts.actors = nil
    M.fa_cache = {}
    for t = 100, 300, 5 do T.set_clock(t); M.houses_read() end
    assert(T.searches.StaticMeshComponent == 5, "looked " .. T.searches.StaticMeshComponent - 2 .. " times")
end)

-- houses in the level's list, as M.houses_read keeps it: { x, y, half its size along x, along y, height [, name] }
local function houses(T, ...)
    local list = {}
    for _, h in ipairs({ ... }) do
        local mc, mn = fname(h[6] or "MbdMD_T_House")
        list[#list + 1] = { x = h[1], y = h[2], z0 = 0, z1 = h[5], ux = 1, uy = 0, hx = h[3], hy = h[4], mc = mc, mn = mn }
    end
    T.M.fa_cache.houses, T.M.houses.src = { key = "Area", t = 0, hs = {}, list = list, tries = 3 }, nil
end

test("a house no ray meets: its wall answers and closes you in, up to its eaves", function()
    local T = setup()
    local M = T.M
    WORLD = {}
    houses(T, { 0, 830, 2000, 360, 800 })   -- on the right, its front 5 m off (its roof hangs over by 30), 8 m up to the ridge
    M.env.inhouse, M.env.lv = false, { id = 40, kind = 0 }
    for _ = 1, 8 do ring(T) end
    local E = M.echo
    assert(is(E.free[5], 500) and E.hitmat[5] == "house", "its front: " .. E.free[5] .. " " .. tostring(E.hitmat[5]))
    assert(math.abs(T.echoes[4].delay - 1000 / 34.3) < 0.01 and T.echoes[4].gain > 0, "its echo")
    assert(is(E.shapetop[5], 800 * M.HOUSE_EAVES), "its walls up to the eaves: " .. tostring(E.shapetop[5]))
    assert(E.free[13] == M.ECHO_RANGE, "nothing on the left")
    -- what stands before it, and what is a part of it
    WORLD = { { -200, 200, 300, 320, 0, 600, mesh = "Stone_Wall" } }
    ring(T)
    assert(E.free[5] == 300 and E.hitmat[5] == "stone", "a wall before it")
    WORLD = { { -200, 200, 560, 570, 0, 600, mesh = "MrmMD_Anim_Door_A" } }
    ring(T)
    assert(E.free[5] == 560 and E.hitmat[5] == "wood", "its door, 60 behind the drawn front")
    WORLD = { { -200, 200, 800, 820, 0, 600, mesh = "Stone_Wall" } }
    ring(T)
    assert(is(E.free[5], 500), "what lies deep inside it doesn't count")
    -- under its eaves: where the invisible volume along its wall stops you
    houses(T, { 0, 200, 2000, 330, 800 })   -- (from 1 m to your left to 5 m to your right)
    WORLD = { { -2000, 2000, 120, 480, 0, 600, unseen = true } }
    ring(T)
    assert(E.free[5] == 120 and E.hitmat[5] == "house", "under the eaves its wall 1.2 m off: " .. E.free[5])
    WORLD = {}
    ring(T)
    assert(E.free[5] == M.ECHO_RANGE, "no volume: a gateway, open")
    -- in a house of its own the town outside is none
    M.env.inhouse = true
    ring(T)
    assert(#M.houses.near == 0 and E.free[5] == M.ECHO_RANGE, "inside")
end)

test("a house's box: turned, its corner grazed, a ray over its roof", function()
    local M = setup().M
    local c, s = math.cos(math.rad(30)), math.sin(math.rad(30))
    local h = { x = 1000, y = 0, z0 = 0, z1 = 800, ux = c, uy = s, hx = 430, hy = 230, mc = 1, mn = 0 }
    local t0, t1, nx, ny = M.house_cross(h, 0, 0, 1, 0)
    -- (its near face is the long one, turned by 30 degrees: 200 / sin 30 before its middle)
    assert(is(t0, 600) and is(t1, 1400) and is(nx, -s) and is(ny, c), string.format("%.0f..%.0f (%.2f,%.2f)", t0, t1, nx, ny))
    assert(M.house_cross(h, 0, 0, -1, 0) == nil and M.house_cross(h, 0, 900, 1, 0) == nil, "behind you, beside you")
    M.houses.near = { h }
    local open = { true, false, 4000, n = 3 }
    local r = M.house_wall(open, 0, 0, 152, 4000, 0, 152)
    assert(r and is(r[3], 600) and r[4] == 1, "met")
    assert(M.house_wall(open, 0, 0, 650, 4000, 0, 650) == nil, "over its eaves")
    assert(M.house_wall(open, 0, 0, 152, 300, 0, -600) == nil, "a ray down")
    local y = nil
    for off = 300, 420 do   -- (the first height the ray passes its corner at)
        if not M.house_wall(open, 0, off, 152, 4000, off, 152) then y = off; break end
    end
    local a, b = M.house_cross(h, 0, y or 0, 1, 0)
    assert(y and a and b - a < M.HOUSE_GRAZE, "a corner only grazed is none")
end)

test("an alley between two houses that are only drawn is found", function()
    local T = setup()
    T.M.env.inhouse, T.M.env.lv = false, { id = 40, kind = 0 }
    WORLD = { { -100, 100, 1500, 1520, 0, 600, mesh = "Stone_Wall" }, { -3000, 3000, -420, -400, 0, 600, mesh = "Stone_Wall" } }
    space_ring(T)
    assert(not (T.spaces[0] and T.spaces[0][12] > 0), "without them: nothing beside you")
    houses(T, { -1520, 900, 1450, 630, 800 }, { 1520, 900, 1450, 630, 800 })
    space_ring(T)
    local s = T.spaces[0]
    assert(s and s[12] > 0 and math.abs(s[1]) < 30 and math.abs(s[2] - 300) < 30 and math.abs(s[4] - 100) < 25,
        s and string.format("its mouth (%.0f,%.0f), half %.0f", s[1], s[2], s[4]) or "none")
end)

test("a house between muffles; at it, past its corner none does", function()
    local T = setup()
    local M = T.M
    WORLD = {}
    houses(T, { 600, 0, 230, 330, 800 })   -- its walls 4 to 8 m ahead of you, 3 m to each side
    ring(T)
    local function round(x, y, sx, sy)
        local n, mat, _, way = M.occ_trace(sx or 0, sy or 0, 82, { x = x, y = y, z = 82 })
        return way, n, mat
    end
    local way = round(1200, 0)
    -- (round its corner at (400, 300), along its side, to (800, 300) and on)
    assert(near(way, 2 * math.sqrt(400 ^ 2 + 300 ^ 2) + 400 - 1200), "behind it: " .. way)
    assert(M.occ_deep(way) == 1, "in full")
    assert(round(350, 0) == 0 and round(410, 0) == 0 and round(600, 0) == 0, "before it, at its door, inside")
    assert(round(1200, 1000) == 0, "past its corner")
    -- step by step behind it: always a little more, never a jump
    local last, most = 0, 0
    for y = 320, 0, -10 do
        local k = M.occ_deep((round(1200, y, 0, y)))
        assert(k >= last, "deeper: " .. y)
        last, most = k, math.max(most, k - last)
    end
    assert(last == 1 and most < 0.25, "at most at once: " .. most)
    -- a hedge before it doesn't count for more; a shed is too low to count
    WORLD = { { 200, 220, -500, 500, 0, 400, mesh = "ObjMD_Grass_Wall_Short_B" } }
    local n, mat
    way, n, mat = round(1200, 0)
    local g = M.occ_sound(n, mat, false, way, nil, 1200, "building")
    assert(n == 1 and mat == "light" and g == 0.6, "a hedge before it: " .. n .. " " .. tostring(mat) .. " " .. g)
    WORLD = {}
    houses(T, { 600, 0, 230, 330, 300 })
    ring(T)
    assert(round(1200, 0) == 0, "a low one")
end)

test("at a house's door, under its eaves: its wall is behind you, not before you", function()
    local T = setup()
    local M = T.M
    WORLD = {}
    houses(T, { 600, 0, 230, 330, 800 })   -- its walls 4 to 8 m ahead, 3 m to each side
    ring(T)
    local function way(x, y, ox, oy, cat) return (M.houses_round(x, y, 82, { x = ox, y = oy, z = 82, cat = cat })) end
    -- you 20 deep in its box: what is behind it is hidden nearly as from before it, what is
    -- before it or beside you never
    assert(way(390, 0, 1200, 0) == 200, "before its wall: " .. way(390, 0, 1200, 0))   -- (half of its 4 m)
    assert(near(way(420, 0, 1200, 0), 200 * (1 - 20 / M.HOUSE_PORCH) ^ 2), "under its eaves: " .. way(420, 0, 1200, 0))
    assert(way(420, 0, -500, 0) == 0 and way(420, 0, 100, 900) == 0 and way(420, 0, 390, 200) == 0, "what is before it")
    assert(way(600, 0, 1200, 0) == 0 and way(600, 0, -500, 0) == 0, "in its yard")
    local last, most = 1, 0
    for x = 380, 560, 10 do
        local k = M.occ_deep(way(x, 0, 1200, 0))
        assert(k <= last, "less the deeper you go in: " .. x)
        last, most = k, math.max(most, last - k)
    end
    assert(last == 0 and most < 0.25, "never at once: " .. most)
    -- its door lies in its box, or right on the side of it: clear from before it, from behind
    -- the house hidden; a person inside the box, at a counter, never
    for _, x in ipairs({ 390, 399.5, 400, 400.5, 410 }) do
        assert(way(0, 0, x, 0, "building") == 0 and way(200, 600, x, 0, "building") == 0, "the door from before: " .. x)
        assert(M.occ_deep(way(1200, 0, x, 0, "building")) > 0.9, "the door from behind: " .. x)
    end
    assert(way(1200, 0, 410, 0, "npc") == 0 and way(1200, 0, 600, 0, "building") == 0, "a person; a door deep inside")
    assert(M.occ_deep(way(500, 700, 410, 0, "building")) < 0.6, "from beside the house: a little")
end)

test("the way round a house: which corners, a neighbour in the way, over its roof", function()
    local T = setup()
    local M = T.M
    WORLD = {}
    local function way(x, y, ox, oy) return M.houses_round(x, y, 82, { x = ox, y = oy, z = 82 }) end
    houses(T, { 600, 0, 230, 330, 2000 })   -- 4 to 8 m ahead, 3 m to each side, a tower
    ring(T)
    local w, by = way(0, 200, 1200, 200)
    assert(#by == 1 and by[1][2] == 4 and by[1][3] == 1, "by its two corners on the right: " .. by[1][2] .. " " .. by[1][3])
    w, by = way(0, 0, 700, 450)
    assert(by[1][2] == 4 and by[1][3] == 4 and near(w, 500 + math.sqrt(300 ^ 2 + 150 ^ 2) - math.sqrt(700 ^ 2 + 450 ^ 2)), "round the one corner: " .. w)
    -- another house against it on the right: round the left side; one on each side: over the roof
    houses(T, { 600, 0, 230, 330, 2000 }, { 600, 660, 230, 330, 2000 })
    ring(T)
    w, by = way(0, 200, 1200, 200)
    local len, i, j = M.house_round(M.houses.near[1], 0, 200, 1200, 200)
    assert(i == 3 and j == 2 and near(len, 2 * math.sqrt(400 ^ 2 + 500 ^ 2) + 400), "round the left side: " .. len)
    assert(by[1][2] == 3 and by[1][3] == 2 and near(w, 200), "half of what is cut at the most: " .. w)
    -- (so a way that only just cuts the shut corner off is hardly longer)
    assert(way(0, 200, 500, 310) < 40, "the shut corner cut off: " .. way(0, 200, 500, 310))
    houses(T, { 600, 0, 430, 330, 400 }, { 600, 660, 430, 330, 400 }, { 600, -660, 430, 330, 400 })   -- low, 8 m deep
    ring(T)
    w, by = way(0, 0, 1200, 0)
    local up = 400 * M.HOUSE_EAVES - 82 - M.ECHO_HEAD
    assert(#by == 0 and near(w, 2 * math.sqrt(200 ^ 2 + up ^ 2) + 800 - 1200), "a row of houses: over the roof " .. w)
    -- two houses one behind the other: both ways
    houses(T, { 600, 0, 230, 330, 2000 }, { 1600, 0, 230, 330, 2000 })
    ring(T)
    w, by = way(0, 200, 2200, 200)
    local w1 = way(0, 200, 1200, 200)
    assert(#by == 2 and w > w1, "two of them: " .. w)
end)

test("a far door between two houses stays where it is while you walk past the gap", function()
    -- (2026-12-22, Nordkamp: the tavern's door, 18 m off, clear on 40 units of the way only)
    local T = setup()
    local M = T.M
    WORLD = {}
    houses(T, { 700, 860, 330, 830, 900 }, { 700, -790, 330, 760, 900 })   -- a gap of a metre between them, 7 m off
    ring(T)
    local o = { x = 1800, y = 0, z = 82 }
    local seen, last, most = 0, nil, 0
    for y = -300, 300, 10 do
        local w, mat, _, way = M.occ_trace(0, y, 82, o)
        local g, fc = M.occ_sound(w, mat, nil, way, nil, 1800, "building")
        if way == 0 then seen = seen + 1 end
        local db = 20 * math.log(g, 10) + 3 * math.log(fc / 21000, 2)   -- (a bit for every octave cut)
        if last then most = math.max(most, math.abs(db - last)) end
        last = db
    end
    assert(seen > 2 and seen < 20, "in sight on a part of the way only: " .. seen)
    assert(most < 2.5, "no jump: " .. most)
end)

test("the way round a house: by its corner, not through it", function()
    local T = setup()
    local M = T.M
    WORLD = {}
    houses(T, { 650, 0, 180, 330, 800 })   -- its walls 5 to 8 m ahead, 3 m to each side
    ring(T)
    local o = { x = 1150, y = 0, z = 82 }
    assert(M.house_between(0, 0, 82, o) and not M.house_between(0, 900, 82, o), "through it no, from beside it yes")
    local n = T.traces()
    local way = M.portal_find(0, 0, 82, o)
    assert(way and math.abs(way.y) > 300, "round its side: " .. (way and string.format("(%.0f,%.0f)", way.x, way.y) or "none"))
    assert(not M.house_between(way.x, way.y, 82, o) and way.extra > 0, "free from there")
    assert(T.traces() - n <= 2, "the short ways into it cost no ray: " .. T.traces() - n)
    -- round one corner: that corner, and it stays while you walk
    local q = { x = 700, y = 400, z = 82 }
    local _, _, _, longer, by = M.occ_trace(0, 0, 82, q)
    assert(longer > 0 and #by == 1 and by[1][2] == by[1][3], "round one corner")
    way = M.portal_find(0, 0, 82, q, nil, by)
    assert(way and is(way.x, 500 - M.HOUSE_TURN) and is(way.y, 300 + M.HOUSE_TURN), "there: " .. way.x .. "," .. way.y)
    ring(T, 30, 20)
    _, _, _, longer, by = M.occ_trace(30, 20, 82, q)
    local on = M.portal_find(30, 20, 82, q, way, by)
    assert(on and is(on.x, way.x) and is(on.y, way.y), "the same a step on")
    -- twice as wide, and walled in on both sides: no way round
    houses(T, { 650, 0, 180, 3000, 800 })
    ring(T)
    assert(M.portal_find(0, 0, 82, o) == nil, "none")
end)

test("the kinds of trees", function()
    local M = setup().M
    for name, want in pairs({
        ObjMD_Tree_Forest_A = "bare", ObjMD_Tree_Forest_A_HiWind = "bare", ObjMD_Tree_D = "bare", ObjMD_Tree_D_HiWind = "bare",
        ObjMD_Tree_Forest_A_Snow_B = "laden", ObjMD_Tree_Snow_A = "snowy", ObjMD_Tree_H_HiWind = "leafy", ObjMD_Tree_A_04 = "leafy",
        ObjMD_Grass_A = "none", ObjMD_Woodstump_A = "none", ObjMD_Flower_C = "none",
    }) do
        local k = M.tree_kind(name) or "none"
        assert(k == want, name .. " -> " .. k)
    end
end)

test("the trees, from the game's memory: where each stands, how tall and wide", function()
    local W = memory()
    local L = "F_Forest_1_1"
    local function foliage(name, o, level, ...)
        local a = W.comp(W.mesh(name, 0, 0, 745, 345, 300, 745), level or L, o)
        local rows, data = { ... }, W.new()
        W.mem[a + 0x720], W.mem[a + 0x728] = data, #rows
        for i, r in ipairs(rows) do   -- (a matrix: its axes x the size, then the place)
            local m = data + 0x50 * (i - 1)
            W.put(m, r[4], 0, 0); W.put(m + 0x20, 0, 0, r[4]); W.put(m + 0x30, r[1], r[2], r[3])
        end
        return a
    end
    local T = setup({ mem = W.mem, names = W.names })
    T.opts.foliage = W.objs(
        foliage("ObjMD_Tree_Forest_A", { x = 1000, yaw = 90 }, nil, { 100, 200, 0, 1 }, { 500, 0, 10, 0.5 }, { 0, 0, 0, 0.1 }),
        foliage("ObjMD_Tree_Forest_A", {}, "B_Forest_1_1", { 0, 0, 0, 1 }), foliage("ObjMD_Grass_A", {}, nil, { 0, 0, 0, 1 }))
    local list = T.M.trees_read()
    assert(#list == 2, #list .. " trees")
    local a, b = list[1], list[2]
    assert(is(a.x, 800) and is(a.y, 100) and is(a.z, 0) and is(a.top, 1490) and is(a.w, 690) and a.kind == "bare",
        string.format("the first: (%.0f,%.0f) %.0f..%.0f, %.0f wide", a.x, a.y, a.z, a.top, a.w))
    assert(is(b.x, 1000) and is(b.y, 500) and is(b.top, 755) and is(b.w, 345), "the second, half as big")
    assert(T.M.trees_read() == list, "kept")
    T.opts.foliage = {}
    assert(#T.M.trees_read() == 0, "searched again: none")
end)

-- a wood: a tree every `step` along and across within 50 m (none within 2 m of you), a clearing up to `clear`
local function wood(step, kind, w, clear)
    local list = {}
    for x = -5000, 5000, step do
        for y = -5000, 5000, step do
            local d = math.sqrt(x * x + y * y)
            if d <= 5000 and d > (clear or 200) then list[#list + 1] = { x = x, y = y, z = 0, top = 1500, w = w, kind = kind } end
        end
    end
    return list
end

test("a wood: how loud and how long it rings by how dense it stands; one tree makes none", function()
    local M = setup().M
    local thin = M.wood_at(wood(1500, "bare", 300), 0, 0, 152)
    local mid = M.wood_at(wood(800, "bare", 300), 0, 0, 152)
    local dense = M.wood_at(wood(300, "bare", 600), 0, 0, 152)
    print(string.format("  a tree every 15 m: critical distance %.0f m; every 8 m: %.0f m, %.1f s; every 3 m: %.0f m",
        thin and thin.rc or -1, mid.rc, mid.rt[2], dense.rc))
    assert(thin.rc > mid.rc and mid.rc > dense.rc and dense.rc == M.WOOD_NEAR, "denser: louder, never nearer than WOOD_NEAR")
    assert(is(mid.rt[2], 1.5) and is(M.wood_at(wood(800, "snowy", 300), 0, 0, 152).rt[2], 0.9), "by the kind of its trees")
    -- (their density x their width: a tree every 8 m, 3 m wide, block 4.7 % of the way per
    -- metre; this wood ends 50 m off, where a sixth of the weight is still to come)
    local b = 1 / mid.l + M.WOOD_FEW
    assert(b > 0.8 * 0.047 and b < 0.047, "a free way of " .. mid.l .. " m")
    local none, near2 = M.wood_at({ { x = 500, y = 0, z = 0, top = 1500, w = 690, kind = "bare" } }, 0, 0, 152)
    assert(none == nil and #near2 == 1, "one tree 5 m off: no wood, but near you")
    assert(M.wood_at(wood(800, "bare", 300), 0, 0, 3000) == nil, "all far below you")
end)

test("in a wood: its own reverb from all round, a near tree's echo; not in a house", function()
    local T = setup({ phys = true })
    local M = T.M
    WORLD = {}
    M.trees_read = function() return T.trees or {} end
    local open = measure(T, false, false, "soil")
    assert(open.wood == 0 and open.rtM < 0.3, "an open field")
    local base0 = T.walls[#T.walls].base
    T.trees = wood(800, "bare", 300, 1000)
    T.trees[#T.trees + 1] = { x = 0, y = 430, z = 0, top = 1500, w = 300, kind = "bare" }   -- (one 4.3 m to your right)
    local w = measure(T, false, false, "soil")
    print(string.format("  open field %.2f s, wet %.2f; in the wood %.2f s, critical distance %.1f m, wet %.2f, %.0f%% of it the trees'",
        open.rtM, open.wet, w.rtM, w.rc, w.wet, 100 * w.wood))
    assert(w.wood > 0.8 and w.rtM > 1.1 and w.rtM < 1.6, "it rings as woods do")
    assert(w.wet > open.wet and w.wet < 0.5, "but quietly")
    assert(math.abs(T.echoes[4].delay - 2 * 400 / 34.3) < 0.01 and T.echoes[4].gain > 0, "the near one answers: " .. T.echoes[4].delay)
    assert(T.echoes[12].gain < T.echoes[4].gain, "the wood's edge on the left: weaker")
    assert(T.walls[#T.walls].base > base0 + 0.2, "from all round you")
    -- a wall between you and it
    WORLD = { { -200, 200, 300, 320, 0, 600, mesh = "Stone_Wall" } }
    ring(T)
    assert(math.abs(T.echoes[4].delay - 600 / 34.3) < 0.01, "the wall before it answers instead")
    WORLD = room_walls(-200, 200, -250, 250, 300, "Wood_Wall")
    local hut = measure(T, true, false, "wood")
    assert(hut.wood == nil and M.echo.wood == nil and T.walls[#T.walls].base == base0, "in a hut in the wood: only the hut")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
