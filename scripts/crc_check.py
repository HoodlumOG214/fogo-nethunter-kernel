#!/usr/bin/env python3
"""CRC gate for a custom kernel build.

Two modes:

  crc_check.py symvers <stock.crc> <Module.symvers>
      Compare every symbol the stock kernel exports with the new build.
      Exit 1 if any stock symbol changed CRC or disappeared (vendor modules
      importing it would fail to load: "disagrees about version of symbol").

  crc_check.py modules <Module.symvers> <file.ko>...
      Check that every symbol each .ko imports (its __versions table) exists
      in Module.symvers with the same CRC. Use it for the modules you ship and
      for out-of-tree drivers (e.g. rtl8812au) built against the tree.
"""
import struct
import sys


def read_symvers(path):
    out = {}
    for line in open(path):
        f = line.split("\t")
        if len(f) >= 2:
            out[f[1].strip()] = int(f[0], 16)
    return out


def read_crcfile(path):
    out = {}
    for line in open(path):
        p = line.split()
        if len(p) >= 2:
            out[p[1]] = int(p[0], 16)
    return out


def ko_versions(path):
    d = open(path, "rb").read()
    shoff = struct.unpack_from("<Q", d, 0x28)[0]
    shentsize, shnum, shstrndx = struct.unpack_from("<HHH", d, 0x3A)
    secs = [struct.unpack_from("<IIQQQQIIQQ", d, shoff + i * shentsize) for i in range(shnum)]
    stro = secs[shstrndx][4]
    for s in secs:
        name = d[stro + s[0]:d.index(b"\0", stro + s[0])].decode()
        if name == "__versions":
            off, size = s[4], s[5]
            for i in range(0, size, 64):
                crc = struct.unpack_from("<Q", d, off + i)[0]
                sym = d[off + i + 8:off + i + 64].split(b"\0")[0].decode()
                yield sym, crc


def mode_symvers(stock_path, symvers_path):
    stock = read_crcfile(stock_path)
    new = read_symvers(symvers_path)
    same = sum(1 for k, v in stock.items() if new.get(k) == v)
    changed = [k for k, v in stock.items() if k in new and new[k] != v]
    missing = [k for k in stock if k not in new]
    added = len(set(new) - set(stock))
    print(f"stock={len(stock)} identical={same} changed={len(changed)} "
          f"missing={len(missing)} added={added}")
    for k in changed[:40]:
        print("CHANGED", k)
    for k in missing[:40]:
        print("MISSING", k)
    return 1 if (changed or missing) else 0


def mode_modules(symvers_path, kos):
    sym = read_symvers(symvers_path)
    total = bad = miss = 0
    for ko in kos:
        for name, crc in ko_versions(ko):
            total += 1
            if name not in sym:
                miss += 1
                print("MISSING", ko.rsplit("/", 1)[-1], name)
            elif sym[name] != crc:
                bad += 1
                print("DRIFT", ko.rsplit("/", 1)[-1], name, hex(crc), hex(sym[name]))
    print(f"imports checked={total} drift={bad} missing={miss}")
    return 1 if (bad or miss) else 0


if __name__ == "__main__":
    if len(sys.argv) >= 4 and sys.argv[1] == "symvers":
        sys.exit(mode_symvers(sys.argv[2], sys.argv[3]))
    if len(sys.argv) >= 4 and sys.argv[1] == "modules":
        sys.exit(mode_modules(sys.argv[2], sys.argv[3:]))
    sys.exit(__doc__)
