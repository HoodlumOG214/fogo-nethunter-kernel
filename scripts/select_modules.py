#!/usr/bin/env python3
"""Pick the NetHunter modules out of a full modules_install and emit a
dependency-ordered autoload list (what post-fs-data.sh insmods at boot).

usage: select_modules.py <modules.order> <lib/modules/KREL dir> <ship.txt> <load.txt>

  ship.txt  every NetHunter .ko path (relative to the tree) to copy into the zip
  load.txt  module basenames, dependencies first, to load on every boot

Policy: ship all NetHunter drivers, but autoload everything EXCEPT the long tail
of DVB demodulator/tuner modules. The SDR tuners used by RTL-SDR/Airspy/HackRF
are autoloaded. Others are still shipped and can be insmod'ed by hand.
"""
import os
import re
import sys

NH_PATHS = re.compile(
    r"^(kernel/)?("
    r"drivers/net/wireless/(ralink|ath|realtek|mediatek|zydas)/"
    r"|drivers/bluetooth/(btusb|btintel|btrtl|btbcm|hci_vhci)"
    r"|drivers/media/(tuners|dvb-frontends|usb/(airspy|hackrf|dvb-usb-v2))/"
    r"|drivers/media/dvb-core/"
    r"|drivers/usb/serial/"
    r"|drivers/usb/class/cdc-acm"
    r"|drivers/net/usb/rndis_host"
    r"|lib/crc-itu-t"
    r"|drivers/misc/eeprom/eeprom_93cx6"
    r"|drivers/net/macvlan)"
)
SDR_TUNERS = {"r820t.ko", "e4000.ko", "fc0012.ko", "fc0013.ko", "fc2580.ko", "rtl2832_sdr.ko"}

order_path, moddir, ship_out, load_out = sys.argv[1:5]

ship = [l.strip() for l in open(order_path) if NH_PATHS.match(l.strip())]

dep = {}
for line in open(os.path.join(moddir, "modules.dep")):
    k, v = line.split(":", 1)
    dep[k.strip()] = v.split()


def key(p):  # modules.dep keys are 'kernel/<path>'
    return p if p in dep else "kernel/" + p


selected = {key(p) for p in ship}
auto = [k for k in selected
        if not ("/dvb-frontends/" in k or "/tuners/" in k) or os.path.basename(k) in SDR_TUNERS]

out, seen = [], set()


def visit(k):
    if k in seen:
        return
    seen.add(k)
    for d in dep.get(k, []):
        if d not in selected:
            sys.exit(f"dependency outside the NetHunter set: {k} -> {d}")
        visit(d)
    out.append(k)


for k in sorted(auto):
    visit(k)

with open(ship_out, "w") as f:
    f.write("\n".join(ship) + "\n")
with open(load_out, "w") as f:
    f.write("\n".join(os.path.basename(k) for k in out) + "\n")
print(f"ship={len(ship)} autoload={len(out)}", file=sys.stderr)
