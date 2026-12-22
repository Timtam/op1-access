-- Unit test of the wall radar (main.lua): what counts as a wall, where and as what it
-- sounds, and the walls' sound file loaded once for each side (user 2026-12-22: "much
-- quieter than all the other sounds", "in a loop", the walls told apart by the pitch). And
-- the spoken wall scan (Ctrl+F4), which goes by the same rays.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\wall_radar_test.lua scripts\Mods\OP1Access\Scripts\main.lua <temp dir>

local main_path = assert(arg[1], "usage: wall_radar_test.lua <main.lua> <temp dir>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local function cut(what, pattern)
    return assert(source:match(pattern), "main.lua has no " .. what)
end
local dirs   = cut("WALL_DIRS", "\n(local WALL_DIRS = {.-\n}\n)")
local traces = cut("line_blocked", "\n(local function line_blocked%(.-\nend\n)")
    .. cut("M.wall_at", "\n(M%.wall_at = function%(.-\nend\n)")
local probe  = cut("wall_probe", "\n(local function wall_probe%(%).-\nend\n)")
local cues   = cut("cue tables", "\n(local CUE_FILE  =.-\nM%.load_cues = load_cues)")
local walls  = cut("wall radar", "\n(%-%- ===== Wall radar.-)\n%-%- %(Ctrl%+F5 wall%-radar toggle removed: always%-on")
local frame  = cut("M.wall_frame", "\n(M%.wall_frame = function%(%).-\nend\n)")

local fails, n = 0, 0
local function check(ok, what)
    n = n + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end
local function near(a, b) return type(a) == "number" and math.abs(a - b) < 0.01 end

-- the world around the player at (1000, 2000): per direction the distance (from you) of a
-- wall (stops you) and of someone who walks along with you (stops only the camera's
-- channel); 0 = the ray starts inside it
local world, calls, now, player_reads, alive, said
local OFF = 12
local function dirname(sx, sy, ex, ey)
    if ex > sx then return "up" elseif ex < sx then return "down" elseif ey > sy then return "right" end
    return "left"
end
local sources, loaded = {}, {}
local shim = {
    Trace = function(addr, sx, sy, sz, ex, ey, ez, chan, prof)
        calls = calls + 1
        assert(addr == 77, "the trace runs for the player")
        local w = world[dirname(sx, sy, ex, ey)] or {}
        local d = w.wall
        if chan == -1 then assert(prof == 9, "by the capsule's own profile") end
        if chan == 1 and w.person and (not d or w.person < d) then d = w.person end
        if not d or d - OFF > math.abs(ex - sx) + math.abs(ey - sy) then return true, false, 0 end
        return true, true, d == 0 and 0 or d - OFF
    end,
    AudioSetListener = function() end,
    AudioSetSource = function(slot, on, x, y, z, cue) sources[slot] = { on = on, x = x, y = y, cue = cue } end,
    AudioLoadCue = function(ct, path, lufs, pitch, loop)
        if not path:find("%.flac$") or path:find("pathaction") or path:find("talk") or path:find("door") then return false end
        loaded[ct] = { path = path, lufs = lufs, pitch = pitch, loop = loop }
        return true, 1.5, 2.9, -14, -18
    end,
}
local player = { GetAddress = function() return 77 end }
local M = {
    tr_native = true, pawn_fidx = 9, fg_ok = function() return true end,
    handle = function(o) return { o = o } end,
    handle_ok = function(h) return h ~= nil and alive end,
}
local env = assert(load(table.concat({
    "local M, shim, log, get_player_obj, read_actor_pos, StaticFindObject, clock, speak = ...",
    "local os = { clock = clock }",
    "local BEACON_RANGE, ASSET_DIR, wall_blocked = 2500, 'Assets\\\\', {}",
    "local audio_inited, pump_lastt, world_susp = true, 0, false",
    "local function tr(s) return s end",
    "local function trf(s, ...) return s:format(...) end",
    dirs, traces, probe, cues, walls, frame,
    "return { step = wall_step, scan = wall_probe, load = load_cues, blocked = function() return wall_blocked end,",
    "         pump = function(on, t) wall_on, pump_lastt = on, t end }",
}, "\n"), "=main.lua (cut)"))(M, shim, function() end,
    function() player_reads = player_reads + 1; return player end,
    function(o) if o == player then return 1000, 2000, 90 end end,
    function() return {} end, function() return now end, function(s) said = s end)

local function look(w)
    world, calls, sources, player_reads, alive = w, 0, {}, 0, true
    env.step()
    return { up = sources[28], down = sources[29], right = sources[30], left = sources[31] }
end
now = 10

-- one file, a loop at another pitch for each side
env.load()
local side = { up = 5, right = 10, left = 12, down = 11 }
for name, ct in pairs(side) do
    local c = loaded[ct]
    check(c and c.path == "Assets\\wall.flac", name .. ": wall.flac")
    check(c and c.loop == true, name .. ": runs in a loop")
    check(c and c.lufs < loaded[2].lufs - 3, name .. ": leveled well under the quietest object")
end
local p = { loaded[5].pitch, loaded[10].pitch, loaded[12].pitch, loaded[11].pitch }
check(p[1] > p[2] and p[2] > p[3] and p[3] > p[4], "ahead the highest, right, left, behind the lowest")
check(p[1] / p[4] > 2, "ahead and behind more than an octave apart")
for i = 1, 3 do check(p[i] / p[i + 1] > 1.25, "each a good step from the next") end
for ct = 0, 4 do check(loaded[ct].pitch == 1 and loaded[ct].loop == false, "the objects ping as they are: cue " .. ct) end

-- every side from its own slot, at its distance from you, as its own cue
local s = look({ up = { wall = 100 }, down = { wall = 200 }, right = { wall = 40 }, left = { wall = 430 } })
check(calls == 4, "one ray a side")
check(s.up.on and near(s.up.x, 1100) and near(s.up.y, 2000) and s.up.cue == 5, "ahead, 1 m")
check(s.down.on and near(s.down.x, 800) and near(s.down.y, 2000) and s.down.cue == 11, "behind, 2 m")
check(s.right.on and near(s.right.x, 1000) and near(s.right.y, 2040) and s.right.cue == 10, "right, touching")
check(s.left.on and near(s.left.y, 1570) and s.left.cue == 12, "left, 4.3 m")
local b = env.blocked()
check(b.up and b.right and not b.down and not b.left, "blocked for the bumps only close by")

-- open ground is silent
s = look({ up = { wall = 100 } })
check(s.up.on and not s.down.on and not s.right.on and not s.left.on, "no wall, no sound")

-- WHO WALKS ALONG WITH YOU IS NO WALL (the logs of 2026-12-21/22: 60 behind the player all
-- the way across a town, and in the same place as the player after a night at the inn)
s = look({ up = { wall = 65 }, down = { person = 60 } })
check(s.up.on and not s.down.on and not env.blocked().down, "someone behind you")
s = look({ up = { person = 0, wall = 65 }, down = { person = 0 }, left = { person = 0 }, right = { person = 0 } })
check(s.up.on and near(s.up.x, 1065), "someone in you: the wall behind them still sounds, at its distance")
check(not s.down.on and not s.left.on and not s.right.on, "  and no walls all around")

-- a ray that starts inside something says nothing about a wall
s = look({ up = { wall = 0 }, right = { wall = 90 } })
check(not s.up.on and not env.blocked().up and s.right.on, "starting inside something: no wall")

-- the spoken scan goes by the same walls
world = { up = { wall = 100 }, right = { wall = 40 }, left = { wall = 430 }, down = { person = 60 } }
env.scan()
check(said == "Blocked: up, right", "Ctrl+F4 names the walls within 2.3 m, not who follows you: " .. tostring(said))
world = { down = { person = 0 } }
env.scan()
check(said == "No walls near", "  and none in the open")

-- the player's radar off (the game's O): silent, but still a wall for the bumps
M.radar_off = true
s = look({ up = { wall = 60 } })
check(not s.up.on and env.blocked().up, "radar off")
M.radar_off = nil

-- BETWEEN THE PUMPS: only while exploring, on a fresh word of the pump, some 30 times a
-- second, for the pump's player as long as it is there
local function frame_at(t, exploring, pumped)
    env.pump(exploring, pumped)
    now, calls, player_reads = t, 0, 0
    M.wall_frame()
    return calls
end
now = 20
look({ up = { wall = 100 } })
check(player_reads == 1, "the pump's step asks the game for the player")
check(frame_at(20.01, true, 20) == 0, "not every frame")
check(frame_at(20.04, true, 20) == 4 and player_reads == 0, "a look between two pumps, without asking the game")
check(frame_at(20.05, true, 20) == 0 and frame_at(20.08, true, 20) == 4, "  and the next one 30 ms on")
check(frame_at(20.12, false, 20) == 0, "not in a menu, a scene, a battle")
check(frame_at(20.30, true, 20) == 0, "not when the pump hasn't run for a while (a load, a hitch)")
check(frame_at(20.40, true, 20.35) == 4, "  again after it has")
alive = false
check(frame_at(20.50, true, 20.45) == 0, "not for a player that is gone")
alive = true
M.fg_ok = function() return false end
check(frame_at(20.60, true, 20.55) == 0, "not in the background")

if fails > 0 then print(fails .. " of " .. n .. " FAILED"); os.exit(1) end
print("wall_radar_test: all " .. n .. " passed")
