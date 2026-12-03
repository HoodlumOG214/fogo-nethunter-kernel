#!/bin/sh
# mon [iface]  - put Wi-Fi into monitor mode.
# Default: an external (USB) adapter if one is present, else internal wlan0 (Qualcomm con_mode).
ASH() { chroot /proc/1/root /system/bin/sh -c "$1" 2>/dev/null; }
RTL=/sdcard/88XXau.ko
grep -q '^88XXau ' /proc/modules || { [ -f "$RTL" ] && insmod "$RTL" 2>/dev/null; sleep 1; }
IF=$1
[ -z "$IF" ] && IF=$(iw dev | awk '/Interface/{print $2}' | grep -vE '^(wlan0|p2p|wifi-aware|swlan)' | head -1)
if [ -n "$IF" ] && [ "$IF" != wlan0 ]; then
  ip link set "$IF" down && iw dev "$IF" set type monitor && ip link set "$IF" up || exit 1
else
  IF=wlan0
  echo "Using internal wlan0 - phone Wi-Fi will disconnect (mobile data stays up)."
  ASH 'cmd wifi set-wifi-enabled disabled'; sleep 2
  echo 4 > /sys/module/wlan/parameters/con_mode || exit 1
  i=0; until ip link show wlan0 >/dev/null 2>&1 || [ $i -ge 10 ]; do sleep 1; i=$((i+1)); done
  ip link set wlan0 up
fi
iw dev "$IF" info | grep -E 'Interface|type|channel'
