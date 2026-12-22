-- Unit test of the wall thud (main.lua, bump_step): it thuds when you walk into something and
-- never when you get on. The logs of 2026-12-22 had three thuds in the open: two quick taps
-- in a row, each caught on its first frame, looked like one long push against a wall; and a
-- tap was over before the pump had noted where it began.
-- A made-up player as the game moves it (60 frames a second, 167 units a second faster each
-- frame, stopped at once), the pump every 7 frames and at a key press, at every phase of the
-- two against each other.
-- Run with a Lua 5.4 lua.exe:
--   lua.exe tests\lua\bump_test.lua scripts\Mods\OP1Access\Scripts\main.lua <temp dir>
local main_path = assert(arg[1], "usage: bump_test.lua <main.lua> <temp dir>")
local f = assert(io.open(main_path, "rb"))
local source = f:read("a")
f:close()
local function cut(what, pattern) return (assert(source:match(pattern), "main.lua has no " .. what)) end
local vars  = cut("the press's variables", "\n(local bump_arrow_t .-local wall_blocked[^\n]*\n)")
local press = cut("on_arrow_log", "\nlocal function on_arrow_log%(kname%)\n(.-)\n    do return end")
local step  = cut("bump_step", "\n(local BUMP_CUE = 6\n.-\nlocal function bump_step%(%).-\nend\n)")
local spot  = cut("M.press_spot", "\n(M%.press_spot = function%(%).-\nend\n)")

local fails, n = 0, 0
local function check(ok, what)
    n = n + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end

-- One stretch of play: keys = { { from, to } } in frames (Up held), the pump at `phase`,
-- `speed` = how fast the body gets on while the key is held -> how many thuds, the frame of
-- the first
local function play(keys, frames, phase, speed)
    local now, x, v, held, thuds, first, pumped = 100, 0, 0, false, 0, nil, 0
    local player = { GetLastMovementInputVector = function() return { X = held and 1 or 0, Y = 0 } end }
    local M = { fg_ok = function() return true end, wall_p = { o = player }, handle_ok = function(h) return h ~= nil end,
        in_gt = function(fn) fn() end }
    local env = assert(load(table.concat({
        "local M, shim, clock, get_player_obj, read_actor_pos = ...",
        "local os = { clock = clock }",
        "local wall_on, audio_inited, pump_lastt, beacon_rescan_at, radar_pump = true, true, 0",
        "local function log() end",
        vars, "local function on_arrow_log(kname)", press, "end", step, spot,
        "radar_pump = function()",
        "    if clock() - pump_lastt < 0.09 then return end",
        "    pump_lastt = clock(); bump_step()",
        "end",
        "return { press = on_arrow_log, pump = function() radar_pump() end, blocked = function(d) wall_blocked[d] = true end }",
    }, "\n"), "=main.lua (cut)"))(M, { AudioPlayCue = function(c)
        assert(c == 6, "the thud's own cue")
        thuds = thuds + 1; first = first or pumped
    end }, function() return now end, function() return player end, function() return x, 0, 90 end)
    if speed < 100 then env.blocked("up") end
    for fr = -14, frames do
        pumped = fr
        now = 100 + fr / 60
        local down = false
        for _, k in ipairs(keys) do down = down or (fr >= k[1] and fr < k[2]) end
        if down and not held then held = true; env.press("UP_ARROW") end
        held = down
        v = held and math.min(speed, v + 167) or 0
        x = x + v / 60
        if fr % 7 == phase then env.pump() end
    end
    return thuds, first
end

-- in the open: a tap of any length never thuds (from 2 frames, 8 units: nobody taps shorter)
local worst = 0
for phase = 0, 6 do for len = 2, 30 do worst = math.max(worst, (play({ { 0, len } }, 80, phase, 670))) end end
check(worst == 0, "a tap in the open")
-- nor two or three quick ones
worst = 0
for phase = 0, 6 do for len = 2, 8 do for gap = 2, 30 do
    worst = math.max(worst, (play({ { 0, len }, { len + gap, 2 * len + gap }, { 2 * len + 2 * gap, 3 * len + 2 * gap } }, 130, phase, 670)))
end end end
check(worst == 0, "quick taps in the open")
-- nor walking on, nor sliding along a slanted wall (F_Snow_3_1: 98 units a second)
worst = 0
for phase = 0, 6 do worst = math.max(worst, (play({ { 0, 300 } }, 330, phase, 670)), (play({ { 0, 300 } }, 330, phase, 98))) end
check(worst == 0, "walking on, and sliding along a wall")

-- at a wall: every tap thuds, once and soon
local few, many, late = 99, 0, 0
for phase = 0, 6 do for len = 1, 12 do
    local k, at = play({ { 0, len } }, 80, phase, 0)
    few, many, late = math.min(few, k), math.max(many, k), math.max(late, at or 99)
end end
check(few == 1 and many == 1, string.format("a tap at a wall thuds once: %d to %d times", few, many))
check(late <= 15, "  within a quarter of a second: " .. late .. " frames")
-- held: again and again, but not in a buzz
few, many = 99, 0
for phase = 0, 6 do local k = play({ { 0, 180 } }, 200, phase, 0); few, many = math.min(few, k), math.max(many, k) end
check(few >= 3 and many <= 6, string.format("held at a wall for 3 s: %d to %d thuds", few, many))
-- a corner that lets you by at a crawl is a wall too
few = 99
for phase = 0, 6 do few = math.min(few, (play({ { 0, 60 } }, 80, phase, 12))) end
check(few >= 1, "hardly getting on: a thud")

if fails > 0 then print(fails .. " of " .. n .. " FAILED"); os.exit(1) end
print("bump_test: all " .. n .. " passed")
