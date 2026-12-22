"""An area level's collision as convex solids, for scripts/router-sim: the walker's router
run without the game, on the level's own collision.

Written for a player's report on 0.1.0 (2026-11-24): the walker found no way through the
Mountain Pass (F_Mount_1_1), an area the user's own save couldn't reach. Rebuilt with this,
the router failed the same way as in the player's log (pops 976 / 843, ledges 226 / 202)
and the one step at fault could be found (an invisible bridge deck, see main.lua's
nav_ground).

What collides in an area level (UE 4.18 cooked):
- The ground and the cliffs: StaticMeshActors with KSMapEditorBP_<level>_F_Ground_* /
  _F_Cliff_* meshes (also _TS_*), each with hundreds of convex collision elements.
- KSMapEditorBP_<level>_F_Collision (and _TS_Collision): a Blueprint with ~1000 thin
  BoxComponents, invisible fences along terrace edges.
- Every other mesh's simple collision (boxes, convexes) from its BodySetup: the Co_*
  collision meshes (chips, slopes, stairs), trees, rocks, fences. Components switched to
  NoCollision and meshes without collision are left out. Placed Blueprints (torches,
  lanterns, stage props) save only what differs from their class: the mesh, its place and
  its collision come from the Blueprint's template then.
- Meshes whose BodySetup says CTF_UseComplexAsSimple collide by their triangles (heaps of
  snow, a bridge's end pieces); their simple hulls would be filled blobs. The triangles are
  in the BodySetup, cooked for PhysX: each becomes a plate 1 thick.
- Foliage: a mesh with many instances (trees, rocks, tall grass), each with a matrix.
- The terrain (103 of the 244 area levels, the snow hills among them): a Landscape's
  heightfields, 7 to 127 quads square, their heights cooked for PhysX.
- BlockingVolumes: invisible walls, filled water and off-map areas, bridge decks. Channel 0
  (the router's floor and wall traces) doesn't see them, the capsule's own profile does.

Usage (the level extracted as in scripts/level-dump.py; repak from tools/):
    python -I -X utf8 scripts/level-collision.py <level.umap> "<game>/.../Paks/<pak>.pak" <out.lua>
        [--work <dir>] [--repak <repak.exe>]
The meshes and Blueprints the level uses are extracted into --work (default: next to
<out.lua>, folder "assets"); the pak's file list is kept there too. The output is game
data: keep it out of the repository.

Output: a Lua chunk returning { {flags, x0, x1, y0, y1, z0, z1, {nx, ny, nz, d, ...}}, ... }
-- each solid's bounds and its faces' planes (outward normals, n.p <= d inside); flags
1 = channel 0 sees it, 2 = the capsule's profile does, 4 = a KSMapEditor fence box, 8 = the
plate of one triangle (its two sides come first). And, as the table's field "terrain", the
heightfields: { {ox, oy, oz, ax, ay, bx, by, zs, nu, nv, {h, ...}}, ... } -- the point (u, v)
of one, 0..nu-1 and 0..nv-1, lies at (ox + u ax + v bx, oy + u ay + v by), at the height
oz + h[u nv + v + 1] zs; each quad is two triangles, split from its corner (u, v) to
(u + 1, v + 1).
"""
import importlib.util
import math
import os
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("level_dump", os.path.join(HERE, "level-dump.py"))
ld = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(ld)


def rotmat(pitch, yaw, roll):
    """UE's FRotationMatrix rows: the local X, Y and Z axes in world space"""
    sp, cp = math.sin(math.radians(pitch)), math.cos(math.radians(pitch))
    sy, cy = math.sin(math.radians(yaw)), math.cos(math.radians(yaw))
    sr, cr = math.sin(math.radians(roll)), math.cos(math.radians(roll))
    return ((cp * cy, cp * sy, sp),
            (sr * sp * cy - cr * sy, sr * sp * sy + cr * cy, -sr * cp),
            (-(cr * sp * cy + sr * sy), cy * sr - cr * sp * sy, cr * cp))


def apply(m, v):
    return (v[0] * m[0][0] + v[1] * m[1][0] + v[2] * m[2][0],
            v[0] * m[0][1] + v[1] * m[1][1] + v[2] * m[2][1],
            v[0] * m[0][2] + v[1] * m[1][2] + v[2] * m[2][2])


def box_corners(c, rot, hx, hy, hz):
    m = rotmat(*rot)
    out = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                d = apply(m, (sx * hx, sy * hy, sz * hz))
                out.append((c[0] + d[0], c[1] + d[1], c[2] + d[2]))
    return out


def planes(pts):
    """the faces of the convex hull of pts, as (nx, ny, nz, d); brute force over vertex
    triples (UE's convex elements have 8 to ~40 vertices)"""
    n = len(pts)
    if n < 4:
        return None
    span = max(max(p[i] for p in pts) - min(p[i] for p in pts) for i in range(3))
    eps = max(0.02, span * 1e-5)
    seen, out = set(), []
    for i in range(n):
        pi = pts[i]
        for j in range(i + 1, n):
            pj = pts[j]
            ax, ay, az = pj[0] - pi[0], pj[1] - pi[1], pj[2] - pi[2]
            for k in range(j + 1, n):
                pk = pts[k]
                bx, by, bz = pk[0] - pi[0], pk[1] - pi[1], pk[2] - pi[2]
                nx, ny, nz = ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx
                ln = math.sqrt(nx * nx + ny * ny + nz * nz)
                if ln < 1e-6:
                    continue
                nx, ny, nz = nx / ln, ny / ln, nz / ln
                d = nx * pi[0] + ny * pi[1] + nz * pi[2]
                mx, mn = -1e18, 1e18
                for p in pts:
                    s = nx * p[0] + ny * p[1] + nz * p[2] - d
                    mx, mn = max(mx, s), min(mn, s)
                    if mx > eps and mn < -eps:
                        break
                if mx <= eps:
                    key = (round(nx, 3), round(ny, 3), round(nz, 3), round(d, 1))
                    if key not in seen:
                        seen.add(key)
                        out.append((nx, ny, nz, d))
                elif mn >= -eps:
                    key = (round(-nx, 3), round(-ny, 3), round(-nz, 3), round(-d, 1))
                    if key not in seen:
                        seen.add(key)
                        out.append((-nx, -ny, -nz, -d))
    return out if len(out) >= 4 else None


def import_package(pkg, idx):
    """the package path ("/Game/...") of import idx (negative), or None"""
    if idx >= 0:
        return None
    imp = pkg.imports[-idx - 1]
    outer = imp["outer"]
    while outer < 0:
        o = pkg.imports[-outer - 1]
        if o["class"] == "Package":
            return o["name"]
        outer = o["outer"]
    return None


def no_collision(bi):
    return isinstance(bi, dict) and (bi.get("CollisionProfileName") == "NoCollision"
                                     or "NoCollision" in str(bi.get("CollisionEnabled")))


def body_flags(bi):
    """what a component's body stops: 1 channel 0, 2 the player's capsule"""
    if no_collision(bi):
        return 0
    flags = 1 | 2
    if isinstance(bi, dict):
        prof = str(bi.get("CollisionProfileName"))
        if prof.startswith("Overlap") or prof == "Trigger":
            return 0
        if prof.startswith("InvisibleWall"):
            return 2
        cr = bi.get("CollisionResponses")
        for r in (cr.get("ResponseArray") or []) if isinstance(cr, dict) else []:
            if isinstance(r, dict) and not str(r.get("Response")).endswith("_Block"):
                flags &= ~{"Visibility": 1, "Pawn": 2}.get(r.get("Channel"), 0)
    return flags


def triangles(b):
    """the triangles of a BodySetup's cooked mesh (PhysX 3.4, "NXS" 1 "MESH", version 14):
    [(a, b, c)], each corner (x, y, z)"""
    k = b.find(b"NXS\x01MESH")
    if k < 0:
        return []
    ver, _midphase, flags, nv, nt = struct.unpack_from("<5I", b, k + 8)
    if ver != 14:
        raise ValueError("cooked mesh version %d" % ver)
    o = k + 28
    verts = [struct.unpack_from("<3f", b, o + 12 * i) for i in range(nv)]
    o += 12 * nv
    fmt = "B" if flags & 4 else "H" if flags & 8 else "I"
    ix = struct.unpack_from("<%d%s" % (3 * nt, fmt), b, o)
    return [(verts[ix[i]], verts[ix[i + 1]], verts[ix[i + 2]]) for i in range(0, 3 * nt, 3)]


def heightfield(b):
    """a landscape collision component's cooked heightfield (PhysX, "HFHF"): nu, nv and the
    heights by u, then v; the rows run against the component's x axis"""
    k = b.find(b"HFHF")
    if k < 0:
        return None
    ver, rows, cols = struct.unpack_from("<3I", b, k + 4)
    if ver != 1:
        raise ValueError("cooked heightfield version %d" % ver)
    h = [struct.unpack_from("<h", b, k + 82 + 4 * j)[0] for j in range(rows * cols)]
    return rows, cols, [x for r in range(rows - 1, -1, -1) for x in h[r * cols:(r + 1) * cols]]


def instances(b):
    """the matrices of an instanced mesh component (rows: the X, Y, Z axes, the place)"""
    k = b.find(struct.pack("<i", 80))   # (an instance's size, their number, their bytes)
    while k >= 0:
        n = struct.unpack_from("<i", b, k + 4)[0] if k + 8 <= len(b) else 0
        if 0 < n <= (len(b) - k - 8) // 80:
            ms = [struct.unpack_from("<16f", b, k + 8 + 80 * j) for j in range(n)]
            if all(m[3] == m[7] == m[11] == 0.0 and m[15] == 1.0 for m in ms):
                return ms
        k = b.find(struct.pack("<i", 80), k + 1)
    return []


class Game:
    """the game's packages, taken from the pak as they are needed, and what their objects are
    with what they inherit"""

    def __init__(self, pak, work, repak):
        self.pak, self.work, self.repak = pak, work, repak
        self.packages, self.merged = {}, {}
        os.makedirs(work, exist_ok=True)
        listing = os.path.join(work, "pak-list.txt")
        if not os.path.exists(listing):
            res = subprocess.run([repak, "list", pak], capture_output=True, text=True, check=True)
            with open(listing, "w", encoding="utf-8", newline="\n") as f:
                f.write(res.stdout)
        self.in_pak = set(l.strip() for l in open(listing, encoding="utf-8"))

    def fetch(self, paths):
        want = []
        for path in sorted(paths):
            if not path.startswith("/Game/"):
                continue
            base = "Octopath_Traveler/Content/" + path[len("/Game/"):]
            for ext in (".uasset", ".uexp", ".ubulk"):
                f = base + ext
                if f in self.in_pak and not os.path.exists(os.path.join(self.work, f)):
                    want.append(f)
        # (in portions: a town's hundreds of assets made one command line longer than Windows
        # takes, WinError 206 -- Victorskuhl, 2026-12-02)
        for k in range(0, len(want), 80):
            cmd = [self.repak, "unpack", "-q", "-o", self.work]
            for f in want[k:k + 80]:
                cmd += ["-i", f]
            subprocess.run(cmd + [self.pak], check=True)

    def package(self, path):
        if path not in self.packages:
            f = os.path.join(self.work, "Octopath_Traveler/Content/" + path[len("/Game/"):] + ".uasset")
            self.packages[path] = ld.Package(f) if path.startswith("/Game/") and os.path.exists(f) else None
        return self.packages[path]

    def fetch_templates(self, pkg):
        """the Blueprints pkg's objects come from, and theirs"""
        seen, todo = set(), [pkg]
        while todo:
            paths = set()
            for p in todo:
                paths |= {import_package(p, e["template"]) for e in p.exports if e["template"] < 0}
            paths = {q for q in paths if q and q.startswith("/Game/")} - seen
            seen |= paths
            self.fetch(paths)
            todo = [q for q in (self.package(x) for x in sorted(paths)) if q]

    def template(self, pkg, i):
        """(package, export) of the object export i takes its unsaved properties from; None
        for the engine's own"""
        t = pkg.exports[i]["template"]
        if t > 0:
            return pkg, t - 1
        path = import_package(pkg, t) if t < 0 else None
        p = self.package(path) if path else None
        if not p:
            return None
        imp = pkg.imports[-t - 1]
        outer = pkg.ref(imp["outer"])
        found = [k for k, e in enumerate(p.exports) if e["name"] == imp["name"]]
        for k in found:
            if p.ref(p.exports[k]["outer"]) == outer:
                return p, k
        return (p, found[0]) if found else None

    def full(self, pkg, i, depth=0):
        """export i's properties over its template's, and its mesh's package"""
        key = (id(pkg), i)
        if key not in self.merged:
            own = pkg.props(i)
            sm = own.get("StaticMesh")
            mesh = import_package(pkg, sm[1]) if isinstance(sm, tuple) and sm[0] == "ref" else None
            t = self.template(pkg, i) if depth < 6 else None
            out = {}
            if t:
                base, bmesh = self.full(*t, depth + 1)
                out = {k: v for k, v in base.items() if k != "AttachParent"}
                if sm is None:
                    mesh = bmesh
            for k, v in own.items():
                out[k] = dict(out[k], **v) if isinstance(v, dict) and isinstance(out.get(k), dict) else v
            self.merged[key] = (out, mesh)
        return self.merged[key]

    def transform(self, pkg, ci, depth=0):
        """a component's location, rotation, scale in the level (the parents' yaw only, as
        level-dump.py; the Blueprints here attach without pitch or roll)"""
        d = self.full(pkg, ci)[0]
        loc = d.get("RelativeLocation", (0.0, 0.0, 0.0))
        rot = d.get("RelativeRotation", (0.0, 0.0, 0.0))
        sc = d.get("RelativeScale3D", (1.0, 1.0, 1.0))
        att = d.get("AttachParent")
        if att and att[0] == "ref" and att[1] > 0 and depth < 8:
            ploc, prot, psc = self.transform(pkg, att[1] - 1, depth + 1)
            x, y = ld.rotz(loc[0] * psc[0], loc[1] * psc[1], prot[1])
            loc = (ploc[0] + x, ploc[1] + y, ploc[2] + loc[2] * psc[2])
            rot = tuple(a + c for a, c in zip(prot, rot))
            sc = (sc[0] * psc[0], sc[1] * psc[1], sc[2] * psc[2])
        return loc, rot, sc


def main():
    args = sys.argv[1:]
    opts = {}
    for name in ("--work", "--repak"):
        if name in args:
            i = args.index(name)
            opts[name] = args[i + 1]
            del args[i:i + 2]
    if len(args) != 3:
        sys.exit(__doc__)
    umap, pak, out = args
    work = opts.get("--work") or os.path.join(os.path.dirname(os.path.abspath(out)), "assets")
    repak = opts.get("--repak") or os.path.join(HERE, "..", "tools", "repak", "repak.exe")
    game = Game(pak, work, repak)
    level = ld.Package(umap)
    game.fetch_templates(level)

    # what the level places: meshes (with their package) and the collision Blueprints
    comps, packages = [], set()
    for i, e in enumerate(level.exports):
        c = level.cls(e)
        if c == "StaticMeshComponent" or c.endswith("InstancedStaticMeshComponent"):
            pr, path = game.full(level, i)
            flags = body_flags(pr.get("BodyInstance"))
            if not (path and flags):
                continue
            tf = game.transform(level, i)
            if c == "StaticMeshComponent":
                comps.append((path, flags, tf, None))
            else:
                comps += [(path, flags, tf, m) for m in instances(level.data(i))]
            packages.add(path)
        elif c.startswith("KSMapEditorBP_") and c.endswith("_Collision_C"):
            path = import_package(level, e["class"])
            if path:
                rc = ld.root(level, i)
                tf = game.transform(level, rc) if rc is not None else ((0, 0, 0), (0, 0, 0), (1, 1, 1))
                comps.append(("BP:" + path, 1 | 2 | 4, tf, None))
                packages.add(path)
    game.fetch(packages)

    solids = []

    def add(pts, flags):
        pl = planes(pts)
        if not pl:
            return
        xs, ys, zs = [p[0] for p in pts], [p[1] for p in pts], [p[2] for p in pts]
        solids.append((flags, (min(xs), max(xs), min(ys), max(ys), min(zs), max(zs)), pl))

    def add_plate(a, b, c, flags):
        """a triangle, 1 thick (under it, if it has an underside)"""
        u, v = [b[k] - a[k] for k in range(3)], [c[k] - a[k] for k in range(3)]
        n = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
        ln = math.sqrt(sum(x * x for x in n))
        if ln < 1e-3:
            return
        s = -1.0 / ln if n[2] < 0 else 1.0 / ln
        n = tuple(x * s for x in n)
        d = sum(n[k] * a[k] for k in range(3))
        pl = [(*n, d), (-n[0], -n[1], -n[2], 1.0 - d)]
        for p, q, r in ((a, b, c), (b, c, a), (c, a, b)):   # the three edges, looking out
            ex, ey, ez = q[0] - p[0], q[1] - p[1], q[2] - p[2]
            m = (ey * n[2] - ez * n[1], ez * n[0] - ex * n[2], ex * n[1] - ey * n[0])
            lm = math.sqrt(sum(x * x for x in m)) or 1.0
            if sum(m[k] * (r[k] - p[k]) for k in range(3)) > 0:
                lm = -lm
            m = tuple(x / lm for x in m)
            pl.append((*m, sum(m[k] * p[k] for k in range(3))))
        low = [tuple(p[k] - n[k] for k in range(3)) for p in (a, b, c)]
        lo = [min(p[k] for p in (a, b, c, *low)) for k in range(3)]
        hi = [max(p[k] for p in (a, b, c, *low)) for k in range(3)]
        solids.append((flags | 8, (lo[0], hi[0], lo[1], hi[1], lo[2], hi[2]), pl))

    # meshes: their BodySetup's simple collision, or their triangles
    geo = {}

    def mesh_elements(path):
        if path in geo:
            return geo[path]
        els = []
        p = game.package(path)
        for i, e in enumerate(p.exports if p else []):
            if p.cls(e) != "BodySetup":
                continue
            pr = p.props(i)
            if no_collision(pr.get("DefaultInstance")):
                continue
            # (complex as simple: the game goes by the mesh's triangles, not these hulls -- a
            # bridge's end pieces, filled, stood as a ridge up to 344 high where a walk in the
            # game crossed the bridge flat, the Höhle der Echsenmenschen, D_Desert_2_1)
            if pr.get("CollisionTraceFlag") == "CTF_UseComplexAsSimple":
                els += [("t", tri) for tri in triangles(p.data(i))]
                continue
            ag = pr.get("AggGeom", {}) or {}
            for ce in ag.get("ConvexElems", []):
                vs = [tuple(v) for v in ce.get("VertexData", [])]
                if vs:
                    els.append(("c", vs))
            for be in ag.get("BoxElems", []):
                els.append(("b", (tuple(be.get("Center", (0, 0, 0))), tuple(be.get("Rotation", (0, 0, 0))),
                                  be.get("X", 0) / 2, be.get("Y", 0) / 2, be.get("Z", 0) / 2)))
            for se in ag.get("SphylElems", []):   # (capsules: their box)
                r, ln = se.get("Radius", 0), se.get("Length", 0)
                els.append(("b", (tuple(se.get("Center", (0, 0, 0))), tuple(se.get("Rotation", (0, 0, 0))),
                                  r, r, ln / 2 + r)))
            for se in ag.get("SphereElems", []):
                r = se.get("Radius", 0)
                els.append(("b", (tuple(se.get("Center", (0, 0, 0))), (0, 0, 0), r, r, r)))
        geo[path] = els
        return els

    nmesh = nbox = ntri = 0
    for path, flags, (loc, rot, sc), inst in comps:
        m = rotmat(*rot)
        if path.startswith("BP:"):
            # a KSMapEditor collision Blueprint: its BoxComponent templates (fences)
            p = game.package(path[3:])
            for i, e in enumerate(p.exports if p else []):
                if p.cls(e) != "BoxComponent":
                    continue
                pr = p.props(i)
                if no_collision(pr.get("BodyInstance")):
                    continue
                be = pr.get("BoxExtent", (32.0, 32.0, 32.0))
                bs = pr.get("RelativeScale3D", (1.0, 1.0, 1.0))
                bl = pr.get("RelativeLocation", (0.0, 0.0, 0.0))
                d = apply(m, (bl[0] * sc[0], bl[1] * sc[1], bl[2] * sc[2]))
                c = (loc[0] + d[0], loc[1] + d[1], loc[2] + d[2])
                brot = tuple(a + b for a, b in zip(rot, pr.get("RelativeRotation", (0.0, 0.0, 0.0))))
                add(box_corners(c, brot, be[0] * bs[0] * sc[0], be[1] * bs[1] * sc[1], be[2] * bs[2] * sc[2]), flags)
                nbox += 1
            continue

        def w(v):
            if inst:   # (one of many: its own matrix first)
                v = tuple(v[0] * inst[k] + v[1] * inst[4 + k] + v[2] * inst[8 + k] + inst[12 + k] for k in range(3))
            d = apply(m, (v[0] * sc[0], v[1] * sc[1], v[2] * sc[2]))
            return (loc[0] + d[0], loc[1] + d[1], loc[2] + d[2])
        for kind, el in mesh_elements(path):
            if kind == "t":
                add_plate(*(w(v) for v in el), flags)
                ntri += 1
                continue
            if kind == "c":
                add([w(v) for v in el], flags)
            else:
                cen, brot, hx, hy, hz = el
                add([w(v) for v in box_corners(cen, brot, hx, hy, hz)], flags)
            nmesh += 1

    # the terrain
    terrain = []
    for i, e in enumerate(level.exports):
        if level.cls(e) != "LandscapeHeightfieldCollisionComponent":
            continue
        if e["outer"] > 0 and no_collision(level.props(e["outer"] - 1).get("BodyInstance")):
            continue
        f = heightfield(level.data(i))
        if f:
            loc, rot, sc = game.transform(level, i)
            a, b = ld.rotz(sc[0], 0.0, rot[1]), ld.rotz(0.0, sc[1], rot[1])
            terrain.append((*loc, *a, *b, sc[2] / 128.0, *f))

    # blocking volumes: the capsule's profile only
    nvol = 0
    for i, e in enumerate(level.exports):
        if level.cls(e) != "BlockingVolume":
            continue
        rc = ld.root(level, i)
        if rc is None:
            continue
        loc, rot, sc = game.transform(level, rc)
        body = level.props(rc).get("BrushBodySetup")
        if not (body and body[0] == "ref" and body[1] > 0):
            continue
        agg = level.props(body[1] - 1).get("AggGeom", {})
        m = rotmat(*rot)
        for ce in (agg.get("ConvexElems", []) if isinstance(agg, dict) else []):
            pts = []
            for v in ce.get("VertexData", []):
                d = apply(m, (v[0] * sc[0], v[1] * sc[1], v[2] * sc[2]))
                pts.append((loc[0] + d[0], loc[1] + d[1], loc[2] + d[2]))
            if pts:
                add(pts, 2)
                nvol += 1

    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write("-- %s's collision, written by scripts/level-collision.py (game data: not for the repository)\n"
                % os.path.splitext(os.path.basename(umap))[0])
        f.write("return {\n")
        for flags, b, pl in solids:
            f.write("{%d,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,{%s}},\n" % (flags, *b, ",".join("%.5f,%.5f,%.5f,%.2f" % q for q in pl)))
        if terrain:
            f.write("terrain={\n")
            for q in terrain:
                f.write("{%.2f,%.2f,%.2f,%.5f,%.5f,%.5f,%.5f,%.6f,%d,%d,{%s}},\n" % (*q[:10], ",".join(map(str, q[10]))))
            f.write("}\n")
        f.write("}\n")
    print("%d solids: %d mesh elements, %d triangles, %d fence boxes, %d volume pieces; %d terrain fields -> %s"
          % (len(solids), nmesh, ntri, nbox, nvol, len(terrain), out))


if __name__ == "__main__":
    main()
