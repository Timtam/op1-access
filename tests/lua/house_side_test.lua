-- Unit test of which side of a house's door is the inside (main.lua: M.house_box,
-- M.house_plane, M.house_door_for). The user (2026-12-21, Stillschnee): "ich komme nicht ins
-- Haus" -- the walk to Susanna's house, the story's next goal, ended at an invisible wall by
-- her door. The room box was made of the door's Actor_Room, which is what you see from
-- OUTSIDE (the facade, the door, snow and fog effects out in the street); its mean turned the
-- doorway's inner side to the street, so the goal inside counted as outside and the router
-- went for it through the wall. The game's own rule (its IsHouseIn): inside is the
-- BorderBox's forward side; the room is Actor_Def. Susanna's door as the level has it
-- (T_Snow_S, scripts/level-dump.py).
-- And the walk into a house before the route to whoever is in it (NV.walk_in_first; the user,
-- 2026-12-21, Goldstade: "check the old man's position" -- he stands in the side wing of an
-- L-shaped house, and from its door the route went outside and in through the wing's wall).
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\house_side_test.lua scripts\Mods\OP1Access\Scripts\main.lua [temp dir]

local main_path = assert(arg[1], "usage: house_side_test.lua <main.lua>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()

local function cut(a_pat, b_pat)
    local a = assert(source:find(a_pat, 1, true), "main.lua changed: no '" .. a_pat .. "'")
    local b = assert(source:find(b_pat, a, true), "main.lua changed: no '" .. b_pat .. "'")
    return source:sub(a, b - 1)
end

local mem, locs, logged, dead = {}, {}, {}, {}
local doors = {}
local entered = {}
local M = { house_cache = {}, plane_cache = {}, house_cache_src = nil }
M.find_all = function(cls)
    assert(cls == "HouseEnterTriggerBP_C", cls)
    return doors
end
M.house_is_zone = function() return false end
M.house_entered = function(a) return entered[a] == true end
M.house_has_door = function() return true end
M.obj_live = function(a) return not dead[a] end
-- (the walker around NV.walk_in_first: what it says and the path it walks)
local NV, said, walked = {}, {}, nil
local clock = 1000
local env = {
    M = M, NV = NV, math = math, string = string, table = table, ipairs = ipairs, pairs = pairs,
    type = type, tostring = tostring, pcall = pcall,
    os = { clock = function() return clock end },
    log = function(s) logged[#logged + 1] = s end,
    speak = function(s) said[#said + 1] = s end,
    tr = function(s) return s end,
    nav_walk_begin_path = function(pts, label) walked = { pts = pts, label = label } end,
    read_actor_pos = function(o) return o.x, o.y, o.z end,
    class_name_of = function(o) return o.cls end,
    shim = {
        Peek = function(a, kind) assert(kind == "ptr", kind); return mem[a] end,
        ActorLoc = function(p) local l = locs[p]; if l then return l[1], l[2], l[3] end end,
    },
}
for _, c in ipairs({ cut("M.HOUSE_BOX_SKIP = {", "-- The doorway plane of a door (its BorderBox)"),
                     cut("M.DOOR_OBJ = 0x450", "-- HouseEnterTriggerBP_C.IsHouseEnter (bool"),
                     cut("M.house_door_for = function(", "-- A target's identity for the"),
                     cut("NV.walk_in_first = function(", "-- WALKING ON AFTER A BATTLE") }) do
    assert(load(c, "=main.lua", "t", env))()
end

local failed, passed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

-- a TArray of actors, as UE4SS hands it out
local function list(items)
    return { ForEach = function(_, fn)
        for i, it in ipairs(items) do fn(i, { get = function() return it end }) end
    end }
end
-- an actor at (x, y, z) in the world; rel: its root hangs on a parent component (a room's
-- shell), and shim.ActorLoc reads that relative place, as in the game
local next_addr = 0x100000
local function actor(cls, x, y, z, rel)
    next_addr = next_addr + 0x1000
    local o = { cls = cls, addr = next_addr, wx = x, wy = y, wz = z }
    o.GetAddress = function() return o.addr end
    o.K2_GetActorLocation = function()
        assert(not dead[o.addr], "a dead actor asked for its place")
        return { X = o.wx, Y = o.wy, Z = o.wz }
    end
    local rc = o.addr + 0x800
    mem[o.addr + 0x160] = rc
    if rel then
        mem[rc + 0x100] = 0x777000
        o.x, o.y, o.z = rel[1], rel[2], rel[3]
    else
        mem[rc + 0x100] = 0
        o.x, o.y, o.z = x, y, z
    end
    return o
end
-- a door trigger: its BorderBox 10.25 along its forward (the blueprint's), the door's mesh
local function door(spec)
    local yaw = math.rad(spec.yaw or 0)
    local fx, fy = math.cos(yaw), math.sin(yaw)
    local bx, by = spec.x + 10.25 * fx, spec.y + 10.25 * fy
    local o = { x = spec.x, y = spec.y, z = spec.z, addr = spec.addr }
    o.GetAddress = function() return spec.addr end
    o.IsValid = function() return true end
    o.GetFName = function() return { ToString = function() return spec.name or "door" end } end
    o.BorderBox = {
        K2_GetComponentLocation = function() return { X = bx, Y = by, Z = spec.z } end,
        GetScaledBoxExtent = function() return { X = 3, Y = 70, Z = 40 } end,
        GetForwardVector = function()
            if spec.nofwd then error("unreadable") end
            return { X = fx, Y = fy, Z = 0 }
        end,
        GetRightVector = function()
            if spec.nofwd then error("unreadable") end
            return { X = -fy, Y = fx, Z = 0 }
        end,
    }
    if spec.def then o.Actor_Def = list(spec.def); o.Actor_Def_items = spec.def end
    if spec.room then o.Actor_Room = list(spec.room) end
    if spec.mesh then
        mem[spec.addr + 0x450] = spec.addr + 0x10000
        locs[spec.addr + 0x10000] = spec.mesh
    end
    return o
end
local function fresh(list_)
    doors = list_
    M.house_cache, M.plane_cache, M.house_cache_src = {}, {}, nil
    logged = {}
end

-- Susanna's house (T_Snow_S): the trigger at (1185,-700,640), yaw 0; its door's mesh at
-- (1195,-700,600). Actor_Room: the facade, the door, snow and fog in the street, the height
-- fog (and more snow, farther than 2000). Actor_Def: the room's walls, floors, furniture, the
-- doormat inside -- all hanging on the room's shell Co_R_Snow_Susanna (at (1195,-900,550),
-- half scale: their relative places are what shim.ActorLoc reads) -- and its height fog at
-- the world's origin.
local function susanna()
    return door({ addr = 0x1000, name = "HouseEnterTriggerBP_Susanna", x = 1185, y = -700, z = 640,
        mesh = { 1195, -700, 600 },
        room = { actor("Emitter", 200, -200, 1700), actor("Emitter", 3200, -2450, 1100),
                 actor("Emitter", -400, -2600, 1500), actor("Emitter", 8900, -3350, 350),
                 actor("StaticMeshActor", 1295, -700, 600), actor("StaticMeshActor", 1195, -700, 600),
                 actor("BP_FogSheet_C", 906, -150, 588), actor("ExponentialHeightFog", 0, 0, -500),
                 actor("Emitter", -400, 1700, 1500) },
        def = { actor("BPI_R_Com_Wall_A_B_C", 1345, -700, 600, { 300, 400, 100 }),
                actor("StaticMeshActor", 1395, -700, 600, { 400, 400, 100 }),
                actor("StaticMeshActor", 1202, -700, 600, { 15, 400, 100 }),
                actor("StaticMeshActor", 1345, -1000, 600, { 300, -200, 100 }),
                actor("StaticMeshActor", 1345, -475, 600, { 300, 850, 100 }),
                actor("StaticMeshActor", 1100, -260, 600, { -190, 1280, 100 }),
                actor("StaticMeshActor", 1102, -1140, 600, { -186, -480, 100 }),
                actor("StaticMeshActor", 1538, -328, 606, { 686, 1144, 112 }),
                actor("StaticMeshActor", 1590, -265, 600, { 790, 1270, 100 }),
                actor("ExponentialHeightFog", 0, 0, 0) } })
end

test("Susanna's room box: Actor_Def's parts, not the facade, no height fog", function()
    local d = susanna()
    fresh({ d })
    local b = M.house_box(d, d.addr, d.x, d.y)
    assert(b and b.src == "def", "from " .. tostring(b and b.src))
    assert(b.n == 9, "parts " .. tostring(b.n))
    assert(b.minx == 1100 and b.maxx == 1590 and b.miny == -1140 and b.maxy == -260,
        string.format("x%.0f..%.0f y%.0f..%.0f", b.minx, b.maxx, b.miny, b.maxy))
    assert(b.mx > 1185, "the room's middle lies behind the door")
end)

test("her room's parts hang on its shell: their places in the world, not the relative ones", function()
    local d = susanna()
    fresh({ d })
    local b = M.house_box(d, d.addr, d.x, d.y)
    assert(b and b.minz == 600 and b.maxz == 606, string.format("z%.0f..%.0f (relative: 100..112)", b.minz, b.maxz))
    -- a part that is gone: left out, never asked
    local e = susanna()
    dead[e.Actor_Def_items[1].addr] = true
    fresh({ e })
    b = M.house_box(e, e.addr, e.x, e.y)
    assert(b and b.n == 8, "parts " .. tostring(b and b.n))
end)

test("in a fade no room's parts are asked for: no box yet, and none kept", function()
    local d = susanna()
    fresh({ d })
    M.fade_now = true
    local ok, b = pcall(M.house_box, d, d.addr, d.x, d.y)
    M.fade_now = nil
    assert(ok and b == false and M.house_cache[d.addr] == nil, "a box in the fade: " .. tostring(b))
    b = M.house_box(d, d.addr, d.x, d.y)
    assert(b and b.src == "def" and b.n == 9, "after it: " .. tostring(b and b.n))
end)

test("Susanna's doorway: the inside is the BorderBox's forward side (the game's rule)", function()
    local d = susanna()
    fresh({ d })
    local pl = M.house_plane(d, d.addr, d.x, d.y)
    assert(pl and pl.sure and pl.side == "game", "side " .. tostring(pl and pl.side))
    assert(math.abs(pl.nx - 1) < 1e-6 and math.abs(pl.ny) < 1e-6,
        string.format("n(%.2f,%.2f): into the street", pl.nx, pl.ny))
    assert(math.abs(pl.cx - 1195) < 0.5, "on the door's mesh: " .. pl.cx)
    assert((1300 - pl.cx) * pl.nx > 0, "the goal behind the door is inside")
    assert((1125 - pl.cx) * pl.nx < 0, "the porch in front of it is outside")
end)

test("the goal in Susanna's house (its marker at 1300,-700): inside, her door", function()
    local d = susanna()
    fresh({ d })
    local door_, how = M.house_door_for(1300, -700, 700, 1750, -1750, 682, true, nil, nil)
    assert(door_ == d and how == "room", "door " .. tostring(door_) .. " " .. tostring(how)
        .. " " .. tostring(logged[1]))
    assert(logged[1] and logged[1]:find("9 def actors", 1, true) and logged[1]:find("side=game", 1, true),
        "logged " .. tostring(logged[1]))
end)

test("the street and the porch in front of her door: not inside", function()
    local d = susanna()
    fresh({ d })
    for _, p in ipairs({ { 1125, -620 }, { 1000, -700 }, { 700, -350 } }) do
        local door_, how = M.house_door_for(p[1], p[2], 682, 1750, -1750, 682, nil, nil, nil)
        assert(door_ == nil and how == nil, string.format("(%d,%d) counted as in: %s", p[1], p[2], tostring(how)))
    end
end)

test("standing in her doorway, the goal inside: at the door, no detour", function()
    local d = susanna()
    fresh({ d })
    local door_, how = M.house_door_for(1300, -700, 700, 1150, -700, 682, nil, nil, nil)
    assert(door_ == d and how == "atdoor", "how " .. tostring(how))
end)

test("no room box from Actor_Def (none, or its parts in a row): Actor_Room's, as before", function()
    local d = door({ addr = 0x2000, x = 0, y = 0, z = 100,
        room = { actor("StaticMeshActor", 100, -300, 100), actor("StaticMeshActor", 500, 300, 100),
                 actor("Emitter", -1500, 900, 100) } })
    fresh({ d })
    local b = M.house_box(d, d.addr, d.x, d.y)
    assert(b and b.src == "room" and b.n == 3 and b.minx == -1500, "every part: " .. tostring(b and b.src))
    -- a small house's room: two parts in a row (flat) -- the facade's box then
    local e = door({ addr = 0x3000, x = 0, y = 0, z = 100,
        def = { actor("StaticMeshActor", 300, 0, 100), actor("StaticMeshActor", 485, 80, 100) },
        room = { actor("StaticMeshActor", 100, -300, 100), actor("Emitter", -900, 900, 100) } })
    fresh({ e })
    b = M.house_box(e, e.addr, e.x, e.y)
    assert(b and b.src == "room" and b.n == 2 and b.minx == -900, "the facade's: " .. tostring(b and b.src))
    -- nothing at all: no box
    local g = door({ addr = 0x4000, x = 0, y = 0, z = 100, def = {}, room = {} })
    fresh({ g })
    assert(M.house_box(g, g.addr, g.x, g.y) == false, "no box")
end)

test("parts far from the door or at the world's origin don't make the box", function()
    local d = door({ addr = 0x5000, x = 900, y = 900, z = 100,
        def = { actor("StaticMeshActor", 1000, 1000, 100), actor("StaticMeshActor", 1400, 1300, 100),
                actor("StaticMeshActor", 0, 0, 100), actor("StaticMeshActor", 17000, 900, 100) } })
    fresh({ d })
    local b = M.house_box(d, d.addr, d.x, d.y)
    assert(b and b.src == "def" and b.n == 2 and b.minx == 1000 and b.maxx == 1400, "box " ..
        tostring(b and b.n))
end)

test("a door turned the other way (yaw 180): its forward is still the inside", function()
    local d = door({ addr = 0x6000, x = 0, y = 0, z = 100, yaw = 180,
        def = { actor("StaticMeshActor", -300, -200, 100), actor("StaticMeshActor", -600, 200, 100) },
        -- (the facade's parts on the other side, 400 off: they turned it before)
        room = { actor("StaticMeshActor", 400, -300, 100), actor("StaticMeshActor", 500, 300, 100) } })
    fresh({ d })
    local pl = M.house_plane(d, d.addr, d.x, d.y)
    assert(pl.nx < -0.99 and pl.side == "game", string.format("n(%.2f,%.2f) %s", pl.nx, pl.ny, tostring(pl.side)))
    local door_ = M.house_door_for(-400, 0, 100, 1000, 0, 100, nil, nil, nil)
    assert(door_ == d, "the room behind it")
    assert(M.house_door_for(300, 0, 100, 1000, 0, 100, nil, nil, nil) == nil, "the street in front")
end)

test("no forward to read: the box's offset from the door decides, as before", function()
    local d = door({ addr = 0x7000, x = 0, y = 0, z = 100, nofwd = true,
        def = { actor("StaticMeshActor", 300, -200, 100), actor("StaticMeshActor", 600, 200, 100) } })
    fresh({ d })
    local pl = M.house_plane(d, d.addr, d.x, d.y)
    assert(pl and pl.sure and pl.side == "box" and pl.nx > 0.99, "side " .. tostring(pl and pl.side))
end)

-- The house in Goldstade (T_Sea_M_B, HouseEnterTriggerBP_House_Yashiki_C): its trigger at
-- (640,800,340), yaw 0 -- inside is +x. An L: the main room behind the door (x 660..1040,
-- y 690..1400) and a side wing on the street side of the doorway plane (x 460..640, y
-- 1110..1400), open to the main room. The old man (NPC_TSeaM_B_N003A, HouseInFlag) at
-- (550,1200,356), in the wing. After the walker opened the door it stood at (607,821).
local function yashiki()
    return door({ addr = 0x8000, name = "HouseEnterTriggerBP_House_Yashiki_C", x = 640, y = 800, z = 340,
        def = { actor("StaticMeshActor", 460, 1110, 300), actor("StaticMeshActor", 1050, 700, 300),
                actor("StaticMeshActor", 1050, 1400, 339), actor("StaticMeshActor", 839, 1020, 300) } })
end

test("the old man in the wing (the game says: in a house): his house's door, you at it", function()
    local d = yashiki()
    fresh({ d })
    local door_, how = M.house_door_for(550, 1200, 356, 607, 821, 383, nil, nil, true)
    assert(door_ == d and how == "atdoor", "how " .. tostring(how))
    -- (his side of the doorway plane is the street's: only the room box and the game's word
    -- put him in)
    local pl = M.house_plane(d, d.addr, d.x, d.y)
    assert((550 - pl.cx) * pl.nx < 0, "the wing lies on the street side of the plane")
end)

test("at his house's door: through the doorway first, 170 past its plane", function()
    local d = yashiki()
    fresh({ d })
    NV.walked_in, said, walked = nil, {}, nil
    clock = 1000
    local ok = NV.walk_in_first(d, 0xA1, 607, 821, 383)
    assert(ok == true, "no step in")
    local g = NV.goal
    assert(g and g.cat == "through" and g.key == 0xA1, "goal " .. tostring(g and g.cat))
    assert(math.abs(g.x - 820.25) < 0.5 and math.abs(g.y - 800) < 0.5, string.format("to (%.0f,%.0f)", g.x, g.y))
    local p = walked and walked.pts
    assert(p and #p == 3 and p[1].x == 607 and math.abs(p[2].x - 650.25) < 0.5 and math.abs(p[3].x - 820.25) < 0.5,
        "the path: you, the doorway, inside")
    assert(said[1] == "Through the door first", "said " .. tostring(said[1]))
    -- once per target in 30 s
    assert(NV.walk_in_first(d, 0xA1, 607, 821, 383) == false, "a second step in")
    clock = 1031
    assert(NV.walk_in_first(d, 0xA1, 607, 821, 383) == true, "30 s later: again")
end)

test("stepped in: in on the plane's inner side for that target and door, for 30 s", function()
    local d = yashiki()
    fresh({ d })
    NV.walked_in = nil
    clock = 2000
    assert(NV.walked_in_here(d, 0xA1, 820, 800) == false, "not stepped in yet")
    NV.walk_in_first(d, 0xA1, 607, 821, 383)
    assert(NV.walked_in_here(d, 0xA1, 820, 800) == true, "inside after the step")
    assert(NV.walked_in_here(d, 0xA1, 607, 821) == false, "still at the door outside")
    assert(NV.walked_in_here(d, 0xB2, 820, 800) == false, "another target")
    local e = yashiki()
    e.GetAddress = function() return 0x9000 end
    assert(NV.walked_in_here(e, 0xA1, 820, 800) == false, "another door")
    clock = 2031
    assert(NV.walked_in_here(d, 0xA1, 820, 800) == false, "30 s later")
end)

test("already past the doorway plane: no step in", function()
    local d = yashiki()
    fresh({ d })
    NV.walked_in, walked = nil, nil
    clock = 3000
    assert(NV.walk_in_first(d, 0xA1, 700, 800, 383) == false and walked == nil, "stepped in from inside")
    -- (in the doorway itself, 40 past the plane at most: in)
    assert(NV.walk_in_first(d, 0xA1, 680, 800, 383) == true, "not from the doorway")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
