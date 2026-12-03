#!/bin/sh
# Bring up hci0 via bluebinder on NetHunter (v2 kernel: hci_vhci is a module).
# Idempotent: safe to run repeatedly / at boot.
# hci_vhci.ko: Magisk module from the release zip first (seen through /proc/1/root), then manual copies
for KO in /proc/1/root/data/adb/modules/nethunter-kmods/lib/hci_vhci.ko /root/nh-kmods-v2/hci_vhci.ko /sdcard/hci_vhci.ko; do
  [ -f "$KO" ] && break
done
grep -q '^hci_vhci ' /proc/modules || insmod "$KO" || exit 1
# Android's BT stack must not own the controller
chroot /proc/1/root /system/bin/sh -c '[ "$(settings get global bluetooth_on)" = 1 ] && cmd bluetooth_manager disable; settings put global ble_scan_always_enabled 0' 2>/dev/null
chmod 666 /dev/vhci; [ -e /dev/hci_vhci ] || ln -s /dev/vhci /dev/hci_vhci
pgrep -x bluebinder >/dev/null || (setsid nohup bluebinder >/root/bluebinder.log 2>&1 </dev/null &)
i=0; until hciconfig 2>/dev/null | grep -q hci0 || [ $i -ge 20 ]; do sleep 1; i=$((i+1)); done
hciconfig hci0 up && { pgrep -x bluetoothd >/dev/null && service bluetooth restart || service bluetooth start; } >/dev/null 2>&1
sleep 2; hciconfig hci0 up; timeout 10 bluetoothctl power on >/dev/null 2>&1
hciconfig hci0 | head -3
