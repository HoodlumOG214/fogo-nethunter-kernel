#!/usr/bin/env bash
# build-88XXau.sh - build the out-of-tree RTL8812AU/8811AU/8814AU driver (88XXau.ko) for the fogo v2 kernel.
#
#   scripts/build-88XXau.sh [KBUILD_DIR] [OUT_DIR]
#
# KBUILD_DIR defaults to work/kbuild, the kernel build tree left by `scripts/build.sh build`. It must report
# 5.4.302-moto-gc229ae0da608 in include/config/kernel.release. OUT_DIR defaults to out/.
# Output: OUT_DIR/88XXau.ko (debug-stripped). Copy it to /sdcard/88XXau.ko; chroot-tools/wifi-mon.sh loads it.
#
# The kernel runs with CONFIG_CFI_CLANG=y and CFI_PERMISSIVE off. A module built with GCC, or without the
# kernel's clang/LTO/CFI flags, loads but panics the phone on its first indirect call (probe, rmmod or TX):
#   Kernel panic - not syncing: CFI failure (target: rtw_drv_halt+0x0/0x3c [88XXau])
# Building with M= against the kbuild tree and CC=clang picks up -flto=thin -fsanitize=cfi automatically.
# rtl8812au/0001-clang-cfi-build-fixes.patch also replaces the driver's (void(*)(unsigned long)) tasklet casts, which
# would trip CFI on the first transmitted frame.
set -Eeuo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
PATCH="$REPO/rtl8812au/0001-clang-cfi-build-fixes.patch"
KBUILD="$(cd "${1:-$REPO/work/kbuild}" && pwd)" || { echo "no kbuild tree; run scripts/build.sh build first" >&2; exit 1; }
OUT="$(mkdir -p "${2:-$REPO/out}" && cd "${2:-$REPO/out}" && pwd)"
REL=5.4.302-moto-gc229ae0da608
SRC_URL=https://github.com/aircrack-ng/rtl8812au
SRC_COMMIT=734485506a30d6237c2deaad666a19f8ca5379f2

ok()  { printf '[ OK ] %s\n' "$*"; }
die() { printf '[FAIL] %s\n' "$*" >&2; exit 1; }

[[ "$(cat "$KBUILD/include/config/kernel.release")" == "$REL" ]] || die "$KBUILD is not a $REL build tree"
grep -q '^CONFIG_CFI_CLANG=y' "$KBUILD/.config" || die "$KBUILD/.config has no CFI_CLANG"
LLVM_BIN=$(ls -d /usr/lib/llvm-*/bin 2>/dev/null | sort -rV | head -1)
[[ -x "$LLVM_BIN/clang" && -x "$LLVM_BIN/ld.lld" ]] || die "no clang/lld in /usr/lib/llvm-*/bin"
export PATH="$LLVM_BIN:$PATH"

SRC="${WORK:-$REPO/work}/rtl8812au"
if [[ ! -d "$SRC/.git" ]]; then
  git clone -q "$SRC_URL" "$SRC"
fi
git -C "$SRC" checkout -q -f "$SRC_COMMIT"
git -C "$SRC" clean -fdxq
git -C "$SRC" apply "$PATCH"
ok "source $SRC_COMMIT + CFI patch"

make -C "$SRC" KSRC="$KBUILD" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
  CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip \
  USER_EXTRA_CFLAGS="-Wno-error" -j"$(nproc)" modules > "$OUT/build.log" 2>&1 \
  || { tail -30 "$OUT/build.log"; die "build failed, see $OUT/build.log"; }

llvm-strip --strip-debug -o "$OUT/88XXau.ko" "$SRC/88XXau.ko"
strings "$OUT/88XXau.ko" | grep -x "vermagic=$REL SMP preempt mod_unload modversions aarch64" >/dev/null || die "wrong vermagic"
llvm-nm "$OUT/88XXau.ko" | grep __cfi_check >/dev/null || die "no __cfi_check: module was not built with CFI"
python3 "$REPO/scripts/crc_check.py" modules "$KBUILD/Module.symvers" "$OUT/88XXau.ko" || die "imported symbol CRCs differ from the kernel"
ok "$OUT/88XXau.ko ($(du -h "$OUT/88XXau.ko" | cut -f1)), clang + CFI, vermagic $REL"
sha256sum "$OUT/88XXau.ko"
