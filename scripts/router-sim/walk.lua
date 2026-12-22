-- Hold an arrow key on a level's real collision, without the game: where the player's body
-- gets to. The engine's own walking in short (UCharacterMovementComponent, UE 4.18:
-- MoveAlongFloor, StepUp, SlideAlongSurface, TwoWallAdjust, FindFloor) with the character's
-- numbers (KSCharacterBaseBP: capsule 40 x 80, floors up to 50 degrees, so much ground
-- friction and acceleration that a key's direction counts at once; the step height is the
-- engine's 45). Written 2026-12-22 for the wall radar: a wall the body slides along is no
-- wall ahead. See docs/router-sim.md.
--
-- Usage: lua walk.lua <world.lua> x,y[,z] <up|down|left|right> [seconds] [frames per second]
--   z: a height above the floor you stand on, where floors lie above each other.
-- Prints where the body is ten times a second, and what it slides along.
-- As a module: dofile("walk.lua")(world) -> stand(x, y, z) -> body, step(body, dx, dy, dt).
local R, HH, STEP, WALK_Z = 40, 80, 45, math.cos(math.rad(50))
local SPEED, ACCEL, FLOAT = 670, 10000, 2.15

local function walker(world)
    local function sweep(b, dx, dy, dz)
        local _, hit, oh = world.sweep(b.x, b.y, b.z, b.x + dx, b.y + dy, b.z + dz, R, HH, "pawn")
        return hit and oh or nil
    end
    -- moves b by (dx, dy, dz) up to what is in the way; -> the hit, the share of the way done
    local function move(b, dx, dy, dz)
        local len = math.sqrt(dx * dx + dy * dy + dz * dz)
        if len < 1e-4 then return nil, 1 end
        local oh = sweep(b, dx, dy, dz)
        for _ = 1, 4 do   -- (in something by a hair: out of it, then on)
            if not (oh and oh.Inside) then break end
            local e = oh.Inside + 0.125
            b.x, b.y, b.z = b.x + e * oh.Normal.X, b.y + e * oh.Normal.Y, b.z + e * oh.Normal.Z
            oh = sweep(b, dx, dy, dz)
        end
        if oh and oh.Inside then return oh, 0 end
        local t = oh and math.max(0, (oh.Distance - 0.1) / len) or 1
        b.x, b.y, b.z = b.x + t * dx, b.y + t * dy, b.z + t * dz
        return oh, t
    end
    -- the floor under b, up to a step down: b stands on it then
    local function stand_on(b)
        local up = 2 * FLOAT   -- (from a little higher: the body may touch the floor)
        local c = { x = b.x, y = b.y, z = b.z + up }
        local oh = sweep(c, 0, 0, -(STEP + 3 * FLOAT))
        if not oh or oh.Inside then
            -- (wedged: the floor right under the middle)
            local f = world.floor(b.x, b.y, b.z)
            if f and b.z - HH - f < STEP then b.floor, b.up = f, 1; return true end
            b.floor = nil
            return false
        end
        b.z = c.z - oh.Distance + FLOAT
        b.floor, b.up, b.n = b.z - HH - FLOAT, oh.Up, oh.Normal
        return true
    end
    -- along a wall (its normal n, level): what is left of (dx, dy) without pushing at it
    local function along(dx, dy, n)
        local d = dx * n.X + dy * n.Y
        return dx - d * n.X, dy - d * n.Y
    end
    local function level(n)
        local l = math.sqrt(n.X * n.X + n.Y * n.Y)
        if l < 1e-4 then return nil end
        return { X = n.X / l, Y = n.Y / l }
    end
    local function slide(b, dx, dy, oh)
        local n = level(oh.Normal)
        if not n then return 0 end
        local sx, sy = along(dx, dy, n)
        if sx * dx + sy * dy <= 0 then return 0 end
        b.slid = n
        local h2, t = move(b, sx, sy, 0)
        local done = t
        if h2 and not h2.Inside then
            local n2 = level(h2.Normal)
            if n2 then   -- a second wall: into the corner no further, else along that one
                if n.X * n2.X + n.Y * n2.Y > 0 then
                    local tx, ty = along(sx * (1 - t), sy * (1 - t), n2)
                    if tx * dx + ty * dy > 0 then
                        b.slid = n2
                        local _, t2 = move(b, tx, ty, 0)
                        done = done + t2
                    end
                end
            end
        end
        return done
    end
    -- up a step, on, and down on it: true if that leads onto a floor no higher than a step
    local function step_up(b, dx, dy)
        local c = { x = b.x, y = b.y, z = b.z }
        local foot = b.floor or (b.z - HH - FLOAT)
        move(c, 0, 0, STEP - FLOAT)
        local oh, t = move(c, dx, dy, 0)
        if oh then
            if oh.Inside then return false end
            if t + slide(c, dx * (1 - t), dy * (1 - t), oh) <= 0 then return false end
        end
        local down = sweep(c, 0, 0, -(STEP + 2 * FLOAT + 2.4))
        if not down or down.Inside then return false end
        local z, n = c.z - down.Distance, down.Normal
        -- (how high: the point it rests on, so an edge the round end lies on by its side
        -- counts in full)
        if z - (HH - R) - R * n.Z - foot > STEP then return false end
        if down.Up < WALK_Z and (z > b.z or dx * n.X + dy * n.Y < 0) then return false end
        if R * math.sqrt(math.max(0, 1 - n.Z * n.Z)) > R - 0.15 then return false end   -- (only its very side)
        b.x, b.y, b.z = c.x, c.y, z + FLOAT
        return true
    end
    local W = {}
    function W.stand(x, y, z)
        local f = world.floor(x, y, z or 6000)
        if not f then return nil end
        -- (from above: on a slope or at an edge the round end rests higher than the middle)
        local b = { x = x, y = y, z = f + HH + 60, v = 0 }
        local oh = sweep(b, 0, 0, -100)
        if oh and not oh.Inside then b.z = b.z - oh.Distance + FLOAT else b.z = f + HH + FLOAT end
        stand_on(b)
        return b
    end
    -- one frame with a key held (dx, dy: its direction, length 1); -> how far the body went
    function W.step(b, dx, dy, dt)
        local x0, y0 = b.x, b.y
        b.slid = nil
        local len = math.min(SPEED, b.v + ACCEL * dt) * dt
        local mx, my = dx * len, dy * len
        -- along the floor, uphill or down
        local rise = 0
        if b.n and b.up and b.up >= WALK_Z and b.n.Z > 0.1 then rise = -(mx * b.n.X + my * b.n.Y) / b.n.Z end
        local oh, t = move(b, mx, my, rise)
        if oh then
            local rest = 1 - t
            if not oh.Inside and t > 0 and oh.Normal.Z > 1e-4 and oh.Up >= WALK_Z then   -- another ramp
                local rx, ry = mx * rest, my * rest
                local h2, t2 = move(b, rx, ry, -(rx * oh.Normal.X + ry * oh.Normal.Y) / oh.Normal.Z)
                oh, rest = h2, rest * (1 - t2)
            end
            if oh then
                if oh.Inside or not step_up(b, mx * rest, my * rest) then slide(b, mx * rest, my * rest, oh) end
            end
        end
        if not stand_on(b) then b.z = b.z - 20 end   -- (over an edge: falling)
        local gone = math.sqrt((b.x - x0) ^ 2 + (b.y - y0) ^ 2)
        b.v = gone / dt
        return gone
    end
    return W
end

if not (arg and arg[0] and arg[0]:match("walk%.lua$")) then return walker end
if #arg < 3 then
    io.stderr:write("usage: lua walk.lua <world.lua> x,y[,z] <up|down|left|right> [seconds] [fps]\n")
    os.exit(2)
end
local world = dofile((arg[0]:match("^(.*[/\\])") or "") .. "world.lua").load(arg[1])
local x, y, z = arg[2]:match("([^,]+),([^,]+),?([^,]*)")
local KEYS = { up = { 1, 0 }, down = { -1, 0 }, right = { 0, 1 }, left = { 0, -1 } }
local key = assert(KEYS[arg[3]], "up, down, left or right")
local fps = tonumber(arg[5]) or 30
local W = walker(world)
local b = assert(W.stand(tonumber(x), tonumber(y), tonumber(z)), "no floor there")
print(string.format("%4.1f s (%.0f,%.0f) floor %.0f", 0, b.x, b.y, b.floor or -1))
for i = 1, math.floor((tonumber(arg[4]) or 1) * fps + 0.5) do
    local gone = W.step(b, key[1], key[2], 1 / fps)
    if i % math.max(1, math.floor(fps / 10 + 0.5)) == 0 then
        print(string.format("%4.1f s (%.0f,%.0f) floor %.0f, %.0f units/s%s", i / fps, b.x, b.y, b.floor or -1, gone * fps,
            b.slid and string.format(", along a wall facing (%.2f,%.2f)", b.slid.X, b.slid.Y) or ""))
    end
end
