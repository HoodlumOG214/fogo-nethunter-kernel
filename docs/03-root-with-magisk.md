# 3. Root with Magisk

**Starting point:** LineageOS 23.2, not rooted.
**End point:** Magisk v30.7 installed, `su` works.

## Which partition does Magisk patch?

The phone has an `init_boot` partition, but on LineageOS 23.2 for fogo **`boot.img` is header v3 and carries the ramdisk**, and `init_boot` holds no boot image. So **Magisk patches `boot.img`**. You can check:

```bash
# with magiskboot on the PC (see docs/06), after extracting boot.img:
magiskboot unpack boot.img     # HEADER_VER [3], RAMDISK_SZ > 0
```

## 1. Get the exact boot.img of your installed build

It must be the `boot.img` of the **same LineageOS build** that is installed. Either:

- **Download** "boot.img" for your build date from <https://download.lineageos.org/devices/fogo> (the same file you flashed as the recovery image in step 2), or
- **Extract** it from the full OTA zip: unzip `payload.bin`, then
  ```bash
  payload-dumper-go -p boot lineage-23.2-*-fogo-signed.zip    # or: -o out payload.bin
  ```

Keep an untouched copy: `boot-lineage-stock.img`. It is your **no-root rollback**.

## 2. Install the Magisk app

Download `Magisk-v30.7.apk` (or newer) from the official GitHub only: <https://github.com/topjohnwu/Magisk/releases>.

```bash
adb install Magisk-v30.7.apk
```

## 3. Patch boot.img on the phone

```bash
adb push boot.img /sdcard/Download/
```

In the Magisk app: **Magisk → Install → Select and Patch a File** → pick `Download/boot.img` → **Let's go**. It writes `Download/magisk_patched-30700_XXXXX.img`.

```bash
adb pull /sdcard/Download/magisk_patched-30700_XXXXX.img
```

## 4. Flash the patched image

```bash
adb reboot bootloader
fastboot getvar current-slot                     # e.g. current-slot: a
fastboot flash boot magisk_patched-30700_XXXXX.img   # goes to the active slot
fastboot reboot
```

(Safer first try: `fastboot boot magisk_patched-….img` boots it once from RAM without writing anything. Then use Magisk's **Install → Direct Install** to make it permanent.)

## 5. Finish Magisk setup

Open the Magisk app. If it asks for "additional setup", accept and let it reboot. Recommended settings:
- **Zygisk**: on, only if you need it
- **Superuser → Automatic response**: Prompt

## Verify

```bash
adb shell su -c id          # uid=0(root) ... (approve the prompt on the phone)
adb shell su -c 'magisk -v' # 30.7:MAGISK
```

## 6. Back up the rooted boot image (important)

This is the image the custom kernel gets layered onto, and it is your **rollback** in step 5:

```bash
SLOT=$(adb shell getprop ro.boot.slot_suffix | tr -d '\r')
adb shell su -c "dd if=/dev/block/by-name/boot$SLOT of=/data/local/tmp/boot.img"
adb shell su -c "chmod 644 /data/local/tmp/boot.img"
mkdir -p stock && adb pull /data/local/tmp/boot.img stock/boot.img
adb shell su -c "zcat /proc/config.gz" > stock/running.config
sha256sum stock/boot.img
```

(`stock/` is the folder `scripts/build.sh` reads by default.)

**Next:** [4. Install Kali NetHunter](04-install-nethunter.md)
