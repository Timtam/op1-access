-- A level's collision (scripts/level-collision.py) as the traces the router makes:
-- line_blocked(ksl, p, sx, sy, sz, ex, ey, ez, ch) -> ok, hit, { Distance, Normal = { X, Y, Z }
-- (the face it entered; none when it started inside), Who (what it hit, a row of the world's
-- names: { mesh, actor, physical material [, its drawn bounds] }; none in an older file) },
-- like main.lua's.
-- ch "pawn" is the capsule's own profile (sees everything); anything else is channel 0,
-- which doesn't see blocking volumes. A trace that starts inside a solid hits at 0, as the
-- game's do (the router's "no room to stand" test relies on it). The terrain (the world's
-- field "terrain", see level-collision.py) stops every trace that comes from above it, and
-- none from below.
-- sweep(sx, sy, sz, ex, ey, ez, r, hh, ch) pushes an upright capsule (radius r, half its
-- height hh) the same way: ok, hit, { Distance, Normal (from what it touched to the capsule),
-- Up (how level the touched face is: 1 a floor, 0 a wall), Inside (how deep in there it
-- started, or nil) }.
local W = {}

-- a heightfield ready for rays: the way from the level into its own quads, its box
local function field(t)
  local ox, oy, oz, ax, ay, bx, by, zs, nu, nv, h, who = table.unpack(t)
  local lo, hi = math.huge, -math.huge
  for i = 1, #h do lo, hi = math.min(lo, h[i]), math.max(hi, h[i]) end
  local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
  for _, c in ipairs({ { 0, 0 }, { nu - 1, 0 }, { 0, nv - 1 }, { nu - 1, nv - 1 } }) do
    local x, y = ox + c[1] * ax + c[2] * bx, oy + c[1] * ay + c[2] * by
    x0, x1, y0, y1 = math.min(x0, x), math.max(x1, x), math.min(y0, y), math.max(y1, y)
  end
  return { ox = ox, oy = oy, oz = oz, ax = ax, ay = ay, bx = bx, by = by, zs = zs, det = ax * by - ay * bx,
           nu = nu, nv = nv, h = h, x0 = x0, x1 = x1, y0 = y0, y1 = y1, lo = lo, hi = hi, who = who }
end

-- where the segment s + t d, t from 0 to 1, comes through a heightfield from above: t and the
-- triangle's normal; or nil
local function field_hit(f, sx, sy, sz, dx, dy, dz)
  local floor = math.floor
  -- in the field's own quads the segment stays straight: (u, v, height) = (su, sv, sh) + t (du, dv, dh)
  local qx, qy = sx - f.ox, sy - f.oy
  local su, sv = (qx * f.by - qy * f.bx) / f.det, (f.ax * qy - f.ay * qx) / f.det
  local du, dv = (dx * f.by - dy * f.bx) / f.det, (f.ax * dy - f.ay * dx) / f.det
  local sh, dh = (sz - f.oz) / f.zs, dz / f.zs
  local t0, t1 = 0, 1
  local function clip(s, d, lo, hi)
    if d == 0 then return s >= lo and s <= hi end
    local a, b = (lo - s) / d, (hi - s) / d
    if a > b then a, b = b, a end
    t0, t1 = math.max(t0, a), math.min(t1, b)
    return t0 <= t1
  end
  if not (clip(su, du, 0, f.nu - 1) and clip(sv, dv, 0, f.nv - 1) and clip(sh, dh, f.lo - 1, f.hi + 1)) then
    return nil
  end
  -- from one quad's side or diagonal to the next
  local function next_line(s, d, t)
    if d == 0 then return math.huge end
    local w = s + t * d
    local k = d > 0 and floor(w + 1e-9) + 1 or -floor(-w + 1e-9) - 1
    return (k - s) / d
  end
  local t = t0
  while true do
    local te = math.min(t1, next_line(su, du, t), next_line(sv, dv, t), next_line(su - sv, du - dv, t))
    local m = (t + te) / 2
    local u, v = su + m * du, sv + m * dv
    -- (on the field's edge u or v may come out a hair under 0)
    local i, j = math.max(0, math.min(floor(u), f.nu - 2)), math.max(0, math.min(floor(v), f.nv - 2))
    local k = i * f.nv + j + 1
    local h00, h11 = f.h[k], f.h[k + f.nv + 1]
    local gu, gv   -- (the triangle's slope along u and v)
    if u - i >= v - j then
      gu = f.h[k + f.nv] - h00; gv = h11 - f.h[k + f.nv]
    else
      gv = f.h[k + 1] - h00; gu = h11 - f.h[k + 1]
    end
    local function above(q) return sh + q * dh - h00 - gu * (su + q * du - i) - gv * (sv + q * dv - j) end
    local a, b = above(t), above(te)
    if a >= -1e-6 and b < 0 then
      local at = a <= 0 and t or t + a / (a - b) * (te - t)
      local gx = f.zs * (gu * f.by - gv * f.ay) / f.det
      local gy = f.zs * (gv * f.ax - gu * f.bx) / f.det
      local n = math.sqrt(gx * gx + gy * gy + 1)
      return at, { X = -gx / n, Y = -gy / n, Z = 1 / n }
    end
    if te >= t1 then return nil end
    t = te
  end
end

-- a solid's corners, from its planes: each face cut out of its plane by the others
local function corners(s)
  local pl, out, seen = s[8], {}, {}
  local cx, cy, cz = (s[2] + s[3]) / 2, (s[4] + s[5]) / 2, (s[6] + s[7]) / 2
  local size = 2 * ((s[3] - s[2]) + (s[5] - s[4]) + (s[7] - s[6])) + 10
  for i = 1, #pl, 4 do
    local nx, ny, nz, d = pl[i], pl[i + 1], pl[i + 2], pl[i + 3]
    local off = nx * cx + ny * cy + nz * cz - d
    local px, py, pz = cx - off * nx, cy - off * ny, cz - off * nz
    local ux, uy, uz                         -- two directions in the plane
    if math.abs(nz) < 0.9 then ux, uy, uz = -ny, nx, 0 else ux, uy, uz = 0, -nz, ny end
    local l = math.sqrt(ux * ux + uy * uy + uz * uz)
    ux, uy, uz = ux / l * size, uy / l * size, uz / l * size
    local vx, vy, vz = ny * uz - nz * uy, nz * ux - nx * uz, nx * uy - ny * ux
    local poly = { { px + ux + vx, py + uy + vy, pz + uz + vz }, { px - ux + vx, py - uy + vy, pz - uz + vz },
                   { px - ux - vx, py - uy - vy, pz - uz - vz }, { px + ux - vx, py + uy - vy, pz + uz - vz } }
    for j = 1, #pl, 4 do
      if j ~= i and #poly > 0 then
        local a, b, c, e = pl[j], pl[j + 1], pl[j + 2], pl[j + 3]
        local new = {}
        for k = 1, #poly do
          local p, q = poly[k], poly[k % #poly + 1]
          local dp, dq = a * p[1] + b * p[2] + c * p[3] - e, a * q[1] + b * q[2] + c * q[3] - e
          if dp <= 0.02 then new[#new + 1] = p end
          if (dp <= 0.02) ~= (dq <= 0.02) then
            local f = (0.02 - dp) / (dq - dp)
            new[#new + 1] = { p[1] + f * (q[1] - p[1]), p[2] + f * (q[2] - p[2]), p[3] + f * (q[3] - p[3]) }
          end
        end
        poly = new
      end
    end
    for _, p in ipairs(poly) do
      local k = string.format("%.1f,%.1f,%.1f", p[1], p[2], p[3])
      if not seen[k] then seen[k] = true; out[#out + 1] = p[1]; out[#out + 1] = p[2]; out[#out + 1] = p[3] end
    end
  end
  return out
end

-- the point of a simplex (1 to 4 points { x, y, z }) nearest the origin, and the points it
-- lies between; nil when the origin is inside
local function nearest(P)
  local best, bx, by, bz, keep = math.huge
  local function try(x, y, z, k)
    local d = x * x + y * y + z * z
    if d < best then best, bx, by, bz, keep = d, x, y, z, k end
  end
  local n = #P
  for i = 1, n do
    local a = P[i]
    try(a[1], a[2], a[3], { a })
    for j = i + 1, n do
      local b = P[j]
      local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
      local uu = ux * ux + uy * uy + uz * uz
      local s = uu > 0 and -(a[1] * ux + a[2] * uy + a[3] * uz) / uu or 0
      if s > 0 and s < 1 then try(a[1] + s * ux, a[2] + s * uy, a[3] + s * uz, { a, b }) end
      for k = j + 1, n do
        local c = P[k]
        local vx, vy, vz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
        local vv, uv = vx * vx + vy * vy + vz * vz, ux * vx + uy * vy + uz * vz
        local au, av = -(a[1] * ux + a[2] * uy + a[3] * uz), -(a[1] * vx + a[2] * vy + a[3] * vz)
        local det = uu * vv - uv * uv
        if det > 1e-9 * uu * vv then
          local q, r = (au * vv - av * uv) / det, (av * uu - au * uv) / det
          if q > 0 and r > 0 and q + r < 1 then
            try(a[1] + q * ux + r * vx, a[2] + q * uy + r * vy, a[3] + q * uz + r * vz, { a, b, c })
          end
        end
      end
    end
  end
  if n == 4 then   -- inside the tetrahedron: on the inner side of all four faces
    local inside = true
    for i = 1, 4 do
      local a, b, c, o = P[i % 4 + 1], P[(i + 1) % 4 + 1], P[(i + 2) % 4 + 1], P[i]
      local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
      local vx, vy, vz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
      local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
      local so = nx * (o[1] - a[1]) + ny * (o[2] - a[2]) + nz * (o[3] - a[3])
      local s0 = -(nx * a[1] + ny * a[2] + nz * a[3])
      if so * s0 <= 0 then inside = false; break end
    end
    if inside then return nil end
  end
  return bx, by, bz, keep
end

-- how far a hull (corners V) is from the upright line (cx, cy, cz +- a), and the way there
-- from the hull (GJK); 0 when they meet
local function hull_distance(V, cx, cy, cz, a)
  local x, y, z = V[1] - cx, V[2] - cy, V[3] - cz
  local P = {}
  for _ = 1, 24 do
    local w2 = x * x + y * y + z * z
    if w2 < 1e-8 then return 0 end
    local m, k = math.huge, 1                -- the hull's corner nearest along (x, y, z)
    for i = 1, #V, 3 do
      local d = V[i] * x + V[i + 1] * y + V[i + 2] * z
      if d < m then m, k = d, i end
    end
    local s = z > 0 and a or -a
    local p = { V[k] - cx, V[k + 1] - cy, V[k + 2] - cz - s }
    if w2 - (p[1] * x + p[2] * y + p[3] * z) < 1e-6 * w2 + 1e-7 then break end
    for _, q in ipairs(P) do if q[1] == p[1] and q[2] == p[2] and q[3] == p[3] then p = nil; break end end
    if not p then break end
    P[#P + 1] = p
    local nx, ny, nz, keep = nearest(P)
    if not nx then return 0 end
    x, y, z, P = nx, ny, nz, keep
  end
  local d = math.sqrt(x * x + y * y + z * z)
  return d, -x / d, -y / d, -z / d
end

function W.load(path, opts)   -- (path: a world file, or its table of solids itself)
  opts = opts or {}
  local S = type(path) == "table" and path or dofile(path)
  local G, GS = {}, 200          -- solids by 200x200 column
  local far = {}                 -- (the ones over 20,000 wide: in every column, below)
  local bx0, bx1, by0, by1 = math.huge, -math.huge, math.huge, -math.huge
  for i, s in ipairs(S) do
    local wide = math.max(s[3] - s[2], s[5] - s[4]) > 100 * GS
    if wide then far[#far + 1] = i end
    for gx = math.floor(s[2] / GS), wide and -math.huge or math.floor(s[3] / GS) do
      for gy = math.floor(s[4] / GS), math.floor(s[5] / GS) do
        local k = gx * 100000 + gy
        local l = G[k]
        if not l then l = {}; G[k] = l end
        l[#l + 1] = i
      end
    end
    if s[1] & 1 ~= 0 and s[1] & 4 == 0 then   -- the level's own extent: its meshes
      bx0, bx1 = math.min(bx0, s[2]), math.max(bx1, s[3])
      by0, by1 = math.min(by0, s[4]), math.max(by1, s[5])
    end
  end
  if far[1] then   -- (D_Plain_3_Job lies on a volume two million wide: a hundred million columns)
    for _, l in pairs(G) do
      for _, i in ipairs(far) do l[#l + 1] = i end
    end
    setmetatable(G, { __index = function() return far end })
  end
  local T, TG = {}, {}           -- the terrain's fields, by the same columns
  for i, t in ipairs(S.terrain or {}) do
    local f = field(t)
    T[i] = f
    for gx = math.floor(f.x0 / GS), math.floor(f.x1 / GS) do
      for gy = math.floor(f.y0 / GS), math.floor(f.y1 / GS) do
        local k = gx * 100000 + gy
        local l = TG[k]
        if not l then l = {}; TG[k] = l end
        l[#l + 1] = i
      end
    end
  end
  local w = { solids = S, terrain = T, bounds = { bx0, by0, bx1, by1 }, ntraces = 0 }
  local seen, tseen, stamp = {}, {}, 0
  local floor, min, max, sqrt = math.floor, math.min, math.max, math.sqrt
  local ch0_fences = opts.ch0_fences ~= false
  function w.line_blocked(ksl, p, sx, sy, sz, ex, ey, ez, ch)
    w.ntraces = w.ntraces + 1
    local mask = (ch == "pawn") and 2 or 1
    local dx, dy, dz = ex - sx, ey - sy, ez - sz
    local lx0, lx1, ly0, ly1 = min(sx, ex), max(sx, ex), min(sy, ey), max(sy, ey)
    local lz0, lz1 = min(sz, ez), max(sz, ez)
    stamp = stamp + 1
    local best, bn, bw
    for gx = floor(lx0 / GS), floor(lx1 / GS) do
      for gy = floor(ly0 / GS), floor(ly1 / GS) do
        local k = gx * 100000 + gy
        local tl = TG[k]
        if tl then
          for n = 1, #tl do
            local i = tl[n]
            if tseen[i] ~= stamp then
              tseen[i] = stamp
              local at, nm = field_hit(T[i], sx, sy, sz, dx, dy, dz)
              if at and (not best or at < best) then best, bn, bw = at, nm, T[i].who end
            end
          end
        end
        local l = G[k]
        if l then
          for n = 1, #l do
            local i = l[n]
            if seen[i] ~= stamp then
              seen[i] = stamp
              local s = S[i]
              local f = s[1]
              local vis = (f & mask) ~= 0
              if vis and mask == 1 and (f & 4) ~= 0 and not ch0_fences then vis = false end
              if vis and s[2] <= lx1 and s[3] >= lx0 and s[4] <= ly1 and s[5] >= ly0 and s[6] <= lz1 and s[7] >= lz0 then
                -- the segment clipped by the solid's face planes (Cyrus-Beck)
                local t0, t1 = 0, 1
                local pl = s[8]
                local miss = false
                local fn = nil   -- (the face it enters by)
                for j = 1, #pl, 4 do
                  local nx, ny, nz, d = pl[j], pl[j + 1], pl[j + 2], pl[j + 3]
                  local dist = nx * sx + ny * sy + nz * sz - d
                  local den = nx * dx + ny * dy + nz * dz
                  if den == 0 then
                    if dist > 0 then miss = true; break end
                  else
                    local t = -dist / den
                    if den < 0 then
                      if t > t0 then t0 = t; fn = j end
                    elseif t < t1 then
                      t1 = t
                    end
                    if t0 > t1 then miss = true; break end
                  end
                end
                if not miss and (not best or t0 < best) then
                  best, bw = t0, s[9]
                  bn = fn and { X = pl[fn], Y = pl[fn + 1], Z = pl[fn + 2] } or nil
                end
              end
            end
          end
        end
      end
    end
    if best then
      return true, true, { Distance = best * sqrt(dx * dx + dy * dy + dz * dz), Normal = bn, Who = bw and S.names and S.names[bw] }
    end
    return true, false, nil
  end
  -- one hull in the capsule's way: when they meet (0 to 1, before `best`), the way out, and
  -- the point they meet at. The hull's distance along the way out is all the capsule can go
  -- without meeting it, again and again until that is nothing (conservative advancement).
  local function meet(V, sx, sy, sz, dx, dy, dz, r, a, t, best)
    for _ = 1, 60 do
      local cx, cy, cz = sx + t * dx, sy + t * dy, sz + t * dz
      local d, nx, ny, nz = hull_distance(V, cx, cy, cz, a)
      local closing = d > 1e-4 and -(dx * nx + dy * ny + dz * nz) or 1
      if d >= r - 0.1 and closing <= 1e-9 then return nil end   -- (touched, but not pushed at)
      if d <= r + 0.02 then return t, d, nx, ny, nz end
      t = t + (d - r) / closing
      if t > 1 or (best and t >= best) then return nil end
    end
    return t, r, 0, 0, 0
  end
  local verts = {}
  function w.sweep(sx, sy, sz, ex, ey, ez, r, hh, ch)
    w.nsweeps = (w.nsweeps or 0) + 1
    local mask = (ch == "pawn") and 2 or 1
    local dx, dy, dz = ex - sx, ey - sy, ez - sz
    local len = sqrt(dx * dx + dy * dy + dz * dz)
    local a = max(hh - r, 0)
    local lx0, lx1, ly0, ly1 = min(sx, ex) - r, max(sx, ex) + r, min(sy, ey) - r, max(sy, ey) + r
    local lz0, lz1 = min(sz, ez) - hh, max(sz, ez) + hh
    stamp = stamp + 1
    local best, hit
    local function take(t, d, nx, ny, nz, up)
      best = t
      hit = { Distance = t * len, Normal = { X = nx, Y = ny, Z = nz }, Up = up, Inside = t == 0 and d < r - 0.1 and r - d or nil }
    end
    for gx = floor(lx0 / GS), floor(lx1 / GS) do
      for gy = floor(ly0 / GS), floor(ly1 / GS) do
        local k = gx * 100000 + gy
        for _, i in ipairs(G[k] or {}) do
          if seen[i] ~= stamp then
            seen[i] = stamp
            local s = S[i]
            if (s[1] & mask) ~= 0 and s[2] <= lx1 and s[3] >= lx0 and s[4] <= ly1 and s[5] >= ly0 and s[6] <= lz1 and s[7] >= lz0 then
              -- its planes, moved out by the capsule's reach: before that they can't meet
              local t0, t1, pl = 0, 1, s[8]
              for j = 1, #pl, 4 do
                local nx, ny, nz = pl[j], pl[j + 1], pl[j + 2]
                local dist = nx * sx + ny * sy + nz * sz - pl[j + 3] - r - a * math.abs(nz)
                local den = nx * dx + ny * dy + nz * dz
                if den == 0 then
                  if dist > 0 then t1 = -1; break end
                elseif den < 0 then t0 = max(t0, -dist / den)
                else t1 = min(t1, -dist / den) end
                if t0 > t1 then break end
              end
              if t0 <= t1 and (not best or t0 < best) then
                local V = verts[i]
                if not V then V = corners(s); verts[i] = V end
                local t, d, nx, ny, nz
                if #V > 0 then t, d, nx, ny, nz = meet(V, sx, sy, sz, dx, dy, dz, r, a, t0, best) end
                if t then
                  local cx, cy, cz = sx + t * dx, sy + t * dy, sz + t * dz
                  local deep = d
                  if d <= 1e-4 then          -- the line itself is in there: out by the nearest face
                    local m = -math.huge
                    for j = 1, #pl, 4 do
                      local e = pl[j] * cx + pl[j + 1] * cy + pl[j + 2] * cz - pl[j + 3] - a * math.abs(pl[j + 2])
                      if e > m then m, nx, ny, nz = e, pl[j], pl[j + 1], pl[j + 2] end
                    end
                    deep = m
                  end
                  -- the touched face: of those at the point, the one most against the way
                  -- (a triangle's plate: its two sides only, the first two)
                  local qz = cz + (nz > 0 and -a or nz < 0 and a or 0)
                  local qx, qy = cx - d * nx, cy - d * ny
                  qz = qz - d * nz
                  local m, up = math.huge, nz
                  for j = 1, (s[1] & 8 ~= 0) and 5 or #pl, 4 do
                    if s[1] & 8 ~= 0 or (math.abs(pl[j + 2]) < 1e-4 and math.abs(pl[j] * qx + pl[j + 1] * qy - pl[j + 3]) < 1)
                        or math.abs(pl[j] * qx + pl[j + 1] * qy + pl[j + 2] * qz - pl[j + 3]) < 1 then
                      local e = pl[j] * dx + pl[j + 1] * dy + pl[j + 2] * dz
                      if e < m then m, up = e, pl[j + 2] end
                    end
                  end
                  take(t, deep, nx, ny, nz, up)
                end
              end
            end
          end
        end
        for _, i in ipairs(TG[k] or {}) do
          if tseen[i] ~= stamp then
            tseen[i] = stamp
            -- the terrain: every triangle under the swept box
            local f = T[i]
            local u0, u1, v0, v1 = math.huge, -math.huge, math.huge, -math.huge
            for _, c in ipairs({ { lx0, ly0 }, { lx1, ly0 }, { lx0, ly1 }, { lx1, ly1 } }) do
              local qx, qy = c[1] - f.ox, c[2] - f.oy
              local u, v = (qx * f.by - qy * f.bx) / f.det, (f.ax * qy - f.ay * qx) / f.det
              u0, u1, v0, v1 = min(u0, u), max(u1, u), min(v0, v), max(v1, v)
            end
            local function pt(u, v)
              return f.ox + u * f.ax + v * f.bx, f.oy + u * f.ay + v * f.by, f.oz + f.zs * f.h[u * f.nv + v + 1]
            end
            for u = max(0, floor(u0)), min(f.nu - 2, floor(u1)) do
              for v = max(0, floor(v0)), min(f.nv - 2, floor(v1)) do
                for half = 0, 1 do
                  local ax, ay, az = pt(u, v)
                  local bx, by, bz = pt(u + 1, v + 1)
                  local cx, cy, cz = pt(u + 1 - half, v + half)
                  if max(az, bz, cz) >= lz0 and min(az, bz, cz) <= lz1 then
                    local V = { ax, ay, az, bx, by, bz, cx, cy, cz }
                    local t, d, nx, ny, nz = meet(V, sx, sy, sz, dx, dy, dz, r, a, 0, best)
                    if t and (not best or t < best) then
                      local x1, y1, z1, x2, y2, z2 = bx - ax, by - ay, bz - az, cx - ax, cy - ay, cz - az
                      local tx, ty, tz = y1 * z2 - z1 * y2, z1 * x2 - x1 * z2, x1 * y2 - y1 * x2
                      local l = sqrt(tx * tx + ty * ty + tz * tz)
                      if d <= 1e-4 then nx, ny, nz = tx / l, ty / l, tz / l end
                      if d <= 1e-4 and nz < 0 then nx, ny, nz = -nx, -ny, -nz end
                      take(t, d, nx, ny, nz, math.abs(tz) / l)
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
    return true, hit ~= nil, hit
  end
  -- the floor at (x, y) under height `from` on the capsule's profile, or nil
  function w.floor(x, y, from)
    local ok, hit, oh = w.line_blocked(nil, nil, x, y, from, x, y, -100000, "pawn")
    return hit and (from - oh.Distance) or nil
  end
  return w
end

return W
