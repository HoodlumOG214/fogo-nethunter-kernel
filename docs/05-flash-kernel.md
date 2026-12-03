# 5. Flash the NetHunter kernel (prebuilt)

**Starting point:** rooted LineageOS 23.2 + NetHunter, `uname -r` = `5.4.302-moto-gc229ae0da608`.
**End point:** NetHunter kernel running, 51 extra modules autoloaded, `/dev/vhci` present.

## 0. Preconditions

```bash
adb shell uname -r                                 # EXACTLY 5.4.302-moto-gc229ae0da608
adb shell getprop ro.product.device                # fogo
adb shell su -c 'magisk -v'                        # Magisk installed
sha256sum -c SHA256SUMS                            # release files intact
```

If `uname -r` differs, **stop**: the prebuilt modules will refuse to load. Build for your kernel instead ([docs/06](06-build-from-source.md)).

## 1. Back up the current boot image (rollback)

Skip this if you already did [step 3.6](03-root-with-magisk.md#6-back-up-the-rooted-boot-image-important).

```bash
SLOT=$(adb shell getprop ro.boot.slot_suffix | tr -d '\r'); echo "slot: $SLOT"
adb shell su -c "dd if=/dev/block/by-name/boot$SLOT of=/data/local/tmp/boot.img && chmod 644 /data/local/tmp/boot.img"
adb pull /data/local/tmp/boot.img boot-backup.img
```

Keep `boot-backup.img` on the PC. `scripts/restore-stock.sh boot-backup.img` puts it back from fastboot, even if the phone bootloops.

## 2. (Recommended) RAM test first — writes nothing

This boots the new kernel once. A normal reboot returns you to the old kernel.

```bash
adb reboot bootloader
fastboot boot boot-nethunter-fogo-5.4.302-moto-gc229ae0da608-20261201-v2.img
```

The modules aren't installed yet in a RAM test, so load a few by hand to check them:

```bash
adb push NetHunter-fogo-kmods-20261201.zip /data/local/tmp/
adb shell su -c 'cd /data/local/tmp && rm -rf km && mkdir km && cd km && unzip -q ../NetHunter-fogo-kmods-20261201.zip && \
  for m in btintel btrtl btusb hci_vhci; do insmod lib/$m.ko && echo ok $m; done; ls -l /dev/vhci'
adb shell su -c 'dmesg | grep -iE "disagrees about version|Unknown symbol|version magic"'   # should print nothing
```

> The `-v2.img` is the Magisk-patched LineageOS boot with only the kernel swapped. If **your** rooted boot differs (different Magisk version or LineageOS build), the image still works for a RAM test. For a permanent install, use the AnyKernel3 zip below: it patches *your* boot image in place.

## 3. Permanent install — choose one method

### Method A: Kernel Flasher app (no PC needed)

1. Install **Kernel Flasher** (by capntrips, from GitHub or F-Droid) and grant root.
2. Open it → the active slot → **Flash → Flash AK3 zip** → pick `NetHunter-fogo-20261201.zip`.
3. Read the log. You want:
   ```
   Installing kernel modules to /data/adb/modules/nethunter-kmods ...
     193 modules installed (load list: .../modules.load)
   ```
4. Reboot.

### Method B: Lineage Recovery + adb sideload

```bash
adb reboot recovery
# Recovery: Apply update -> Apply from ADB
adb sideload NetHunter-fogo-20261201.zip
# "Signature verification failed" -> Yes (install anyway). It is an unsigned AnyKernel3 zip.
```

Recovery usually can't write to the encrypted `/data`, and the zip will tell you so:

```
! /data/adb not writable from here (encrypted /data in recovery?).
```

The kernel **is** flashed. After booting Android, install the modules separately: Magisk → **Modules → Install from storage** → `NetHunter-fogo-kmods-20261201.zip` → reboot.

### Method C: fastboot, whole image

Only if your current boot is the same Magisk-patched LineageOS `20260806` boot this image was made from (otherwise you'd swap your ramdisk for ours):

```bash
adb reboot bootloader
fastboot flash boot boot-nethunter-fogo-5.4.302-moto-gc229ae0da608-20261201-v2.img
fastboot reboot
# then install NetHunter-fogo-kmods-20261201.zip from the Magisk app and reboot
```

## 4. Verify

```bash
adb shell uname -v                                   # build date differs from the stock kernel
adb shell su -c 'cat /data/adb/modules/nethunter-kmods/load.log'   # 51 "ok" lines, no FAIL
adb shell su -c 'lsmod | wc -l'                      # ~110+ (60 vendor + 51 NetHunter)
adb shell su -c 'ls -l /dev/vhci'                    # crw-rw---- ... /dev/vhci
adb shell su -c 'dmesg | grep -iE "disagrees about version|Unknown symbol"'   # nothing
adb shell su -c 'zcat /proc/config.gz | grep -E "BT_HCIVHCI|RT2800USB=|USB_CONFIGFS_RNDIS"'
```

Then check that the phone's own hardware still works: **Wi-Fi, mobile data, camera, speaker/mic, fingerprint, charging.** If any of them breaks, restore immediately (step 6) and open an issue.

## 5. Try the features

### Internal Bluetooth in Kali (Bluebinder + VHCI)

> ⚠️ **Required first step: run `svc bluetooth disable` from an Android root shell.** NetHunter can't use the Bluetooth controller while Android owns it. Without this step you get `No default controller available`, or `hci0` stuck with BD address `00:00:00:00:00:00`.
>
> 1. Open the **NetHunter Terminal** app.
> 2. Tap the **⋮ (3-dot) menu, top right** → **New session** → **Root shell** (an Android root shell, *not* Kali).
> 3. Run:
>    ```sh
>    svc bluetooth disable
>    ```
>    It prints `disable: Success`. Android's Bluetooth toggle turns off.
> 4. Switch back to (or open) a **Kali** session for the steps below.
>
> From a PC instead: `adb shell su -c 'svc bluetooth disable'`.

**Shortcut:** after that step, install [`chroot-tools/`](../chroot-tools/README.md) and just run `btup` / `btdown` in Kali. The manual steps it automates:

```bash
# 1. Android root shell (NetHunter Terminal -> ⋮ -> New session -> Root shell):
ls -l /dev/vhci                  # present = hci_vhci loaded
svc bluetooth disable            # REQUIRED: Android must let go of the controller

# 2. Kali chroot (NetHunter Terminal -> Kali session):
bluebinder &                     # log ends with "successfully initialized bluetooth"
sleep 5
hciconfig hci0 up
hciconfig -a                     # hci0: Type: Primary  Bus: Virtual ... UP RUNNING
/usr/libexec/bluetooth/bluetoothd -n &    # or: service bluetooth start
bluetoothctl scan on             # [NEW] Device xx:xx:... lines
```

Use `bluetoothctl` / `btmgmt` (the mgmt API). The legacy `hcitool lescan` fails through Bluebinder with `Set scan parameters failed: Input/output error`.

```bash
# 3. Hand Bluetooth back to Android when done:
killall bluebinder bluetoothd    # in Kali (or: btdown)
svc bluetooth enable             # Android root shell (⋮ -> New session -> Root shell)
```

Verified on v2 (2026-12-03): `hci0` came up on the phone's internal controller and `bluetoothctl` discovered nearby BLE/classic devices.

### Internal Wi-Fi monitor mode

**Shortcut:** `mon` / `managed` from [`chroot-tools/`](../chroot-tools/README.md) do all of the following, including switching Android Wi-Fi off and back on.

The built-in Qualcomm radio (`wlan0` / `phy0`, vendor `wlan.ko`) has its own monitor switch. This kernel keeps that driver loading unchanged, which is what makes it available. Normal Wi-Fi drops while monitor mode is on, which also kills wireless debugging and Tailscale. Run these on the phone (NetHunter Terminal) or over a USB adb cable.

```bash
# Android root shell (NetHunter Terminal -> ⋮ -> New session -> Root shell), or adb shell su:
cmd wifi set-wifi-enabled disabled                # Android lets go of wlan0
sleep 2
echo 4 > /sys/module/wlan/parameters/con_mode     # 4 = monitor (wlan0 is recreated)
ip link set wlan0 up
iw dev wlan0 info                                 # type monitor
iw dev wlan0 set channel 6                        # pick a channel (or let airodump hop)

# in Kali:
airodump-ng wlan0                                 # or: tcpdump -i wlan0 -e, kismet -c wlan0

# back to normal Wi-Fi:
ip link set wlan0 down
echo 0 > /sys/module/wlan/parameters/con_mode     # 0 = managed
sleep 2
cmd wifi set-wifi-enabled enabled                 # reconnects in a few seconds
```

Don't run `airmon-ng start wlan0` on the internal radio; use `con_mode` as above. Packet injection (`aireplay-ng`, deauth) is **not** supported by the Qualcomm driver, so use a USB adapter for that.

### USB adapters, SDR, other modules

```bash
# USB Wi-Fi adapter on OTG
iw dev                       # adapter appears as wlan1 / phy1
airmon-ng start wlan1
aireplay-ng -9 wlan1mon      # injection test

# RTL-SDR
rtl_test -t

# Anything not autoloaded (DVB frontends etc.):
su -c 'insmod /data/adb/modules/nethunter-kmods/lib/<module>.ko'
```

## 6. Undo

```bash
scripts/restore-stock.sh boot-backup.img
```

Then in Magisk, remove the **NetHunter fogo kernel modules** module (or `adb shell su -c 'rm -rf /data/adb/modules/nethunter-kmods'`) and reboot. The module also refuses to load on its own if `uname -r` no longer matches.

**Optional:** [6. Build it yourself](06-build-from-source.md)
