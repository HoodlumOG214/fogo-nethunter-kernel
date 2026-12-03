#!/usr/bin/env python3
"""Dump exported-symbol CRCs from a raw arm64 kernel Image (the 'kernel' section
that `magiskboot unpack boot.img` produces).

Output format matches Module.symvers' first two columns: 0xCRC<TAB>symbol

Why: the phone's vendor modules (wlan, camera, audio...) were built against the
stock kernel. With CONFIG_MODVERSIONS they refuse to load if any symbol CRC they
import differs. Comparing these stock CRCs with the new build's Module.symvers
proves the custom kernel is ABI-compatible before you ever flash it.

Tuned for 5.4.302-moto (fogo): kernel text base 0xffffffc010080000 and 24-byte
__ksymtab entries (value, name, namespace). Other kernels may need BASE changed.

usage: stockcrc.py <kernel-Image> > stock.crc
"""
import struct
import sys

BASE = 0xFFFFFFC010080000

img = open(sys.argv[1], "rb").read()
N = len(img)


def cstr(va):
    o = va - BASE
    if o < 0 or o >= N:
        return None
    e = img.find(b"\0", o, o + 200)
    if e < 0:
        return None
    try:
        return img[o:e].decode()
    except UnicodeDecodeError:
        return None


def ent(o):
    return struct.unpack_from("<QQQ", img, o)


def valid(o):
    v, n, _ = ent(o)
    if not (BASE <= v < BASE + N + 0x4000000 and BASE <= n < BASE + N):
        return False
    s = cstr(n)
    return bool(s) and s.isprintable()


# find runs of >500 consecutive plausible ksymtab entries
runs = []
o = 0
while o < N - 24:
    if valid(o):
        start, count = o, 0
        while o < N - 24 and valid(o):
            o += 24
            count += 1
        if count > 500:
            runs.append((start, count))
    else:
        o += 8

if not runs:
    sys.exit("no __ksymtab found (wrong BASE for this kernel?)")
print("ksymtab runs:", runs, file=sys.stderr)

ks, kc = runs[0]
names = [cstr(ent(ks + 24 * i)[1]) for i in range(kc)]
crc_start = ks + 24 * kc  # __kcrctab follows the symbol table in this layout
crcs = struct.unpack_from("<%dI" % kc, img, crc_start)
print("symbols:", kc, "crc table @", hex(crc_start), file=sys.stderr)
for name, crc in zip(names, crcs):
    print("0x%08x\t%s" % (crc, name))
