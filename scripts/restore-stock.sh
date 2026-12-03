#!/usr/bin/env bash
# restore-stock.sh — put your previous boot.img back (undo the custom kernel).
# usage: scripts/restore-stock.sh /path/to/backup/boot.img
# The backup is the boot.img you dumped BEFORE flashing (docs/05-flash-kernel.md, step 1).
# Works from Android (adb) or from a bootlooping phone (hold Vol-Down + Power -> fastboot).
set -euo pipefail
IMG="${1:?usage: $0 /path/to/backup/boot.img}"
[[ -f $IMG ]] || { echo "no such file: $IMG" >&2; exit 1; }

adb reboot bootloader 2>/dev/null || true
echo "Waiting for fastboot (hold Vol-Down + Power if the phone is bootlooping)..."
until fastboot devices | grep -q fastboot; do sleep 2; done

SLOT=$(fastboot getvar current-slot 2>&1 | awk '/current-slot:/{print $2}')
[[ -n $SLOT ]] || { echo "could not read current slot" >&2; exit 1; }
echo "Flashing $IMG -> boot_$SLOT"
fastboot flash "boot_$SLOT" "$IMG"
fastboot reboot
