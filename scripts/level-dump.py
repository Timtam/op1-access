"""What a level holds where: blocking volumes, bridges, triggers -- for debugging the walker.

The game's invisible walls are BlockingVolume actors in the cooked area levels: convex
"Box brushes" the router's channel-0 traces don't see (only the character's own collision
does). On the path to the Maiya caves (F_Sea_1_1) they fill the water from z -475 to 1525,
and the bridge's deck is four thin ones (z 425..507). This lists them in world coordinates,
next to the actors (static meshes, blueprints) with their positions.

1. Take a level out of the game's pak, both its files:
       python -I scripts/pak.py "<game>/.../Paks/...pak" unpack <out> Level/Area/Sea/F_Sea_1_1.
2. python -I -X utf8 scripts/level-dump.py <out>/.../F_Sea_1_1.umap volumes
       ... classes              how many exports of each class
       ... volumes              blocking volumes: actor, then each convex in world x/y/z
       ... actors [text]        actors with class, mesh, location, yaw, scale (filtered)
       ... passages             its exits, for scripts/router-sim/via.lua
       ... doors                its house doors, as options for route.lua and compare.lua

UE 4.18 unversioned cooked packages (as scripts/level-links.py): the summary, name map,
imports and exports, then each export's tagged properties. Transforms: the root
component's RelativeLocation/Rotation/Scale3D, turned, sized and moved with its parents'
(place, transform). A volume's shape: its BrushComponent's BrushBodySetup -> AggGeom ->
ConvexElems -> VertexData (local space).
"""
import math
import os
import struct
import sys
from collections import Counter

BIN = {"Vector": "<3f", "Rotator": "<3f", "Vector2D": "<2f", "Quat": "<4f", "IntPoint": "<2i",
       "LinearColor": "<4f", "Color": "<4B", "Guid": "<4I", "Vector4": "<4f", "IntVector": "<3i"}


class Package:
    def __init__(self, umap):
        self.h = open(umap, "rb").read()
        uexp = os.path.splitext(umap)[0] + ".uexp"   # (a .umap or a .uasset)
        self.e = open(uexp, "rb").read() if os.path.exists(uexp) else b""
        b, self.o = self.h, 0
        assert self.i32() == -1641380927, "not a package"  # 0x9E2A83C1
        legacy = self.i32()
        if legacy != -4:
            self.i32()
        ver = self.i32() or 516  # unversioned: the engine's own, 4.18
        self.i32()
        if legacy <= -2:
            n = self.i32()
            self.o += n * 8 if legacy == -2 else n * 20
        self.total = self.i32()
        self.fstr()
        self.i32()
        name_count, name_off = self.i32(), self.i32()
        self.i32(), self.i32()  # gatherable text
        exp_count, exp_off = self.i32(), self.i32()
        imp_count, imp_off = self.i32(), self.i32()
        self.o = name_off
        self.names = []
        for _ in range(name_count):
            self.names.append(self.fstr())
            if ver >= 504:
                self.o += 4  # name hashes
        self.o = imp_off
        self.imports = []
        for _ in range(imp_count):
            self.fn()  # class package
            cls = self.fn()
            outer = self.i32()
            self.imports.append({"class": cls, "outer": outer, "name": self.fn()})
        self.o = exp_off
        self.exports = []
        for _ in range(exp_count):
            ci, _si = self.i32(), self.i32()
            template = self.i32() if ver >= 508 else 0  # (what it takes its unsaved properties from)
            outer, name = self.i32(), self.fn()
            self.i32()  # flags
            if ver >= 511:
                size, off = self.i64(), self.i64()
            else:
                size, off = self.i32(), self.i32()
            self.o += 12 + 16 + 4
            if ver >= 365:
                self.o += 4
            if ver >= 485:
                self.o += 4
            if ver >= 507:
                self.o += 20
            self.exports.append({"class": ci, "outer": outer, "name": name, "size": size, "off": off,
                                 "template": template})

    # header readers
    def i32(self):
        v = struct.unpack_from("<i", self.h, self.o)[0]
        self.o += 4
        return v

    def i64(self):
        v = struct.unpack_from("<q", self.h, self.o)[0]
        self.o += 8
        return v

    def fstr(self):
        n = self.i32()
        if n == 0:
            return ""
        if n > 0:
            s = self.h[self.o:self.o + n - 1].decode("latin-1")
            self.o += n
            return s
        s = self.h[self.o:self.o + (-n - 1) * 2].decode("utf-16-le")
        self.o += -n * 2
        return s

    def fn(self):
        i, n = self.i32(), self.i32()
        return self.name(i, n)

    def name(self, i, n):
        s = self.names[i] if 0 <= i < len(self.names) else "?%d" % i
        return s if n == 0 else "%s_%d" % (s, n - 1)

    def ref(self, idx):
        if idx > 0:
            return self.exports[idx - 1]["name"]
        if idx < 0:
            return self.imports[-idx - 1]["name"]
        return None

    def cls(self, ex):
        c = ex["class"]
        if c < 0:
            return self.imports[-c - 1]["name"]
        return "export:" + self.exports[c - 1]["name"] if c > 0 else "?"

    def data(self, i):
        """export i's bytes: its tagged properties, then what its class writes itself"""
        ex = self.exports[i]
        off = ex["off"] - self.total
        return self.e[off:off + ex["size"]]

    def props(self, i):
        b = self.data(i)
        try:
            return Props(self, b).read(0, len(b))[0]
        except Exception as err:  # an unknown layout: what was read so far is lost
            return {"_err": str(err)}


class Props:
    def __init__(self, pkg, b):
        self.p, self.b = pkg, b

    def fname(self, o):
        i, n = struct.unpack_from("<ii", self.b, o)
        return self.p.name(i, n), o + 8

    def tag(self, o):
        name, o = self.fname(o)
        if name == "None":
            return None, o
        typ, o = self.fname(o)
        size, aidx = struct.unpack_from("<ii", self.b, o)
        o += 8
        t = {"name": name, "type": typ, "size": size, "aidx": aidx}
        if typ == "StructProperty":
            t["struct"], o = self.fname(o)
            o += 16
        elif typ == "BoolProperty":
            t["bool"] = self.b[o]
            o += 1
        elif typ in ("ByteProperty", "EnumProperty"):
            t["enum"], o = self.fname(o)
        elif typ in ("ArrayProperty", "SetProperty"):
            t["inner"], o = self.fname(o)
        elif typ == "MapProperty":
            t["inner"], o = self.fname(o)
            t["vtype"], o = self.fname(o)
        if self.b[o]:
            o += 16
        return t, o + 1

    def read(self, o, end):
        out = {}
        while o < end:
            t, o = self.tag(o)
            if t is None:
                return out, o
            key = t["name"] if t["aidx"] == 0 else "%s[%d]" % (t["name"], t["aidx"])
            out[key] = self.value(t, o)
            o += t["size"]
        return out, o

    def struct(self, sname, o, end):
        if sname in BIN:
            return struct.unpack_from(BIN[sname], self.b, o), o + struct.calcsize(BIN[sname])
        if sname == "Box":
            v = struct.unpack_from("<6fB", self.b, o)
            return (v[0:3], v[3:6]), o + 25
        return self.read(o, end)

    def value(self, t, o):
        typ, b = t["type"], self.b
        if typ == "BoolProperty":
            return bool(t["bool"])
        if typ == "IntProperty":
            return struct.unpack_from("<i", b, o)[0]
        if typ == "FloatProperty":
            return struct.unpack_from("<f", b, o)[0]
        if typ == "ObjectProperty":
            return ("ref", struct.unpack_from("<i", b, o)[0])
        if typ in ("NameProperty", "EnumProperty"):
            return self.fname(o)[0]
        if typ == "StrProperty":
            n = struct.unpack_from("<i", b, o)[0]
            if n > 0:
                return b[o + 4:o + 4 + n - 1].decode("latin-1")
            if n < 0:
                return b[o + 4:o + 4 + (-n - 1) * 2].decode("utf-16-le")
            return ""
        if typ == "ByteProperty":
            return self.fname(o)[0] if t["size"] == 8 else b[o]
        if typ == "StructProperty":
            return self.struct(t["struct"], o, o + t["size"])[0]
        if typ == "ArrayProperty":
            n = struct.unpack_from("<i", b, o)[0]
            p, end = o + 4, o + t["size"]
            if t["inner"] == "StructProperty":
                it, p = self.tag(p)
                items = []
                for _ in range(n):
                    v, p = self.struct(it["struct"], p, end)
                    items.append(v)
                return items
            if t["inner"] == "ObjectProperty":
                return [("ref", struct.unpack_from("<i", b, p + 4 * k)[0]) for k in range(n)]
            if t["inner"] == "NameProperty":
                return [self.fname(p + 8 * k)[0] for k in range(n)]
            return ("array", t["inner"], n)
        return ("raw", typ, t["size"])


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


def yaw_of(m):
    """a turn's yaw in degrees"""
    return math.degrees(math.atan2(m[0][1], m[0][0]))


def place(d, parent=None):
    """a component's place, turn (rotmat) and size in the world, from its properties d and its
    parent's. A tilted parent takes its parts along: a deck laid as a ramp (F_Cliff_1_2,
    BPI_Deck_A8, 30 degrees) is a dozen flat pieces beside each other, and with the parent's
    yaw alone (until 2026-12-23) they stood as a step two metres high; 50 of the 162 levels
    with chests hold such parts"""
    loc = d.get("RelativeLocation", (0.0, 0.0, 0.0))
    m = rotmat(*d.get("RelativeRotation", (0.0, 0.0, 0.0)))
    sc = d.get("RelativeScale3D", (1.0, 1.0, 1.0))
    if not parent:
        return loc, m, sc
    ploc, pm, psc = parent
    off = apply(pm, tuple(a * b for a, b in zip(loc, psc)))
    return (tuple(a + b for a, b in zip(ploc, off)), tuple(apply(pm, row) for row in m),
            tuple(a * b for a, b in zip(sc, psc)))


def transform(pkg, ci, depth=0):
    """place() of component export ci, with its parents'"""
    d = pkg.props(ci)
    att = d.get("AttachParent")
    up = att and att[0] == "ref" and att[1] > 0 and depth < 8
    return place(d, transform(pkg, att[1] - 1, depth + 1) if up else None)


def root(pkg, ai):
    rc = pkg.props(ai).get("RootComponent")
    return rc[1] - 1 if rc and rc[0] == "ref" and rc[1] > 0 else None


def lua_str(s):
    return '"%s"' % str(s).replace("\\", "\\\\").replace('"', '\\"')


def passages(pkg, level):
    """the level's exits (LevelTrigger_C) as a Lua table for scripts/router-sim/via.lua: the
    actor, its Trigger box (centre, half extents, forward vector), its SpawnPoint, its trigger
    IDs (enum names: an exit leads to the SpawnPoint of the one whose `my` is its `nx`) and
    where it leads (map = m_nNextMapID, mapname = strNextMapName: the level's own name for a
    passage into another part of it)"""
    print("-- %s: its exits (LevelTrigger_C), from scripts/level-dump.py passages" % level)
    print("return { level = %s, exits = {" % lua_str(level))
    for i, e in enumerate(pkg.exports):
        if pkg.cls(e) != "LevelTrigger_C":
            continue
        d = pkg.props(i)
        rc = root(pkg, i)
        loc = transform(pkg, rc)[0] if rc is not None else (0, 0, 0)

        def comp(name):
            r = d.get(name)
            return r[1] - 1 if r and r[0] == "ref" and r[1] > 0 else None

        tb, sp = comp("Trigger"), comp("SpawnPoint")
        parts = ["name = %s" % lua_str(e["name"]), "x = %.1f, y = %.1f, z = %.1f" % loc]
        parts.append("map = %s" % (d.get("m_nNextMapID") if isinstance(d.get("m_nNextMapID"), int) else "nil"))
        parts.append("mapname = %s" % lua_str(d.get("strNextMapName", "")))
        parts.append("area = %s" % lua_str(d.get("strNextAreaName", "")))
        for key, prop in (("my", "MyTriggerID"), ("nx", "NextTriggerID")):
            v = d.get(prop)
            parts.append("%s = %s" % (key, lua_str(str(v).split("::")[-1]) if v is not None else "nil"))
        if tb is not None:
            bl, bm, ws = transform(pkg, tb)
            ext = pkg.props(tb).get("BoxExtent", (32.0, 32.0, 32.0))
            yaw = math.radians(yaw_of(bm))
            parts.append("box = { cx = %.1f, cy = %.1f, cz = %.1f, ex = %.1f, ey = %.1f, ez = %.1f, fx = %.4f, fy = %.4f }"
                         % (bl[0], bl[1], bl[2], ext[0] * ws[0], ext[1] * ws[1], ext[2] * ws[2], math.cos(yaw),
                            math.sin(yaw)))
        if sp is not None:
            parts.append("spawn = { x = %.1f, y = %.1f, z = %.1f }" % transform(pkg, sp)[0])
        missions = d.get("MainMissonData")
        if isinstance(missions, list) and missions:
            # (the story can send the exit elsewhere: NextTriggerID is the enum's index here)
            ms = ["{ nx = %s, label = %s }" % (m.get("NextTriggerID"), lua_str(m.get("ProgressLabel", "")))
                  for m in missions if isinstance(m, dict)]
            parts.append("missions = { %s }" % ", ".join(ms))
        print("  { %s }," % ", ".join(parts))
    print("} }")


def doors(pkg):
    """the level's house doors (HouseEnterTriggerBP_C) as door= options of scripts/router-sim:
    the doorway's middle (the actor's BorderBox, 10.25 in front of it unless the level says
    otherwise), the way in (its forward side), "open" for one without a DoorObj. After its name
    at= the actor's own place, mesh= its DoorObj's; "zone": of the same class, but it only
    switches the light, and the mod leaves it out (M.house_is_zone)"""
    for i, e in enumerate(pkg.exports):
        if pkg.cls(e) != "HouseEnterTriggerBP_C":
            continue
        rc = root(pkg, i)
        if rc is None:
            continue
        d = pkg.props(i)
        parent = transform(pkg, rc)
        off, bb = (10.25, 0.0, 0.0), d.get("BorderBox")
        if bb and bb[0] == "ref" and bb[1] > 0:
            off = pkg.props(bb[1] - 1).get("RelativeLocation", off)
        x, y, z = place({"RelativeLocation": off}, parent)[0]
        yaw = math.radians(yaw_of(parent[1]))
        obj = d.get("DoorObj")
        has = bool(obj and obj[0] == "ref" and obj[1] != 0)
        rm = root(pkg, obj[1] - 1) if has and obj[1] > 0 else None
        print("door=%.0f,%.0f,%.2f,%.2f,%.0f%s  %s  at=%.0f,%.0f,%.0f%s%s" % (
            x, y, math.cos(yaw), math.sin(yaw), z, "" if has else ",open", e["name"], *parent[0],
            " mesh=%.0f,%.0f,%.0f" % transform(pkg, rm)[0] if rm is not None else "",
            " zone" if d.get("ForceHouseOut") and not has else ""))


def main():
    pkg = Package(sys.argv[1])
    cmd = sys.argv[2] if len(sys.argv) > 2 else "classes"
    if cmd == "classes":
        for k, v in Counter(pkg.cls(e) for e in pkg.exports).most_common():
            print(v, k)
    elif cmd == "volumes":
        for i, e in enumerate(pkg.exports):
            if pkg.cls(e) != "BlockingVolume":
                continue
            rc = root(pkg, i)
            if rc is None:
                continue
            loc, m, sc = transform(pkg, rc)
            body = pkg.props(rc).get("BrushBodySetup")
            convex = []
            if body and body[0] == "ref" and body[1] > 0:
                agg = pkg.props(body[1] - 1).get("AggGeom", {})
                convex = agg.get("ConvexElems", []) if isinstance(agg, dict) else []
            print("%s at (%.0f,%.0f,%.0f) yaw %.1f scale (%.2f,%.2f,%.2f): %d convex" % (
                e["name"], loc[0], loc[1], loc[2], yaw_of(m), sc[0], sc[1], sc[2], len(convex)))
            for ce in convex:
                pts = []
                for v in ce.get("VertexData", []) if isinstance(ce, dict) else []:
                    pts.append(place({"RelativeLocation": v}, (loc, m, sc))[0])
                if pts:
                    xs, ys, zs = zip(*pts)
                    print("    %2d verts: x %.0f..%.0f  y %.0f..%.0f  z %.0f..%.0f" % (
                        len(pts), min(xs), max(xs), min(ys), max(ys), min(zs), max(zs)))
    elif cmd == "actors":
        pat = sys.argv[3].lower() if len(sys.argv) > 3 else ""
        for i, e in enumerate(pkg.exports):
            c = pkg.cls(e)
            if not (c == "StaticMeshActor" or c.endswith("_C") or c in ("Landscape", "BlockingVolume")):
                continue
            rc = root(pkg, i)
            mesh, (loc, m, sc) = "", place({})
            if rc is not None:
                sm = pkg.props(rc).get("StaticMesh")
                if sm and sm[0] == "ref":
                    mesh = pkg.ref(sm[1]) or ""
                loc, m, sc = transform(pkg, rc)
            line = "%-26s %-34s %-28s (%.0f,%.0f,%.0f) yaw %.0f scale (%.2f,%.2f,%.2f)" % (
                c, e["name"], mesh, loc[0], loc[1], loc[2], yaw_of(m), sc[0], sc[1], sc[2])
            if pat in line.lower():
                print(line)
    elif cmd == "passages":
        passages(pkg, os.path.splitext(os.path.basename(sys.argv[1]))[0])
    elif cmd == "doors":
        doors(pkg)
    else:
        sys.exit("commands: classes | volumes | actors [text] | passages | doors")


if __name__ == "__main__":
    main()
