"""Who and what the game places in its levels: people, chests, hidden items, event boxes.

The level files (scripts/level-dump.py) hold none of them. As a level loads, the game reads
them from two of its tables: PlacementInfoList (a level's labels) and PlacementInfoData (a row
for each label: where it stands, from which story flag to which, its events and path actions).

    python -I -X utf8 scripts/placements.py "<game>/.../Paks/...pak" [level ...] [type=2] [all]

prints a line for each, its fields between tabs: level, label, x, y, z, the way it faces
(SpawnDir), its type (PlacementType: 1 a person, 2 a chest, TrsrBx_..., or a hidden item,
HdnPnt_..., 3 an event box); with "all" the row's other values, too, where there are any.
Without a level: every level's. Example, scripts/router-sim/chests.lua's list:

    python -I -X utf8 scripts/placements.py "<pak>" type=2 > places.tsv

Any other table of the game reads the same way: rows(). What comes out is game data: keep it
out of the repository.
"""
import importlib.util
import os
import re
import struct
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TABLES = "Character/Database/"


def script(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), os.path.join(HERE, name + ".py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def rows(ld, path):
    """a cooked DataTable's rows (UE 4.18): [(name, {field: value})]"""
    pkg = ld.Package(path)
    for i, ex in enumerate(pkg.exports):
        if pkg.cls(ex) != "DataTable":
            continue
        b = pkg.data(i)
        pr = ld.Props(pkg, b)
        o = pr.read(0, len(b))[1] + 4
        n, = struct.unpack_from("<i", b, o)
        o, out = o + 4, []
        for _ in range(n):
            name, o = pr.fname(o)
            d, o = pr.read(o, len(b))
            # (a Blueprint's struct: its fields end in a number and an id)
            out.append((name, {re.sub(r"_\d+_[0-9A-F]{32}$", "", k): v for k, v in d.items()}))
        return out
    raise ValueError("no DataTable in %s" % path)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    opts = [a for a in sys.argv[2:] if a == "all" or a.startswith("type=")]
    want = [a for a in sys.argv[2:] if a not in opts]
    kinds = {int(a[5:]) for a in opts if a != "all"}
    ld, pak = script("level-dump"), script("pak").Pak(sys.argv[1])
    with tempfile.TemporaryDirectory() as work:
        def table(name):
            files = [f for f in pak.files if (TABLES + name + ".") in f]
            paths = [pak.unpack(f, work) for f in files]
            return rows(ld, next(p for p in paths if p.endswith(".uasset")))
        levels, data = table("PlacementInfoList"), dict(table("PlacementInfoData"))
    for level, row in levels:
        if want and level not in want:
            continue
        for label in next((v for v in row.values() if isinstance(v, list)), []):
            d = data.get(label)
            if not d or (kinds and d.get("PlacementType") not in kinds):
                continue
            line = [level, label] + ["%g" % d.get("SpawnPos" + c, 0) for c in "XYZ"]
            line += [str(d.get("SpawnDir", 0)), str(d.get("PlacementType"))]
            if "all" in opts:
                line += ["%s=%s" % (k, v) for k, v in d.items() if v not in (0, "", "None", "-1", None, [])
                         and not re.match("SpawnPos|SpawnDir|PlacementType", k)]
            print("\t".join(line))


if __name__ == "__main__":
    main()
