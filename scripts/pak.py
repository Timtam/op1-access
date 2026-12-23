"""The game's pak file, read directly: its list, and files out of it.

repak goes through the pak's whole index again for every file it takes out, over a second
each; an area level's collision needs hundreds (scripts/level-collision.py: three minutes for
Leismühl, 2026-12-23). Here the index (107,000 files) is read once, in under a second.

Octopath Traveler's pak (UE 4.18): version 4, its index and its files not encrypted, the files
in zlib blocks. Written for that one; anything else is refused.

Usage:
    python -I scripts/pak.py "<game>/Octopath_Traveler/Content/Paks/<pak>.pak" list [text]
    python -I scripts/pak.py "<pak>" unpack <dir> <path> ...
A path is a file as "list" shows it, or a part of it: every file whose path holds it is taken
out ("Level/Area/Plain/T_Plain_S." = that level's .umap and .uexp), under its own path in
<dir>. What comes out is game data: keep it out of the repository.
"""
import hashlib
import os
import struct
import sys
import zlib

MAGIC = 0x5A6F12E1


class Pak:
    def __init__(self, path):
        self.f = open(path, "rb")
        self.f.seek(-44, os.SEEK_END)   # the footer: magic, version, the index's place and hash
        magic, version, at, size, sha = struct.unpack("<IIqq20s", self.f.read())
        if magic != MAGIC or version != 4:
            raise ValueError("not a pak of version 4: %s" % path)
        self.f.seek(at)
        idx = self.f.read(size)
        if hashlib.sha1(idx).digest() != sha:
            raise ValueError("the pak's index is damaged, or encrypted: %s" % path)
        self.files, o = {}, 0   # path -> (offset, size there, size, method, zlib blocks, hash)

        def text(o):
            n, = struct.unpack_from("<i", idx, o)
            if n < 0:
                return idx[o + 4:o + 2 - 2 * n].decode("utf-16le"), o + 4 - 2 * n
            return idx[o + 4:o + 3 + n].decode("latin-1"), o + 4 + n
        _mount, o = text(o)
        count, = struct.unpack_from("<i", idx, o)
        o += 4
        for _ in range(count):
            name, o = text(o)
            offset, stored, whole, method, sha = struct.unpack_from("<qqqi20s", idx, o)
            o += 48
            blocks = ()
            if method:
                n, = struct.unpack_from("<i", idx, o)
                blocks = struct.unpack_from("<%dq" % (2 * n), idx, o + 4)
                o += 4 + 16 * n
            encrypted, _block = struct.unpack_from("<BI", idx, o)
            o += 5
            if encrypted or method not in (0, 1):
                raise ValueError("%s: encrypted, or not zlib" % name)
            self.files[name] = (offset, stored, whole, method, blocks, sha)

    def read(self, name):
        """a file's bytes"""
        offset, stored, whole, method, blocks, sha = self.files[name]
        if method:   # (blocks: from, to, from, to ... in the pak)
            parts = []
            for a, b in zip(blocks[::2], blocks[1::2]):
                self.f.seek(a)
                parts.append(self.f.read(b - a))
            raw = b"".join(parts)
            data = b"".join(zlib.decompress(p) for p in parts)
        else:        # (after the entry's own copy: 53 bytes)
            self.f.seek(offset + 53)
            raw = data = self.f.read(stored)
        if hashlib.sha1(raw).digest() != sha or len(data) != whole:
            raise ValueError("%s: damaged in the pak" % name)
        return data

    def unpack(self, name, folder):
        """a file into folder, under its own path; only ever whole there, so that another
        process waiting for it never reads half of it"""
        path = os.path.join(folder, *name.split("/"))
        os.makedirs(os.path.dirname(path), exist_ok=True)
        tmp = "%s.%d.part" % (path, os.getpid())
        with open(tmp, "wb") as f:
            f.write(self.read(name))
        try:
            os.replace(tmp, path)
        except PermissionError:   # (the other process has it open: it is there already)
            os.remove(tmp)
            if not os.path.exists(path):
                raise
        return path


def main():
    args = sys.argv[1:]
    if len(args) < 2 or args[1] not in ("list", "unpack") or (args[1] == "unpack" and len(args) < 4):
        sys.exit(__doc__)
    pak = Pak(args[0])
    if args[1] == "list":
        want = args[2] if len(args) > 2 else ""
        for name in pak.files:
            if want in name:
                print(name)
        return
    names = [n for n in pak.files if any(w in n for w in args[3:])]
    if not names:
        sys.exit("no such file in the pak")
    for name in names:
        print(pak.unpack(name, args[2]))


if __name__ == "__main__":
    main()
