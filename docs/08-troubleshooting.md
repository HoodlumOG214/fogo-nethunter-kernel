# 8. Troubleshooting and restoring

## Phone bootloops / stuck on the logo after flashing

1. Hold **Volume Down + Power** until fastboot mode appears.
2. On the PC:
   ```bash
   scripts/restore-stock.sh boot-backup.img        # your backup from docs/05 step 1
   ```
3. No backup? Flash the Magisk-patched image from [docs/03](03-root-with-magisk.md), or, if all else fails, the plain LineageOS `boot.img` for your build (you lose root and re-patch).

Because `fogo` is A/B, `fastboot --set-active=other` also works **only if** the other slot holds a bootable, matching system (it often doesn't after copy-partitions + a single install). Prefer re-flashing `boot`.

## A module fails to load

```bash
adb shell su -c 'cat /data/adb/modules/nethunter-kmods/load.log'
adb shell su -c 'dmesg | grep -iE "disagrees|Unknown symbol|version magic|nethunter"'
```

| Message | Meaning |
|---|---|
| `kernel mismatch (built for X), not loading` | You're not running this kernel (OTA? flashed something else?). Reflash the kernel or rebuild. |
| `version magic '...' should be '...'` | Module built for another kernel. Use the zip that matches `uname -r`. |
| `disagrees about version of symbol` | CRC mismatch. Shouldn't happen with the release zips; if you built it yourself, the CRC gate was skipped. |
| `FAIL xyz.ko` + `File exists` | Already loaded. Harmless. |

## Wi-Fi / camera / audio broken after flashing

A vendor module didn't load, almost always because of a CRC change. Restore your boot backup, then check:

```bash
adb shell su -c 'dmesg | grep -i "disagrees about version"'
```

and run the CRC gate on your build (`scripts/build.sh crc`).

## Bluebinder: `Unable to open virtual device`

- `ls -l /dev/vhci`: missing means `hci_vhci.ko` isn't loaded. Check `load.log`, or run `su -c insmod /data/adb/modules/nethunter-kmods/lib/hci_vhci.ko`.
- **Android must release the controller first.** In **NetHunter Terminal**, tap **⋮ (top right) → New session → Root shell** and run `svc bluetooth disable` (from a PC: `adb shell su -c 'svc bluetooth disable'`). Then start `bluebinder` / `btup` in a Kali session. Skipping this gives `No default controller available`, `Can't get device info: No such device`, or `hci0` with BD address `00:00:00:00:00:00`.
- `Set scan parameters failed: Input/output error` comes from `hcitool lescan`. Use `bluetoothctl scan on` (with `bluetoothd` running in the chroot) instead.
- `pkill -f bluebinder` from a shell whose own command line contains "bluebinder" kills that shell too. Use `killall bluebinder`.
- Run `bluebinder` as root inside the chroot, which needs `/dev` bind-mounted. NetHunter does this by default.

## After a LineageOS update

An OTA rewrites `boot`, which removes both Magisk and this kernel. Magisk's **Install → Install to inactive slot (after OTA)** keeps root, but the kernel will be back to stock. If the new build's `uname -r` is still `5.4.302-moto-gc229ae0da608`, just reflash the AK3 zip. If not, the Magisk module stays dormant (`kernel mismatch`) and you need to rebuild for the new commit ([docs/06](06-build-from-source.md#building-for-a-newer-lineageos-build)).

## adb keeps disconnecting

USB OTG adapters and adb over USB share the single USB-C port. While testing a USB Wi-Fi/SDR adapter, use **Wireless debugging** (Developer options → Wireless debugging → *Pair device with pairing code*):

```bash
adb pair <ip>:<pair-port>      # code shown on phone
adb connect <ip>:<port>        # port changes each time wireless debugging restarts
```

A VPN such as Tailscale also lets you reach the phone by its tailnet IP when it changes networks.

## RTL8812AU / RTL8821AU (out-of-tree)

Status as of 2026-12-01, with an adapter showing USB ID `0bda:0811`:

- ✅ Built against this kernel (`aircrack-ng/rtl8812au`, commit `7344855`); 200/200 imported symbol CRCs match; it loads and creates `wlan1`/`phy1`.
- ✅ `iw wlan1 set type monitor` + `iw wlan1 set channel 6` are accepted.
- ❌ `tcpdump -i wlan1` captured **0 frames**. Injection (`aireplay-ng -9`) is unverified: the adb session dropped during the test.

That's why it isn't in the release zips. Build instructions are in [docs/06](06-build-from-source.md#out-of-tree-rtl8812au--8821au). Results and fixes are welcome. Things to try: `iw dev wlan1 set monitor control otherbss`, disable driver power saving (`rtw_power_mgnt=0 rtw_enusbss=0` module params), check the adapter is powered (use a powered OTG hub).

## Internal Wi-Fi monitor mode / injection

**Monitor mode works** through the driver's own switch (`con_mode=4`; see [docs/05](05-flash-kernel.md#internal-wi-fi-monitor-mode)). If it fails:

- `iw dev wlan0 info` still says `managed`: turn Android Wi-Fi off first (`cmd wifi set-wifi-enabled disabled`), then write `con_mode` and `ip link set wlan0 up`, or just use `mon`.
- `/sys/module/wlan/parameters/con_mode` doesn't exist: `wlan.ko` isn't loaded. Check `dmesg | grep -i "disagrees about version"`; with the release kernel this shouldn't happen.
- Android keeps reconnecting: turn Wi-Fi off in Android settings first, or just run the `ip link`/`con_mode` sequence again.

**Injection does not work** on the internal chip. It uses Qualcomm's prebuilt `wlan.ko` (qcacld-3.0) from the vendor partition, and adding injection would mean rebuilding that vendor module, which this project deliberately avoids. Use a USB adapter from the table in the README.

## Going fully back to stock Motorola firmware

Use Motorola's **Software Fix** (Rescue and Smart Assistant) tool on Windows, or flash the matching factory firmware for your exact model/carrier with fastboot. Relock the bootloader (`fastboot oem lock`) **only** after stock firmware is fully restored. Relocking on LineageOS or a modified boot will brick-loop the phone.
