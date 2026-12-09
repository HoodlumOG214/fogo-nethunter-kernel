# NetHunter kernel for fogo — 20261201 (v2)

For **LineageOS 23.2** on the Moto G 5G (2024) (`fogo`), kernel **`5.4.302-moto-gc229ae0da608`** only.
Check with `adb shell uname -r` before flashing. Requires Magisk.

## Files

| File | Use |
|---|---|
| `NetHunter-fogo-20261201.zip` | AnyKernel3 zip (Kernel Flasher or recovery sideload): swaps the kernel, keeps Magisk, installs the modules |
| `NetHunter-fogo-kmods-20261201.zip` | Modules only, as a Magisk module (install from the Magisk app) |
| `boot-nethunter-fogo-5.4.302-moto-gc229ae0da608-20261201-v2.img` | Full boot.img for `fastboot boot` RAM testing |
| `88XXau.ko` | Out-of-tree RTL8812AU/8811AU/8814AU USB Wi-Fi driver (clang + CFI, added 2026-12-09). `adb push 88XXau.ko /sdcard/`, then `mon` in Kali loads it. Build it yourself with `scripts/build-88XXau.sh` |
| `SHA256SUMS` | `sha256sum -c SHA256SUMS` |

## What's new vs stock LineageOS

- `hci_vhci` → `/dev/vhci` for **Bluebinder**
- USB Wi-Fi: rt2800usb, rt73usb, mt7601u, mt76x0u, mt76x2u, ath9k_htc, carl9170, ath6kl_usb, rtl8187, rtl8xxxu, rtl8192cu, zd1211rw
- USB Bluetooth: btusb (+BCM/RTL/Intel)
- SDR: RTL-SDR (rtl28xxu + rtl2832_sdr + r820t/e4000/fc00xx), Airspy, HackRF
- USB serial: cdc-acm, ftdi_sio, cp210x, ch341, pl2303, option
- USB gadget RNDIS/ECM, rndis_host, macvlan, PID/USER namespaces

193 modules shipped, 51 autoloaded. All 13,448 stock exported-symbol CRCs are unchanged, so the vendor Wi-Fi, camera and audio modules keep working.

## Working

- ✅ **Internal Wi-Fi monitor mode**: `wlan0`/`phy0` via `con_mode=4` (see docs/05). No injection on the internal chip.
- ✅ **Bluetooth in Kali via Bluebinder**: `hci_vhci` → `/dev/vhci` → `hci0`. First run `svc bluetooth disable` in NetHunter Terminal → ⋮ → New session → Root shell, then `btup` in Kali.
- ✅ 60 vendor + 51 NetHunter modules load with no symbol errors; stock Wi-Fi, camera and audio unaffected
- ✅ **RTL8812AU/8811AU/8814AU USB Wi-Fi** (`88XXau.ko`, tested with `0bda:0811`): monitor mode on 2.4/5 GHz, capture and packet injection. Only use this CFI build: a GCC build of the driver reboots the phone (see docs/08)

Not yet verified with real hardware: individual USB Wi-Fi/SDR/serial adapters. Reports welcome.

Source: LineageOS/android_kernel_motorola_sm6375 @ c229ae0da608 + `config/fogo-nethunter-full.config` (GPL-2.0).
