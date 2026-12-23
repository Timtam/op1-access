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
  heightfields, 7 to 127 quads square, their heights cooked for PhysX. Two parts of the
  whole game, both in F_Desert_3_1 and each with a chest on it, have points pulled
  sideways: those are triangles, as below.
- What the level itself holds a body for: road meshes bent along a spline (19), and its BSP,
  a few plain walls and floors in 51 levels, by their triangles.
- BlockingVolumes: invisible walls, filled water and off-map areas, bridge decks. Channel 0
  (the router's floor and wall traces) doesn't see them, the capsule's own profile does.

Usage:
    python -I -X utf8 scripts/level-collision.py <level> "<game>/.../Paks/<pak>.pak" <out.lua>
        [--work <dir>]
<level> is an area level's name (T_Plain_S) or its extracted .umap (scripts/pak.py). The level
and the meshes and Blueprints it uses are taken out of the pak (scripts/pak.py) into --work
(default: next to <out.lua>, folder "assets"). The output is game data: keep it out of the
repository. A town takes about half a minute (Leismühl's 18,000 mesh elements; without numpy
two and a half).

Output: a Lua chunk returning { {flags, x0, x1, y0, y1, z0, z1, {nx, ny, nz, d, ...}, who}, ... }
-- each solid's bounds and its faces' planes (outward normals, n.p <= d inside); flags
1 = channel 0 sees it, 2 = the capsule's profile does, 4 = a KSMapEditor fence box, 8 = the
plate of one triangle (its two sides come first). And, as the table's field "terrain", the
heightfields: { {ox, oy, oz, ax, ay, bx, by, zs, nu, nv, {h, ...}, who}, ... } -- the point
(u, v) of one, 0..nu-1 and 0..nv-1, lies at (ox + u ax + v bx, oy + u ay + v by), at the
height oz + h[u nv + v + 1] zs; each quad is two triangles, split from its corner (u, v) to
(u + 1, v + 1).
who (none for a blocking volume) is a row of the field "names", what a ray that hits it
learns in the game (the shim's TraceHit): { mesh, actor, physical material [, the
component's drawn bounds: z from, z to, half its width along x, along y] }. The physical
material is the one the engine takes for simple collision: the component's own, the
BodySetup's, or its first drawn material's (FootStep_Snow, FootStep_Rock ...). The terrain
has none worth the name (DefaultPhysicalMaterial everywhere): its drawn material stands
there, as the shim gives it (MlsMI_Snow_Grd_Snow_01 ...).
And, as the table's field "trees", every tree the level's foliage draws, solid or not:
{ {x, y, z, who, width, height}, ... } -- its foot, its drawn size. The big trees of the
forest fields have no collision at all, no ray meets them; the radar's reverb counts them by
their places (main.lua's M.trees_read).
And, as "houses", every building the level draws: { {x, y, z from, z to, ux, uy, half its
size along (ux, uy), half across, who}, ... }. The towns' houses have no collision of their
own, blocking volumes stand along their walls; the radar takes them from here (main.lua's
M.houses_read, by the same names and sizes).
"""
import importlib.util
import itertools
import math
import os
import re
import struct
import sys

try:
    import numpy as np   # (only to be quicker: planes)
except ImportError:
    np = None

HERE = os.path.dirname(os.path.abspath(__file__))


def script(name):
    """another script of this folder as a module (python -I finds none of them by itself)"""
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), os.path.join(HERE, name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


ld = script("level-dump")
rotmat, apply = ld.rotmat, ld.apply


def hull_corners(ce):
    """a convex element's corners in its mesh's space. 15 elements in 682,000 have a place, a
    turn or a size of their own: the rails of a wooden stair, two blocks as big as the stair
    squeezed flat and moved aside. Left out until 2026-12-23, they filled the stair, and the
    upper half of Orewell (T_Cliff_S) had no way down"""
    vs = [tuple(v) for v in ce.get("VertexData", [])]
    t = ce.get("Transform") or {}
    x, y, z, w = t.get("Rotation", (0.0, 0.0, 0.0, 1.0))
    to, sc = t.get("Translation", (0.0, 0.0, 0.0)), t.get("Scale3D", (1.0, 1.0, 1.0))
    if max(map(abs, (x, y, z, *to, *(abs(k) - 1 for k in sc)))) < 1e-4:
        return vs
    out = []
    for v in vs:
        a, b, c = (v[k] * abs(sc[k]) for k in range(3))
        tx, ty, tz = 2 * (y * c - z * b), 2 * (z * a - x * c), 2 * (x * b - y * a)
        out.append((a + w * tx + y * tz - z * ty + to[0], b + w * ty + z * tx - x * tz + to[1],
                    c + w * tz + x * ty - y * tx + to[2]))
    return out


def box_corners(c, m, hx, hy, hz):
    """a box's corners, from its middle, its turn (rotmat) and half its size"""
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
    for nx, ny, nz, d, over, under in (triples_np if np else triples)(pts, eps):
        if over and under:
            continue   # (points on both sides of it: no face)
        if over:       # (all on its outer side: the face looks the other way)
            nx, ny, nz, d = -nx, -ny, -nz, -d
        key = (round(nx, 3), round(ny, 3), round(nz, 3), round(d, 1))
        if key not in seen:
            seen.add(key)
            out.append((nx, ny, nz, d))
    return out if len(out) >= 4 else None


def triples(pts, eps):
    """the plane through every three of pts (its unit normal, n.p = d), and whether any point
    lies over it, under it"""
    for pi, pj, pk in itertools.combinations(pts, 3):
        ax, ay, az = pj[0] - pi[0], pj[1] - pi[1], pj[2] - pi[2]
        bx, by, bz = pk[0] - pi[0], pk[1] - pi[1], pk[2] - pi[2]
        nx, ny, nz = ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx
        ln = math.sqrt(nx * nx + ny * ny + nz * nz)
        if ln < 1e-6:
            continue
        nx, ny, nz = nx / ln, ny / ln, nz / ln
        d = nx * pi[0] + ny * pi[1] + nz * pi[2]
        over = under = False
        for p in pts:
            s = nx * p[0] + ny * p[1] + nz * p[2] - d
            over, under = over or s > eps, under or s < -eps
            if over and under:
                break
        yield nx, ny, nz, d, over, under


def triples_np(pts, eps, combos={}):
    """the same by numpy, only the planes with points on one side at most: a town's 13,000
    hulls took two and a half minutes one triple after the other"""
    n = len(pts)
    if n not in combos:
        combos[n] = np.array(list(itertools.combinations(range(n), 3)))
    pts = np.array(pts, dtype=float)
    x, y, z = pts[:, 0], pts[:, 1], pts[:, 2]
    for k in range(0, len(combos[n]), 8192):
        i, j, m = combos[n][k:k + 8192].T
        ax, ay, az = x[j] - x[i], y[j] - y[i], z[j] - z[i]
        bx, by, bz = x[m] - x[i], y[m] - y[i], z[m] - z[i]
        nx, ny, nz = ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx
        ln = np.sqrt(nx * nx + ny * ny + nz * nz)
        ok = ln >= 1e-6
        i, ln = i[ok], ln[ok]
        nx, ny, nz = nx[ok] / ln, ny[ok] / ln, nz[ok] / ln
        d = nx * x[i] + ny * y[i] + nz * z[i]
        s = np.outer(nx, x) + np.outer(ny, y) + np.outer(nz, z) - d[:, None]
        over, under = (s > eps).any(axis=1), (s < -eps).any(axis=1)
        for q in np.flatnonzero(~(over & under)):
            yield float(nx[q]), float(ny[q]), float(nz[q]), float(d[q]), over[q], under[q]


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


def trees(level, game, names):
    """the trees of the level's foliage: (x, y, z, row of names, width, height), a row added
    per component"""
    found = []
    for i, e in enumerate(level.exports):
        if not (level.cls(e).startswith("Foliage") and level.cls(e).endswith("InstancedStaticMeshComponent")):
            continue
        r = level.props(i).get("StaticMesh")
        path = import_package(level, r[1]) if isinstance(r, tuple) and r[0] == "ref" else None
        if path and "_tree_" in path.rsplit("/", 1)[1].lower():
            found.append((i, e, path))
    game.fetch({path for _, _, path in found})
    out = []
    for i, e, path in found:
        loc, m, sc = game.transform(level, i)
        mid, half = game.mesh_info(path)[0] or ((0, 0, 0), (0, 0, 0))
        names.append([path.rsplit("/", 1)[1], level.exports[e["outer"] - 1]["name"] if e["outer"] > 0 else "", ""])
        for t in instances(level.data(i)):
            d = apply(m, (t[12] * sc[0], t[13] * sc[1], t[14] * sc[2]))
            wide, high = math.hypot(*t[0:3]) * sc[0], math.hypot(*t[8:11]) * sc[2]
            out.append((loc[0] + d[0], loc[1] + d[1], loc[2] + d[2], len(names),
                        2 * max(half[0], half[1]) * wide, (mid[2] + half[2]) * high))
    return out


HOUSE = re.compile(r"mbdmd_|co_bpi_bd_|objmd_church|objmd_hall|obpmd_palace_a_|objmd_desert_palace$")


def houses(level, game, names):
    """the buildings the level draws (main.lua's M.HOUSE_NAMES and sizes)"""
    found = []
    for i, e in enumerate(level.exports):
        if level.cls(e) != "StaticMeshComponent":
            continue
        pr, path = game.full(level, i)
        n = path.rsplit("/", 1)[1].lower() if path else ""
        if not HOUSE.match(n) or "_add_" in n or "church_a_room" in n:
            continue
        actor = level.props(e["outer"] - 1) if e["outer"] > 0 else {}
        if pr.get("bVisible") is False or pr.get("bHiddenInGame") or actor.get("bHidden"):
            continue
        found.append((i, e, path))
    game.fetch({path for _, _, path in found})
    out = []
    for i, e, path in found:
        box = game.mesh_info(path)[0]
        if not box:
            continue
        loc, m, sc = game.transform(level, i)
        m = rotmat(0.0, ld.yaw_of(m), 0.0)
        d = apply(m, tuple(box[0][k] * sc[k] for k in range(3)))
        ux, uy, _ = apply(m, (1.0, 0.0, 0.0))
        hx, hy, hz = (abs(box[1][k] * sc[k]) for k in range(3))
        if 2 * max(hx, hy) < 300 or 2 * min(hx, hy) < 150 or 2 * hz < 250:
            continue
        names.append([path.rsplit("/", 1)[1], level.exports[e["outer"] - 1]["name"] if e["outer"] > 0 else "", ""])
        out.append((loc[0] + d[0], loc[1] + d[1], loc[2] + d[2] - hz, loc[2] + d[2] + hz, ux, uy, hx, hy, len(names)))
    return out


class Game:
    """the game's packages, taken from the pak as they are needed, and what their objects are
    with what they inherit"""

    def __init__(self, pak, work):
        self.pak, self.work = script("pak").Pak(pak), work
        self.packages, self.merged = {}, {}

    def file(self, name):
        """a file of the pak in the work folder"""
        path = os.path.join(self.work, *name.split("/"))
        return path if os.path.exists(path) else self.pak.unpack(name, self.work)

    def level(self, name):
        """an area level's .umap, by its name"""
        found = [f for f in self.pak.files if f.endswith("/%s.umap" % name)]
        if len(found) != 1:
            sys.exit("%d levels are named %s" % (len(found), name))
        self.file(found[0][:-len(".umap")] + ".uexp")
        return self.file(found[0])

    def fetch(self, paths):
        for path in paths:
            if path.startswith("/Game/"):
                for ext in (".uasset", ".uexp", ".ubulk"):
                    name = "Octopath_Traveler/Content/" + path[len("/Game/"):] + ext
                    if name in self.pak.files:
                        self.file(name)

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
        """export i's properties over its template's, and its mesh's package; "_material" and
        "_physical" among them: the packages of its first drawn material and of its own
        physical material, where it names them"""
        key = (id(pkg), i)
        if key not in self.merged:
            own = dict(pkg.props(i))
            sm = own.get("StaticMesh")
            mesh = import_package(pkg, sm[1]) if isinstance(sm, tuple) and sm[0] == "ref" else None
            first = (own.get("OverrideMaterials") or [None])[0]
            body = own.get("BodyInstance")
            for k, r in (("_material", first),
                         ("_physical", body.get("PhysMaterialOverride") if isinstance(body, dict) else None)):
                path = import_package(pkg, r[1]) if isinstance(r, tuple) and r[0] == "ref" else None
                if path:
                    own[k] = path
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

    def mesh_info(self, path):
        """a mesh's bounds (their middle, half their size) and the packages of its body's
        physical material and of its first drawn one"""
        p, bounds, phys, first = self.package(path), None, None, None
        for i, e in enumerate(p.exports if p else []):
            c = p.cls(e)
            if c == "BodySetup":
                r = p.props(i).get("PhysMaterial")
                phys = import_package(p, r[1]) if isinstance(r, tuple) and r[0] == "ref" else None
            elif c == "StaticMesh":
                pr = p.props(i)
                b = pr.get("ExtendedBounds")
                if isinstance(b, dict) and "Origin" in b and "BoxExtent" in b:
                    bounds = (b["Origin"], b["BoxExtent"])
                m = (pr.get("StaticMaterials") or [None])[0]
                r = m.get("MaterialInterface") if isinstance(m, dict) else None
                first = import_package(p, r[1]) if isinstance(r, tuple) and r[0] == "ref" else None
        return bounds, phys, first

    def material(self, path):
        """a drawn material's physical material's package and its parent's, by itself"""
        p = self.package(path)
        for i, e in enumerate(p.exports if p else []):
            if p.cls(e) in ("Material", "MaterialInstanceConstant"):
                pr = p.props(i)
                return tuple(import_package(p, r[1]) if isinstance(r, tuple) and r[0] == "ref" else None
                             for r in (pr.get("PhysMaterial"), pr.get("Parent")))
        return None, None

    def fetch_materials(self, paths):
        """drawn materials and what they inherit from"""
        todo = set(paths)
        for _ in range(8):
            self.fetch(todo)
            todo = {self.material(q)[1] for q in todo} - {None}
            if not todo:
                break

    def physical(self, path):
        """the name of a drawn material's physical material: its own or its parent's"""
        for _ in range(8):
            if not path:
                break
            phys, path = self.material(path)
            if phys:
                return phys.rsplit("/", 1)[1]
        return "DefaultPhysicalMaterial"

    def transform(self, pkg, ci, depth=0):
        """a component's place, turn (rotmat) and size in the level"""
        d = self.full(pkg, ci)[0]
        att = d.get("AttachParent")
        up = att and att[0] == "ref" and att[1] > 0 and depth < 8
        return ld.place(d, self.transform(pkg, att[1] - 1, depth + 1) if up else None)


def main():
    args, opts = sys.argv[1:], {}
    if "--work" in args:
        i = args.index("--work")
        opts["--work"] = args[i + 1]
        del args[i:i + 2]
    if len(args) != 3:
        sys.exit(__doc__)
    umap, pak, out = args
    game = Game(pak, opts.get("--work") or os.path.join(os.path.dirname(os.path.abspath(out)), "assets"))
    level = ld.Package(umap if os.path.exists(umap) else game.level(umap))
    game.fetch_templates(level)

    # what the level places: meshes (with their package) and the collision Blueprints
    comps, packages, names, drawn = [], set(), [], {}
    for i, e in enumerate(level.exports):
        c = level.cls(e)
        if c == "StaticMeshComponent" or c.endswith("InstancedStaticMeshComponent"):
            pr, path = game.full(level, i)
            flags = body_flags(pr.get("BodyInstance"))
            if not (path and flags):
                continue
            tf = game.transform(level, i)
            names.append([path.rsplit("/", 1)[1], level.exports[e["outer"] - 1]["name"] if e["outer"] > 0 else "", ""])
            drawn[len(names)] = (path, pr.get("_physical"), pr.get("_material"))
            if c == "StaticMeshComponent":
                comps.append((path, flags, tf, None, len(names)))
            else:
                comps += [(path, flags, tf, m, len(names)) for m in instances(level.data(i))]
            packages.add(path)
        elif c.startswith("KSMapEditorBP") and c.endswith("_Collision_C"):   # (F_Plain_1_1's: KSMapEditorBP2_)
            path = import_package(level, e["class"])
            if path:
                rc = ld.root(level, i)
                tf = game.transform(level, rc) if rc is not None else ld.place({})
                names.append(["", e["name"], "DefaultPhysicalMaterial"])
                comps.append(("BP:" + path, 1 | 2 | 4, tf, None, len(names)))
                packages.add(path)
    game.fetch(packages)

    # what a ray learns of them: the physical material, the drawn bounds
    info = {path: game.mesh_info(path) for path, _, _ in drawn.values()}
    game.fetch_materials({m or info[path][2] for path, _, m in drawn.values()} - {None})
    for k, (path, own, mat) in drawn.items():
        body = own or info[path][1]
        names[k - 1][2] = body.rsplit("/", 1)[1] if body else game.physical(mat or info[path][2])

    solids = []

    def add(pts, flags, who=None):
        pl = planes(pts)
        if not pl:
            return
        xs, ys, zs = [p[0] for p in pts], [p[1] for p in pts], [p[2] for p in pts]
        solids.append((flags, (min(xs), max(xs), min(ys), max(ys), min(zs), max(zs)), pl, who))

    def add_plate(a, b, c, flags, who):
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
        solids.append((flags | 8, (lo[0], hi[0], lo[1], hi[1], lo[2], hi[2]), pl, who))

    sides = [(math.cos(k * math.pi / 6), math.sin(k * math.pi / 6)) for k in range(12)]

    def add_round(cen, turn, r, half, w, flags, who):
        """a capsule upright on its own z, half as long as `half` with its round ends (None: a
        ball), as a body with twelve sides whose ends slant in two steps. It stays round whatever
        its component's size (the engine: the greater of x and y for a capsule's radius, z for
        its length; the least of all three for a ball's). Until 2026-12-23 it was its box, and
        at its corners a gap came out too narrow: in Flammhuld (T_Snow_L_A) a hidden item lies
        behind a barrel, 100 between that and a fence, in the box 80"""
        o = w(cen)
        ax = [[a - b for a, b in zip(w(tuple(c + t for c, t in zip(cen, row))), o)] for row in turn]
        size = [math.sqrt(sum(a * a for a in v)) for v in ax]
        if min(size) < 1e-4:
            return
        ux, uy, uz = ([a / ln for a in v] for v, ln in zip(ax, size))
        top = half * size[2] if half else r * min(size)
        rad = min(r * max(size[:2]), top) if half else top
        f = rad * 0.983   # (to its sides: as much inside the circle as their corners are out of it)
        end = [(f, top - rad), (f * 0.7071, top - rad + rad * 0.7071), (0.0, top)]
        pl = []
        for c, s in sides:
            out = [c * a + s * b for a, b in zip(ux, uy)]
            pl.append((*out, sum(a * b for a, b in zip(out, o)) + f))
            for (r0, h0), (r1, h1) in zip(end, end[1:]):
                ln = math.hypot(h1 - h0, r0 - r1)
                a, b = (h1 - h0) / ln, (r0 - r1) / ln
                for up in (b, -b):
                    n = [a * p + up * q for p, q in zip(out, uz)]
                    pl.append((*n, sum(p * q for p, q in zip(n, o)) + a * r0 + b * h0))
        b = []
        for k in range(3):
            e = abs(uz[k]) * (top - rad) + rad * 1.018
            b += [o[k] - e, o[k] + e]
        solids.append((flags, tuple(b), pl, who))

    def body_elements(p, i):
        """what BodySetup i of a package is made of: its simple collision's convexes ("c",
        corners), boxes ("b", middle, turn, half sizes), capsules and balls ("r", middle, turn,
        radius, half the length), or its triangles ("t")"""
        pr, els = p.props(i), []
        if no_collision(pr.get("DefaultInstance")):
            return els
        # (complex as simple: the game goes by the mesh's triangles, not these hulls -- a
        # bridge's end pieces, filled, stood as a ridge up to 344 high where a walk in the
        # game crossed the bridge flat, the Höhle der Echsenmenschen, D_Desert_2_1)
        if pr.get("CollisionTraceFlag") == "CTF_UseComplexAsSimple":
            return [("t", tri) for tri in triangles(p.data(i))]
        ag = pr.get("AggGeom", {}) or {}
        for ce in ag.get("ConvexElems", []):
            vs = hull_corners(ce)
            if vs:
                els.append(("c", vs))
        for be in ag.get("BoxElems", []):
            els.append(("b", (tuple(be.get("Center", (0, 0, 0))), tuple(be.get("Rotation", (0, 0, 0))),
                              be.get("X", 0) / 2, be.get("Y", 0) / 2, be.get("Z", 0) / 2)))
        for se in ag.get("SphylElems", []):
            r, ln = se.get("Radius", 0), se.get("Length", 0)
            els.append(("r", (tuple(se.get("Center", (0, 0, 0))), tuple(se.get("Rotation", (0, 0, 0))), r, ln / 2 + r)))
        for se in ag.get("SphereElems", []):
            els.append(("r", (tuple(se.get("Center", (0, 0, 0))), (0, 0, 0), se.get("Radius", 0), None)))
        return els

    # a mesh's: its BodySetup's
    geo = {}

    def mesh_elements(path):
        if path not in geo:
            p = game.package(path)
            geo[path] = [el for i, e in enumerate(p.exports if p else []) if p.cls(e) == "BodySetup"
                         for el in body_elements(p, i)]
        return geo[path]

    nmesh = nbox = ntri = 0

    def put(els, w, flags, who):
        """a body's elements, each corner put into the level by w"""
        nonlocal nmesh, ntri
        for kind, el in els:
            if kind == "t":
                add_plate(*(w(v) for v in el), flags, who)
                ntri += 1
                continue
            if kind == "c":
                add([w(v) for v in el], flags, who)
            elif kind == "r":
                cen, brot, r, half = el
                add_round(cen, rotmat(*brot), r, half, w, flags, who)
            else:
                cen, brot, hx, hy, hz = el
                add([w(v) for v in box_corners(cen, rotmat(*brot), hx, hy, hz)], flags, who)
            nmesh += 1

    reach = {}   # (each component's drawn bounds)
    for path, flags, (loc, m, sc), inst, who in comps:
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
                c, bm, bs = ld.place(pr, (loc, m, sc))
                add(box_corners(c, bm, *(a * b for a, b in zip(be, bs))), flags, who)
                nbox += 1
            continue

        def w(v):
            if inst:   # (one of many: its own matrix first)
                v = tuple(v[0] * inst[k] + v[1] * inst[4 + k] + v[2] * inst[8 + k] + inst[12 + k] for k in range(3))
            d = apply(m, (v[0] * sc[0], v[1] * sc[1], v[2] * sc[2]))
            return (loc[0] + d[0], loc[1] + d[1], loc[2] + d[2])
        if info[path][0]:
            pts = [w(v) for v in box_corners(info[path][0][0], rotmat(0, 0, 0), *info[path][0][1])]
            r = reach.setdefault(who, [math.inf, -math.inf] * 3)
            for k in range(3):
                r[2 * k] = min(r[2 * k], *(p[k] for p in pts))
                r[2 * k + 1] = max(r[2 * k + 1], *(p[k] for p in pts))
        put(mesh_elements(path), w, flags, who)

    # bodies the level itself holds: a road mesh bent along a spline has its own, and each
    # piece of the level's BSP (its triangles)
    held = {"SplineMeshComponent": "BodySetup", "ControlPointMeshComponent": "BodySetup",
            "ModelComponent": "ModelBodySetup"}
    for i, e in enumerate(level.exports):
        key = held.get(level.cls(e))
        r = level.props(i).get(key) if key else None
        if not (r and r[0] == "ref" and r[1] > 0):
            continue
        pr, path = game.full(level, i)
        els, flags = body_elements(level, r[1] - 1), body_flags(pr.get("BodyInstance"))
        if not (els and flags):
            continue
        tf = game.transform(level, i)
        names.append([path.rsplit("/", 1)[1] if path else "", level.exports[e["outer"] - 1]["name"] if path else "",
                      "DefaultPhysicalMaterial"])
        put(els, lambda v: ld.place({"RelativeLocation": v}, tf)[0], flags, len(names))

    # the terrain
    terrain, lands = [], {}
    for i, e in enumerate(level.exports):
        c = level.cls(e)
        if c not in ("LandscapeHeightfieldCollisionComponent", "LandscapeMeshCollisionComponent"):
            continue
        land = level.props(e["outer"] - 1) if e["outer"] > 0 else {}
        if no_collision(land.get("BodyInstance")):
            continue
        loc, m, sc = game.transform(level, i)
        if e["outer"] not in lands:
            r = land.get("LandscapeMaterial")
            path = import_package(level, r[1]) if isinstance(r, tuple) and r[0] == "ref" else None
            names.append(["", level.exports[e["outer"] - 1]["name"] if e["outer"] > 0 else "",
                          path.rsplit("/", 1)[1] if path else "DefaultPhysicalMaterial"])
            lands[e["outer"]] = len(names)
        if c == "LandscapeMeshCollisionComponent":
            put([("t", t) for t in triangles(level.data(i))],
                lambda v: ld.place({"RelativeLocation": v}, (loc, m, sc))[0], 3, lands[e["outer"]])
            continue
        f = heightfield(level.data(i))
        if f:
            a, b = tuple(k * sc[0] for k in m[0][:2]), tuple(k * sc[1] for k in m[1][:2])
            terrain.append((*loc, *a, *b, sc[2] / 128.0, *f, lands[e["outer"]]))

    wood, built = trees(level, game, names), houses(level, game, names)

    # blocking volumes: the capsule's profile only
    nvol = 0
    for i, e in enumerate(level.exports):
        if level.cls(e) != "BlockingVolume":
            continue
        rc = ld.root(level, i)
        if rc is None:
            continue
        loc, m, sc = game.transform(level, rc)
        body = level.props(rc).get("BrushBodySetup")
        if not (body and body[0] == "ref" and body[1] > 0):
            continue
        agg = level.props(body[1] - 1).get("AggGeom", {})
        for ce in (agg.get("ConvexElems", []) if isinstance(agg, dict) else []):
            pts = []
            for v in hull_corners(ce):
                d = apply(m, (v[0] * sc[0], v[1] * sc[1], v[2] * sc[2]))
                pts.append((loc[0] + d[0], loc[1] + d[1], loc[2] + d[2]))
            if pts:
                add(pts, 2)
                nvol += 1

    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write("-- %s's collision, written by scripts/level-collision.py (game data: not for the repository)\n"
                % os.path.splitext(os.path.basename(umap))[0])
        f.write("return {\n")
        for flags, b, pl, who in solids:
            f.write("{%d,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,{%s}%s},\n"
                    % (flags, *b, ",".join("%.5f,%.5f,%.5f,%.2f" % q for q in pl), ",%d" % who if who else ""))
        if terrain:
            f.write("terrain={\n")
            for q in terrain:
                f.write("{%.2f,%.2f,%.2f,%.5f,%.5f,%.5f,%.5f,%.6f,%d,%d,{%s},%d},\n" % (*q[:10], ",".join(map(str, q[10])), q[11]))
            f.write("},\n")
        if wood:
            f.write("trees={\n%s},\n" % "".join("{%.0f,%.0f,%.0f,%d,%.0f,%.0f},\n" % t for t in wood))
        if built:
            f.write("houses={\n%s},\n" % "".join("{%.0f,%.0f,%.0f,%.0f,%.5f,%.5f,%.0f,%.0f,%d},\n" % t for t in built))
        f.write("names={\n")
        for k, n in enumerate(names, 1):
            r = reach.get(k)
            box = ",%.1f,%.1f,%.1f,%.1f" % (r[4], r[5], (r[1] - r[0]) / 2, (r[3] - r[2]) / 2) if r else ""
            f.write("{%s%s},\n" % (",".join(ld.lua_str(x) for x in n), box))
        f.write("}\n")
        f.write("}\n")
    print("%d solids: %d mesh elements, %d triangles, %d fence boxes, %d volume pieces; %d terrain fields; %d trees; %d buildings -> %s"
          % (len(solids), nmesh, ntri, nbox, nvol, len(terrain), len(wood), len(built), out))


if __name__ == "__main__":
    main()
