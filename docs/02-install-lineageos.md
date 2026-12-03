# 2. Install LineageOS 23.2

**Starting point:** bootloader unlocked, stock Motorola Android.
**End point:** LineageOS 23.2 (Android 16) running, kernel `5.4.302-moto-gc229ae0da608`.

> The **official LineageOS install guide for fogo** is the authority: <https://wiki.lineageos.org/devices/fogo/install>. Read it first. If it differs from this page, follow the wiki. This page records what was used for this kernel, plus the checks that matter for the kernel later.

## Why LineageOS (and not stock Motorola)?

The kernel in this repo is built from **LineageOS's** kernel source at the exact commit their build runs, so its version string (vermagic) and symbol CRCs match the vendor modules on the phone. Motorola's stock kernel sources don't match their shipped builds closely enough to do this reliably.

## Files used

| File | Where from |
|---|---|
| `lineage-23.2-20260806-nightly-fogo-signed.zip` | <https://download.lineageos.org/devices/fogo> |
| `boot.img`, `dtbo.img`, `vendor_boot.img` (recovery images for the same build) | same page, "Recovery images / additional images" |
| `copy-partitions-20220613-signed.zip` | linked from the wiki install guide |

Any later LineageOS 23.2 build works **as long as its kernel is still `5.4.302-moto-gc229ae0da608`** (check with `adb shell uname -r` after installing). If LineageOS has moved to a newer kernel commit, rebuild this kernel against it ([docs/06](06-build-from-source.md)).

## Steps (summary of the wiki procedure)

### 1. Flash the LineageOS recovery images

```bash
adb reboot bootloader
fastboot flash dtbo dtbo.img
fastboot flash vendor_boot vendor_boot.img
fastboot flash boot boot.img          # Lineage Recovery lives in boot on this device
fastboot reboot recovery
```

### 2. Make both slots consistent (copy-partitions)

`fogo` is an A/B device, and the two slots may hold different firmware versions. In Lineage Recovery:

**Apply update → Apply from ADB**, then on the PC:

```bash
adb sideload copy-partitions-20220613-signed.zip
```

Then reboot back into recovery (**Advanced → Reboot to recovery**).

### 3. Factory reset

**Factory reset → Format data / factory reset**, and confirm.

### 4. Install LineageOS

**Apply update → Apply from ADB**:

```bash
adb sideload lineage-23.2-20260806-nightly-fogo-signed.zip
```

`adb` may stop at ~47% with "Total xfer: 1.00x". That's normal. Optionally sideload a GApps package now (from the recovery's own reboot-to-recovery prompt). Then **Reboot system now**.

## Verify

After setup, enable Developer options + USB debugging again, then:

```bash
adb shell getprop ro.lineage.version       # 23.2-2026xxxx-NIGHTLY-fogo
adb shell uname -r                         # 5.4.302-moto-gc229ae0da608   <-- must match for the prebuilt kernel
adb shell getprop ro.boot.slot_suffix      # _a or _b (remember it)
```

> **Disable LineageOS automatic updates** (Settings → System → Updater → ⋮ → Preferences → auto-download off) while you run a custom kernel. An OTA replaces `boot` (removing Magisk and this kernel), and if the new build has a different kernel commit, the module zip will refuse to load (see [troubleshooting](08-troubleshooting.md#after-a-lineageos-update)).

**Next:** [3. Root with Magisk](03-root-with-magisk.md)
