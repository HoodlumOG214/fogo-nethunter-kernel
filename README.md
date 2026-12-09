# Kali NetHunter kernel for Moto G 5G (2024) — `fogo`

A Kali NetHunter kernel for the **Motorola Moto G 5G (2024)** (codename **`fogo`**, Snapdragon 4 Gen 1 / SM6375), running **LineageOS 23.2**, rooted with **Magisk**.

It is the LineageOS kernel at the exact commit the phone already runs (`5.4.302-moto-gc229ae0da608`), with extra NetHunter drivers added. Every symbol the stock kernel exports keeps a **bit-identical CRC**, so the phone's own vendor modules (Wi-Fi, camera, audio, fingerprint) still load. You get the new drivers and lose nothing.

> ⚠️ **Read this first.** Unlocking the bootloader **wipes the phone**. Motorola may void the warranty, and some banking, payment, DRM and Play Integrity apps stop working. This kernel is for authorized security testing on your own hardware and networks. Everything here is at your own risk.

---

## What you get

| Feature | Kernel config | Notes |
|---|---|---|
| **Bluebinder** (internal Bluetooth in the Kali chroot) | `BT_HCIVHCI=m` → `/dev/vhci` | Fixes `Unable to open virtual device` ✅ |
| **Internal Wi-Fi monitor mode** | stock `wlan.ko` kept loadable (CRC-identical kernel) | `con_mode=4` on `wlan0` ✅ (no injection) |
| USB Bluetooth dongles | `BT_HCIBTUSB` (+BCM, RTL), `btintel` | |
| USB Wi-Fi: Ralink / MediaTek | `RT2800USB` (all chip families), `RT73USB`, `MT7601U`, `MT76x0U`, `MT76x2U` | e.g. Alfa AWUS036NH/NHA/ACM, Panda PAU0x |
| USB Wi-Fi: Atheros | `ATH9K_HTC`, `CARL9170`, `ATH6KL_USB` | e.g. Alfa AWUS036NHA, TL-WN722N v1 |
| USB Wi-Fi: Realtek / ZyDAS | `RTL8187`, `RTL8XXXU`, `RTL8192CU`, `ZD1211RW` | |
| SDR | `DVB_USB_RTL28XXU`, `DVB_RTL2832_SDR`, `R820T`, `AIRSPY`, `HACKRF` | RTL-SDR, Airspy, HackRF |
| USB serial | `CDC_ACM`, `FTDI_SIO`, `CP210X`, `CH341`, `PL2303`, `OPTION` | Flipper, ESP32, Arduino, modems |
| USB gadget networking | `USB_CONFIGFS_RNDIS`, `ECM`, `ECM_SUBSET`, `RNDIS_HOST` | phone-as-NIC attacks, tethering |
| HID gadget | `USB_CONFIGFS_F_HID` (already stock) | Rubber Ducky / DuckHunter |
| Namespaces / misc | `PID_NS`, `USER_NS`, `DEVTMPFS`, `MACVLAN`, `MAC80211_LEDS` | |

In total: **193 modules shipped**, **51 autoloaded** at boot by a Magisk module. The DVB demodulators/tuners are shipped but not autoloaded; run `insmod` on them by hand if you need them.

### Deliberately **not** enabled

`SYSVIPC`, `POSIX_MQUEUE`, `IPC_NS`, `CFG80211_WEXT`, `MAC80211_MESH`, `CAN*`. Each one changes the CRC of symbols the stock vendor modules import, so Wi-Fi (`wlan.ko`) or the camera would refuse to load. The reasoning is in [docs/07-kmi-and-crc.md](docs/07-kmi-and-crc.md). `MT7921U` doesn't exist in this 5.4 tree.

### Test status (v2, build 20261201)

| | |
|---|---|
| ✅ | Boots: all 60 vendor modules plus 51 NetHunter modules loaded, no symbol errors |
| ✅ | **Internal Wi-Fi monitor mode** (`wlan0` on `phy0`, Qualcomm qcacld-3.0 via `con_mode=4`): [how-to](docs/05-flash-kernel.md#internal-wi-fi-monitor-mode) |
| ✅ | **Internal Bluetooth in Kali through Bluebinder**: `hci_vhci` → `/dev/vhci` → `hci0` in the chroot. **First run `svc bluetooth disable`** in NetHunter Terminal → ⋮ → New session → Root shell, then `btup` in Kali ([how-to](docs/05-flash-kernel.md#internal-bluetooth-in-kali-bluebinder--vhci), [chroot-tools](chroot-tools/README.md)) |
| ✅ | Normal internal Wi-Fi, camera and audio keep working (stock vendor modules load unchanged) |
| ❌ | Internal Wi-Fi **packet injection**: the Qualcomm driver doesn't support it; use a USB adapter |
| ✅ | **RTL8812AU/8811AU/8814AU USB Wi-Fi** (`88XXau`, out-of-tree, tested with `0bda:0811`): monitor mode on 2.4 and 5 GHz, capture, and **packet injection** (`aireplay-ng --test`: "Injection is working!"). Prebuilt `88XXau.ko` in the release, or build it with [`scripts/build-88XXau.sh`](scripts/build-88XXau.sh); it **must** be a clang + CFI build ([why](docs/08-troubleshooting.md#rtl8812au--rtl8821au-out-of-tree)) |
| ❓ | In-tree USB Wi-Fi adapters (rt2800usb, ath9k_htc, mt76…): the drivers load, but haven't been tested with real adapters yet |

Reports and PRs with test results are welcome.

---

## The path: stock phone → NetHunter kernel

Follow these in order. Each guide covers prerequisites, exact commands, how to verify, and how to back out.

| # | Step | Guide |
|---|---|---|
| 1 | Unlock the bootloader (Motorola unlock code) | [docs/01-unlock-bootloader.md](docs/01-unlock-bootloader.md) |
| 2 | Install LineageOS 23.2 | [docs/02-install-lineageos.md](docs/02-install-lineageos.md) |
| 3 | Root with Magisk | [docs/03-root-with-magisk.md](docs/03-root-with-magisk.md) |
| 4 | Install Kali NetHunter (app + chroot) | [docs/04-install-nethunter.md](docs/04-install-nethunter.md) |
| 5 | Flash this kernel (prebuilt) | [docs/05-flash-kernel.md](docs/05-flash-kernel.md) |
| 6 | *(optional)* Build it yourself | [docs/06-build-from-source.md](docs/06-build-from-source.md) |
| — | Why it's built this way (KMI / CRCs) | [docs/07-kmi-and-crc.md](docs/07-kmi-and-crc.md) |
| — | Troubleshooting and restoring stock | [docs/08-troubleshooting.md](docs/08-troubleshooting.md) |

### Quick install (if you're already on rooted LineageOS 23.2)

```bash
adb shell uname -r          # must print exactly: 5.4.302-moto-gc229ae0da608
# back up your current boot image first (docs/05, step 1), then:
adb push NetHunter-fogo-20261201.zip /sdcard/Download/
# Flash it with Kernel Flasher (or any AnyKernel3-capable flasher) and reboot.
```

The kernel **only** matches LineageOS builds whose kernel is `5.4.302-moto-gc229ae0da608`. If your `uname -r` is different, rebuild from source ([docs/06](docs/06-build-from-source.md)) and set `SRC_COMMIT` to the hash in your `uname -r`.

---

## Release files

Download from the **Releases** page and check them against `SHA256SUMS`:

| File | What it is |
|---|---|
| `NetHunter-fogo-20261201.zip` | **AnyKernel3 zip.** Swaps only the kernel inside your current `boot` (keeps Magisk) and installs the modules as the Magisk module `nethunter-kmods` |
| `NetHunter-fogo-kmods-20261201.zip` | The same modules as a standalone Magisk module (install from the Magisk app) |
| `boot-nethunter-fogo-5.4.302-moto-gc229ae0da608-20261201-v2.img` | Full boot image (Magisk-patched LineageOS boot + new kernel), for `fastboot boot` RAM tests |
| `88XXau.ko` | Out-of-tree RTL8812AU/8811AU/8814AU USB Wi-Fi driver, clang + CFI build (added 2026-12-09). `adb push 88XXau.ko /sdcard/`, then `mon` in Kali loads it. Source: [aircrack-ng/rtl8812au @ `7344855`](https://github.com/aircrack-ng/rtl8812au/tree/734485506a30d6237c2deaad666a19f8ca5379f2) + [`rtl8812au/`](rtl8812au/) patch |

Source for these binaries: [LineageOS/android_kernel_motorola_sm6375 @ `c229ae0da608`](https://github.com/LineageOS/android_kernel_motorola_sm6375/tree/c229ae0da608) plus [`config/fogo-nethunter-full.config`](config/fogo-nethunter-full.config) (GPL-2.0).

## Repository layout

```
config/
  nethunter.config               the NetHunter fragment (what this project adds)
  lineage-stock-running.config   /proc/config.gz from stock LineageOS 23.2 (the base)
  fogo-nethunter-full.config     resulting full .config used for the release build
scripts/
  build.sh                       end-to-end build: fetch → config → build → CRC gate → modules → pack
  stockcrc.py                    extract exported-symbol CRCs from a stock kernel Image
  crc_check.py                   CRC gate (stock vs Module.symvers, and per-.ko imports)
  select_modules.py              choose NetHunter modules + dependency-ordered autoload list
  build-88XXau.sh                build the out-of-tree RTL8812AU driver (clang + CFI) against work/kbuild
  restore-stock.sh               flash your backed-up boot.img back
  legacy/fogo-nh-build-v1.sh     first-generation pipeline (built-in drivers, kept for reference)
rtl8812au/                       patch for aircrack-ng/rtl8812au (CFI-safe TX tasklets, clang flags)
chroot-tools/                    btup/btdown (Bluebinder) and mon/managed (monitor mode) helpers for the Kali chroot
anykernel/anykernel.sh           AnyKernel3 device script (kernel-only swap + module install)
magisk-module/                   nethunter-kmods Magisk module (loader scripts, load order)
docs/                            step-by-step guides
```

## Credits

- [LineageOS](https://lineageos.org): kernel source and the fogo port
- [Kali NetHunter](https://www.kali.org/docs/nethunter/), Offensive Security
- [topjohnwu/Magisk](https://github.com/topjohnwu/Magisk): root, `magiskboot`
- [osm0sis/AnyKernel3](https://github.com/osm0sis/AnyKernel3): flashable kernel zip framework
- [aircrack-ng/rtl8812au](https://github.com/aircrack-ng/rtl8812au): out-of-tree Realtek driver
