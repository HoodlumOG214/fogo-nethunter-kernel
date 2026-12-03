# 7. Why it's built this way: KMI, vermagic and CRCs

## The problem

The Moto G 5G (2024) runs a Qualcomm *QGKI* kernel. The kernel image lives in `boot`, but a lot of the hardware drivers are **separate prebuilt modules** on the vendor partitions: `wlan.ko` (qcacld-3.0 Wi-Fi), `camera.ko`, the audio DSP stack, the touchscreen, the fingerprint sensor, charging. About 60 are loaded on a normal boot.

You can't rebuild those modules: they come from the vendor image and are verity-protected. So the new kernel has to accept the **existing** binaries. The kernel checks two things when loading a module:

1. **vermagic**: the version string, e.g. `5.4.302-moto-gc229ae0da608 SMP preempt mod_unload modversions aarch64`. It must match exactly. That's why the source is checked out at precisely `c229ae0da608`, `LOCALVERSION` is kept, and the build refuses a dirty tree (`-dirty` would be appended).
2. **Symbol CRCs** (`CONFIG_MODVERSIONS=y`): every exported kernel symbol carries a CRC of its full C type signature, *including the layout of every struct it touches*. Each vendor module records the CRC it was compiled against for every symbol it imports. A mismatch means:
   ```
   wlan: disagrees about version of symbol cfg80211_scan_done
   wlan: Unknown symbol cfg80211_scan_done (err -22)
   ```
   …and no Wi-Fi.

## What changes a CRC

Anything that changes a struct reachable from an exported function. Usually that means options that **add fields to core structs**. These were all wanted for NetHunter and all had to be dropped:

| Option | What it changes | What would break |
|---|---|---|
| `SYSVIPC`, `POSIX_MQUEUE`, `IPC_NS` | `struct task_struct`, `ipc_namespace`, `nsproxy` | almost every vendor module (task_struct is everywhere) |
| `CFG80211_WEXT` | `struct wireless_dev`, `net_device` wireless hooks | `wlan.ko` → no Wi-Fi |
| `MAC80211_MESH` | `struct ieee80211_*` / cfg80211 ops | `wlan.ko` |
| `CAN*` | `struct net` (adds `can` netns members) | anything networking |

Practical consequences:

- **No SysV IPC.** Software that needs `shmget` and friends inside the chroot (some PostgreSQL setups, so Metasploit's DB) needs workarounds: Metasploit works without its DB, or run PostgreSQL with `dynamic_shared_memory_type = mmap`.
- **No legacy wireless extensions** (`iwconfig` on cfg80211 drivers). Use `iw`, `airmon-ng` (it uses `iw`), etc.

## What is safe

**Leaf drivers built as modules**: USB Wi-Fi, BT USB, SDR, USB serial, and the gadget functions. They add new code and new exports but don't touch existing struct layouts. Some bool options that only enable code paths (`PID_NS`, `USER_NS`, `MACVLAN`, `USB_CONFIGFS_RNDIS/ECM`, `DVB_USB_V2`) were also verified safe for this tree by the CRC gate, not by guessing.

## The CRC gate

There is no `Module.symvers` for the stock LineageOS build, so `scripts/stockcrc.py` extracts the CRCs **from the stock kernel binary itself**. It finds the `__ksymtab` (24-byte entries: value, name pointer, namespace) and reads the `__kcrctab` that follows. Then `scripts/crc_check.py` compares those 13,448 CRCs with the new `Module.symvers`:

```
stock=13448 identical=13448 changed=0 missing=0 added=1692
```

`added` are the new drivers' exports. Any `changed` or `missing` fails the build. A second check reads the `__versions` section of every shipped `.ko` and verifies all 5,143 imports against the new kernel.

## Toolchain

The stock kernel uses ThinLTO + CFI + ShadowCallStack. Those must stay enabled (they're part of `CRITICAL_SYMS`), so you need clang ≥ 12 with lld. Android clang 21 (stock) and Debian clang 21.1.8 (this build) produce identical CRCs: CRCs come from `genksyms` over preprocessed C types, not from codegen.

## Why modules go in a Magisk module

The modules can't go on `/vendor` (read-only, dm-verity), and `/vendor_dlkm` doesn't exist on this device. The AnyKernel3 zip therefore drops them in `/data/adb/modules/nethunter-kmods/`. Its `post-fs-data.sh` checks `uname -r` against `kernel.release` and `insmod`s the `modules.load` list in dependency order. A mismatched kernel (say, after an OTA) loads nothing instead of spamming errors.
