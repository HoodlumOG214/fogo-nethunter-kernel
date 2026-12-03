#!/bin/sh
# managed [iface]  - return Wi-Fi to managed mode (undo `mon`).
ASH() { chroot /proc/1/root /system/bin/sh -c "$1" 2>/dev/null; }
IF=$1
[ -z "$IF" ] && IF=$(iw dev | awk '/Interface/{i=$2} /type monitor/{print i}' | grep -v '^wlan0$' | head -1)
if [ -n "$IF" ] && [ "$IF" != wlan0 ]; then
  ip link set "$IF" down && iw dev "$IF" set type managed && ip link set "$IF" up || exit 1
  iw dev "$IF" info | grep -E 'Interface|type'
else
  ip link set wlan0 down 2>/dev/null
  echo 0 > /sys/module/wlan/parameters/con_mode || exit 1
  sleep 2; ASH 'cmd wifi set-wifi-enabled enabled'
  echo "Internal wlan0 back to managed; Android Wi-Fi re-enabled (reconnects in a few seconds)."
fi
