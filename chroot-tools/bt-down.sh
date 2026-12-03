#!/bin/sh
# Tear down hci0/bluebinder on NetHunter (reverse of bt-up.sh).
timeout 5 bluetoothctl power off >/dev/null 2>&1
service bluetooth stop >/dev/null 2>&1
hciconfig hci0 down 2>/dev/null
pkill -x bluebinder; i=0; while pgrep -x bluebinder >/dev/null && [ $i -lt 5 ]; do sleep 1; i=$((i+1)); done
pkill -9 -x bluebinder 2>/dev/null
grep -q '^hci_vhci ' /proc/modules && { rmmod hci_vhci 2>/dev/null || echo "note: hci_vhci still in use, left loaded"; }
echo "Bluetooth down."
