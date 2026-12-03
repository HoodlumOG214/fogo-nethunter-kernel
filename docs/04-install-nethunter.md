# 4. Install Kali NetHunter

**Starting point:** rooted LineageOS 23.2.
**End point:** NetHunter app + Kali chroot working (still on the stock kernel).

The NetHunter userspace (app, chroot, KeX, terminal) works on the stock kernel. The custom kernel in step 5 adds the **hardware** features: external Wi-Fi adapters, `/dev/vhci` for Bluebinder, SDR, serial and RNDIS.

## 1. Get the generic NetHunter installer

From <https://www.kali.org/get-kali/#kali-mobile>, download the **Generic ARM64** image. This build used:

```
kali-nethunter-2026.2-generic-arm64-minimal.zip
```

(`-minimal` installs a small chroot; you can install the `full` chroot later from inside the app. Check the SHA256 against the one on the Kali page.)

## 2. Flash it as a Magisk module

```bash
adb push kali-nethunter-2026.2-generic-arm64-minimal.zip /sdcard/Download/
```

Magisk app → **Modules → Install from storage** → pick the zip → wait for "Done" → **Reboot**.

This installs the NetHunter app, NetHunter Terminal, NetHunter KeX and the NetHunter Store as system apps, plus the needed busybox and firmware.

## 3. First run

1. Open **NetHunter**, grant root and all the permissions it asks for.
2. **Kali Chroot Manager → Install Kali Chroot** → *Download latest* (minimal or full) → wait → **Start Kali Chroot**.
3. Open **NetHunter Terminal** → choose **Kali** → you should get a root shell in Kali:
   ```bash
   apt update && apt full-upgrade -y
   ```
4. Learn the two kinds of NetHunter Terminal session; the Bluetooth steps later need both. **Kali** is the chroot. The **Root shell** is Android itself as root: tap **⋮ (top right) → New session → Root shell**. Android-side commands like `svc bluetooth disable` go in the Root shell.
5. Optional, from the **NetHunter Store**: NetHunter KeX (desktop), Hacker's Keyboard, and Rucky (HID payloads).

## 4. Tools the custom kernel enables

Install them inside the chroot now, so you can test right after flashing:

```bash
apt install -y aircrack-ng iw wireless-tools tcpdump bluez bluez-hcidump \
               rtl-sdr hackrf airspy usbutils kismet bettercap
# Bluebinder (internal Bluetooth -> /dev/vhci); it is in the NetHunter repo:
apt install -y bluebinder
```

## Verify

```bash
adb shell su -c 'ls /data/local/nhsystem'          # kali-arm64 chroot present
adb shell su -c 'ls /dev/vhci'                     # "No such file" on stock kernel; fixed in step 5
```

On the stock kernel, starting Bluebinder fails with:

```
Unable to open virtual device
GLib-CRITICAL **: g_io_channel_shutdown: assertion 'channel != NULL' failed
```

That is exactly what this kernel fixes (`CONFIG_BT_HCIVHCI=m`).

**Next:** [5. Flash the NetHunter kernel](05-flash-kernel.md)
