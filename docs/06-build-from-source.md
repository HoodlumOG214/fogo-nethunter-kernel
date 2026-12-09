# 6. Build from source

Rebuilds exactly the release artifacts (or a version for a newer LineageOS kernel commit) with `scripts/build.sh`.

## Host requirements

- x86-64 Linux (built on Kali rolling; Debian/Ubuntu work too)
- **~30 GB free** disk, **16 GB RAM + swap** (the ThinLTO link of `vmlinux` alone needs ~10 GB)
- The **same compiler family** LineageOS used: clang 21. Stock was built with Android clang 21.0.0; this build used Debian clang 21.1.8 and still produced bit-identical CRCs.

```bash
sudo apt install build-essential bc bison flex libssl-dev libelf-dev cpio zip unzip xz-utils \
                 rsync git python3 gcc-aarch64-linux-gnu gcc-arm-linux-gnueabi \
                 clang-21 lld-21 llvm-21 android-tools-adb android-tools-fastboot
```

> **Gotcha:** if `ld.lld` in your `PATH` is not LLVM's (for example a `~/bin/ld.lld` symlink to GNU ld), the LTO link fails in strange ways. `build.sh` puts `/usr/lib/llvm-21/bin` first in `PATH` for exactly this reason.

## Inputs from your phone

```bash
mkdir -p stock
SLOT=$(adb shell getprop ro.boot.slot_suffix | tr -d '\r')
adb shell su -c "dd if=/dev/block/by-name/boot$SLOT of=/data/local/tmp/boot.img && chmod 644 /data/local/tmp/boot.img"
adb pull /data/local/tmp/boot.img stock/boot.img
adb shell su -c 'zcat /proc/config.gz' > stock/running.config
adb shell uname -r              # 5.4.302-moto-g<COMMIT>
```

- `stock/boot.img`: your **current** boot. It is used to extract the stock symbol CRCs (CRC gate) and as the base for the test `boot.img`.
- `stock/running.config`: the exact config of the running kernel. It is the base that the fragment is merged onto. (`config/lineage-stock-running.config` is the copy from 20260806.)

You also need a Magisk APK for `magiskboot` (x86-64 binary inside the APK):

```bash
export MAGISK_APK=~/Downloads/Magisk-v30.7.apk
```

## Build

```bash
git clone https://github.com/<you>/fogo-nethunter-kernel && cd fogo-nethunter-kernel
scripts/build.sh                 # all stages; run it inside tmux, it takes a while
# or stage by stage:
scripts/build.sh deps fetch config
scripts/build.sh build           # 30–90 min depending on CPU
scripts/build.sh crc modules pack
```

| Stage | What it does |
|---|---|
| `deps` | checks host packages, finds LLVM, checks that clang can do ShadowCallStack + ThinLTO (the stock config requires both) |
| `fetch` | clones `LineageOS/android_kernel_motorola_sm6375` (`lineage-23.2`), checks out **`c229ae0da608`**, clones AnyKernel3 at a pinned commit, extracts `magiskboot` |
| `config` | `merge_config.sh stock/running.config config/nethunter.config` → `olddefconfig`; **fails** if `MODVERSIONS`, `LOCALVERSION`, `LTO_CLANG`, `CFI_CLANG`, `SHADOW_CALL_STACK`… differ from stock; warns about any fragment option that Kconfig dropped |
| `build` | `make Image modules`; refuses a dirty source tree (`-dirty` would break vermagic) and checks that `kernel.release` is `5.4.302-moto-gc229ae0da608` |
| `crc` | `stockcrc.py` reads the 13,448 exported-symbol CRCs out of your stock kernel; `crc_check.py` **fails** if any of them changed or disappeared in the new `Module.symvers` |
| `modules` | `modules_install` (stripped), `select_modules.py` picks the 193 NetHunter modules and writes the 51-entry, dependency-ordered `modules.load`; checks every shipped `.ko`'s imports against `Module.symvers` |
| `pack` | AnyKernel3 zip, Magisk module zip, test `boot.img` (verifies the repacked kernel is byte-identical to the built `Image`), `SHA256SUMS` |

Output lands in `out/`. Then continue with [docs/05](05-flash-kernel.md).

Expected CRC gate output:

```
stock=13448 identical=13448 changed=0 missing=0 added=1692
imports checked=5143 drift=0 missing=0
```

## Building for a newer LineageOS build

If your `uname -r` shows a different hash, `5.4.302-moto-g<NEWHASH>`:

1. Edit `SRC_COMMIT` in `scripts/build.sh` (and the kernel version in `KREL_EXPECT` if the sublevel changed).
2. Dump the new `stock/boot.img` + `stock/running.config` from the phone.
3. `scripts/build.sh`. The config and CRC gates will tell you if a fragment option is no longer safe.
4. Update `magisk-module/module.prop` (`version=`) and `anykernel/anykernel.sh` (`kernel.string=`).

## Adding a driver

1. Add `CONFIG_FOO=m` to `config/nethunter.config`. Prefer `=m` and **leaf drivers**, meaning ones that don't change structs or exports used by existing code.
2. `scripts/build.sh config`: check for a "fragment … ->" warning (a missing dependency or a symbol that doesn't exist).
3. `scripts/build.sh build crc`. If the CRC gate lists `CHANGED` symbols, the option alters the kernel ABI that vendor modules depend on. Drop it (see [docs/07](07-kmi-and-crc.md)).
4. If it lives in a new directory, add its path to `NH_PATHS` in `scripts/select_modules.py`.

## Out-of-tree: RTL8812AU / 8821AU

Driver for RTL8812AU/8811AU/8814AU USB adapters (Alfa AWUS036ACH and similar). After `scripts/build.sh build`:

```bash
scripts/build-88XXau.sh                 # -> out/88XXau.ko (~4 MB)
adb push out/88XXau.ko /sdcard/88XXau.ko  # chroot-tools/wifi-mon.sh (`mon`) insmods it
```

The script clones `aircrack-ng/rtl8812au` at commit `7344855` into `work/rtl8812au`, applies
[`rtl8812au/0001-clang-cfi-build-fixes.patch`](../rtl8812au/0001-clang-cfi-build-fixes.patch) and builds it with clang
against `work/kbuild`. It stops if the result has the wrong vermagic, has no `__cfi_check` or fails the CRC gate.

> ⚠️ **Build out-of-tree modules with clang against `work/kbuild`, never with GCC.** The kernel has `CFI_CLANG=y`
> with `CFI_PERMISSIVE` off. A module without CFI loads, then **panics the phone** (instant reboot) on its first
> indirect call: USB probe, transmit or `rmmod`. See [troubleshooting](08-troubleshooting.md#rtl8812au--rtl8821au-out-of-tree).

The patch replaces the driver's `(void(*)(unsigned long))` casts on its TX tasklets with typed trampolines (an
indirect call through a mismatched function type is itself a CFI failure, on the first transmitted frame), and drops
the GCC-only `-Wno-stringop-overread`. The rest of the driver's callbacks were checked by compiling with strict
function-pointer types; they match.
