#!/usr/bin/env bash
# build.sh — NetHunter kernel for Moto G 5G (2024) "fogo" (SM6375), LineageOS 23.2, Linux 5.4.302
#
# Reproduces the v2 build: stock LineageOS config + config/nethunter.config fragment,
# built with the stock vermagic, CRC-gated against the stock kernel, packaged as
#   out/NetHunter-fogo-<date>.zip          AnyKernel3 zip (kernel + modules)
#   out/NetHunter-fogo-kmods-<date>.zip    Magisk module with the same modules
#   out/boot-nethunter-fogo-<krel>-<date>.img  full boot.img for `fastboot boot` testing
#
# usage: scripts/build.sh [stage...]
#   stages: deps fetch config build crc modules pack     (default: all, in order)
#
# Inputs (env vars, all optional):
#   STOCK_DIR  dir holding your phone's current boot.img (+ running.config)   default: ./stock
#   WORK       scratch dir (needs ~30 GB)                                       default: ./work
#   OUT        output dir                                                       default: ./out
#   JOBS       make -j                                                          default: nproc
#   LLVM_BIN   LLVM toolchain bin dir                                           default: newest /usr/lib/llvm-*/bin
#   KBUILD_BUILD_USER / KBUILD_BUILD_HOST  name in the kernel banner (/proc/version)   default: user@hostname
set -Eeuo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_URL="https://github.com/LineageOS/android_kernel_motorola_sm6375"
SRC_BRANCH="lineage-23.2"
SRC_COMMIT="c229ae0da608"
AK3_URL="https://github.com/osm0sis/AnyKernel3"
AK3_COMMIT="41f04bdb4ee30a44e429c2c1131d5e8bb32b15f1"
KREL_EXPECT="5.4.302-moto-g${SRC_COMMIT}"
BOOT_SIZE=100663296

STOCK_DIR="${STOCK_DIR:-$REPO/stock}"
WORK="${WORK:-$REPO/work}"
OUT="${OUT:-$REPO/out}"
JOBS="${JOBS:-$(nproc)}"
SRC="$WORK/src-$SRC_COMMIT"
O="$WORK/kbuild"
DATE="$(date +%Y%m%d)"

# Must equal the stock config or the stock vendor modules (wlan, camera, audio) will not load.
CRITICAL_SYMS=(MODULES MODVERSIONS LOCALVERSION LOCALVERSION_AUTO LTO_CLANG THINLTO CFI_CLANG SHADOW_CALL_STACK TRIM_UNUSED_KSYMS)

say() { printf '\n==> %s\n' "$*"; }
ok() { printf '[ OK ] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die() { printf '[FAIL] %s\n' "$*" >&2; exit 1; }

find_llvm() {
  if [[ -n "${LLVM_BIN:-}" ]]; then return; fi
  local d
  for d in $(ls -d /usr/lib/llvm-*/bin 2>/dev/null | sort -rV); do
    if [[ -x $d/clang && -x $d/ld.lld ]]; then LLVM_BIN=$d; return; fi
  done
  die "no LLVM toolchain found; install clang-21 lld-21 llvm-21 or set LLVM_BIN"
}

mk() {
  # LLVM first in PATH: a stray ~/bin/ld.lld -> GNU ld breaks the ThinLTO link.
  PATH="$LLVM_BIN:$PATH" make -C "$SRC" O="$O" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump \
    STRIP=llvm-strip READELF=llvm-readelf HOSTCC=clang HOSTCXX=clang++ \
    CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_COMPAT=arm-linux-gnueabi- \
    PYTHON=python3 KCFLAGS=-Wno-error \
    KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-user}" KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-hostname}" "$@"
}

cfg_val() { grep -E "^CONFIG_$2=|^# CONFIG_$2 is not set" "$1" | head -1 || echo "CONFIG_$2 absent"; }

# ------------------------------------------------------------------ stages

stage_deps() {
  say "Checking host tools"
  local missing=()
  for c in git make bc bison flex perl python3 cpio zip unzip xz rsync aarch64-linux-gnu-gcc arm-linux-gnueabi-gcc; do
    command -v "$c" >/dev/null || missing+=("$c")
  done
  for h in openssl/bio.h gelf.h; do
    printf '#include <%s>\n' "$h" | gcc -E -x c - >/dev/null 2>&1 || missing+=("<$h>")
  done
  ((${#missing[@]} == 0)) || die "missing: ${missing[*]}
  Debian/Kali: sudo apt install build-essential bc bison flex libssl-dev libelf-dev cpio zip unzip \\
               xz-utils rsync git python3 gcc-aarch64-linux-gnu gcc-arm-linux-gnueabi clang-21 lld-21 llvm-21"
  find_llvm
  ok "toolchain: $("$LLVM_BIN/clang" --version | head -1)"
  echo 'int f(void){return 0;}' | "$LLVM_BIN/clang" --target=aarch64-linux-gnu -c -x c - -o /dev/null \
    -ffixed-x18 -fsanitize=shadow-call-stack -flto=thin || die "clang lacks SCS/ThinLTO support"
  ok "clang supports ShadowCallStack + ThinLTO"
}

stage_fetch() {
  say "Fetching sources"
  mkdir -p "$WORK"
  if [[ ! -d $SRC/.git ]]; then
    git clone --filter=blob:none -b "$SRC_BRANCH" "$SRC_URL" "$SRC"
  fi
  git -C "$SRC" checkout -q --detach "$SRC_COMMIT"
  git -C "$SRC" reset -q --hard && git -C "$SRC" clean -fdxq
  ok "kernel source at $(git -C "$SRC" log --oneline -1)"

  if [[ ! -d $WORK/AnyKernel3/.git ]]; then git clone -q "$AK3_URL" "$WORK/AnyKernel3"; fi
  git -C "$WORK/AnyKernel3" checkout -q "$AK3_COMMIT"
  ok "AnyKernel3 at ${AK3_COMMIT:0:12}"

  # x86-64 magiskboot: take it from a Magisk APK (it is a zip) if not already present
  if [[ ! -x $WORK/tools/magiskboot ]]; then
    local apk="${MAGISK_APK:-}"
    [[ -n $apk ]] || die "set MAGISK_APK=/path/to/Magisk-v30.7.apk to extract magiskboot"
    mkdir -p "$WORK/tools"
    unzip -p "$apk" lib/x86_64/libmagiskboot.so >"$WORK/tools/magiskboot"
    chmod +x "$WORK/tools/magiskboot"
  fi
  ok "magiskboot: $WORK/tools/magiskboot"
}

stage_config() {
  say "Generating .config (stock + NetHunter fragment)"
  local base="$STOCK_DIR/running.config"
  [[ -s $base ]] || die "need $base (adb exec-out su -c 'zcat /proc/config.gz' > $base)"
  mkdir -p "$O"
  (cd "$SRC" && scripts/kconfig/merge_config.sh -m -O "$O" "$base" "$REPO/config/nethunter.config" >/dev/null)
  mk olddefconfig >/dev/null

  local s bad=0
  for s in "${CRITICAL_SYMS[@]}"; do
    if [[ "$(cfg_val "$base" "$s")" != "$(cfg_val "$O/.config" "$s")" ]]; then
      warn "CONFIG_$s: stock '$(cfg_val "$base" "$s")' vs new '$(cfg_val "$O/.config" "$s")'"
      bad=1
    fi
  done
  ((bad == 0)) || die "critical options drifted from stock; vendor modules would not load"
  ok "critical options identical to stock"

  local k v got
  while IFS='=' read -r k v; do
    [[ $k == CONFIG_* ]] || continue
    got=$(grep -E "^$k=|^# $k is not set" "$O/.config" || echo "(absent)")
    [[ $got == "$k=$v" ]] || warn "fragment $k=$v -> $got"
  done <"$REPO/config/nethunter.config"
}

stage_build() {
  say "Building Image + modules (-j$JOBS; ThinLTO link is slow and RAM-hungry)"
  mkdir -p "$OUT"
  local log="$OUT/build-$DATE.log"
  # Any uncommitted change in $SRC appends '-dirty' to the version and breaks vermagic.
  [[ -z $(git -C "$SRC" status --porcelain -uno) ]] || die "kernel source tree is dirty"
  mk -j"$JOBS" Image modules >"$log" 2>&1 || { tail -20 "$log"; die "build failed (log: $log)"; }
  local krel; krel=$(cat "$O/include/config/kernel.release")
  [[ $krel == "$KREL_EXPECT" ]] || die "kernel.release is '$krel', expected '$KREL_EXPECT'"
  grep -a -q -F "Linux version $krel " "$O/arch/arm64/boot/Image" || die "Image banner mismatch"
  ok "Image built, release $krel (log: $log)"
}

stage_crc() {
  say "CRC gate: stock kernel exports vs new Module.symvers"
  local boot="$STOCK_DIR/boot.img" T="$WORK/stockboot"
  [[ -s $boot ]] || die "need your phone's current boot.img in $STOCK_DIR"
  rm -rf "$T" && mkdir -p "$T" && cp "$boot" "$T/boot.img"
  (cd "$T" && "$WORK/tools/magiskboot" unpack boot.img >/dev/null 2>&1)
  grep -a -q -F "Linux version $KREL_EXPECT " "$T/kernel" || die "stock boot.img is not $KREL_EXPECT"
  python3 -I "$REPO/scripts/stockcrc.py" "$T/kernel" >"$WORK/stock.crc"
  python3 -I "$REPO/scripts/crc_check.py" symvers "$WORK/stock.crc" "$O/Module.symvers" \
    || die "exported symbol CRCs changed; drop the offending option from config/nethunter.config"
  ok "every stock export has an identical CRC"
}

stage_modules() {
  say "Installing + selecting NetHunter modules"
  local ST="$WORK/modstage" krel; krel=$(cat "$O/include/config/kernel.release")
  rm -rf "$ST"
  mk INSTALL_MOD_PATH="$ST" INSTALL_MOD_STRIP=1 modules_install >"$WORK/modstage.log" 2>&1
  local MD="$ST/lib/modules/$krel"
  python3 -I "$REPO/scripts/select_modules.py" "$O/modules.order" "$MD" "$WORK/ship.txt" "$WORK/load.txt"

  local NM="$WORK/nhmods" p
  rm -rf "$NM" && mkdir -p "$NM/lib"
  cp "$REPO"/magisk-module/{module.prop,post-fs-data.sh,service.sh} "$NM/"
  while read -r p; do cp "$MD/kernel/${p#kernel/}" "$NM/lib/"; done <"$WORK/ship.txt"
  { echo "# NetHunter fogo autoload list ($krel), dependency order"; cat "$WORK/load.txt"; } >"$NM/modules.load"
  echo "$krel" >"$NM/kernel.release"
  python3 -I "$REPO/scripts/crc_check.py" modules "$O/Module.symvers" "$NM"/lib/*.ko | tail -1
  ok "$(ls "$NM"/lib/*.ko | wc -l) modules staged, $(grep -vc '^#' "$NM/modules.load") autoloaded"
}

stage_pack() {
  say "Packaging"
  local IMG="$O/arch/arm64/boot/Image" krel A="$WORK/ak3-fogo" M="$WORK/magisk-kmods" P="$WORK/pack"
  krel=$(cat "$O/include/config/kernel.release")
  mkdir -p "$OUT"

  # 1) AnyKernel3 zip: kernel-only swap of the live boot partition + modules -> Magisk module dir
  rm -rf "$A" && mkdir -p "$A"
  cp -a "$WORK/AnyKernel3"/{META-INF,tools,LICENSE} "$A/"
  cp "$REPO/anykernel/anykernel.sh" "$A/"
  cp -a "$WORK/nhmods" "$A/nhmods"
  cp "$IMG" "$A/Image"
  rm -f "$OUT/NetHunter-fogo-$DATE.zip"
  (cd "$A" && zip -r9 -q "$OUT/NetHunter-fogo-$DATE.zip" . -x '.git*' 'README.md')

  # 2) Magisk module zip with the same modules (install from the Magisk app)
  rm -rf "$M" && mkdir -p "$M"
  cp -a "$WORK/nhmods/." "$M/"
  cp -a "$REPO/magisk-module/META-INF" "$M/"
  rm -f "$OUT/NetHunter-fogo-kmods-$DATE.zip"
  (cd "$M" && zip -r9 -q "$OUT/NetHunter-fogo-kmods-$DATE.zip" .)

  # 3) Full boot.img (your current boot + new kernel) for `fastboot boot` RAM tests
  rm -rf "$P" && mkdir -p "$P" && cp "$STOCK_DIR/boot.img" "$P/boot.img"
  (cd "$P" && "$WORK/tools/magiskboot" unpack -h boot.img >/dev/null 2>&1 && cp "$IMG" kernel &&
    "$WORK/tools/magiskboot" repack boot.img new-boot.img >/dev/null 2>&1)
  (($(stat -c %s "$P/new-boot.img") <= BOOT_SIZE)) || die "boot image larger than the 96 MiB partition"
  mkdir -p "$P/v" && (cd "$P/v" && "$WORK/tools/magiskboot" unpack ../new-boot.img >/dev/null 2>&1)
  cmp -s "$P/v/kernel" "$IMG" || die "repacked kernel differs from the built Image"
  cp "$P/new-boot.img" "$OUT/boot-nethunter-fogo-$krel-$DATE.img"

  (cd "$OUT" && sha256sum "NetHunter-fogo-$DATE.zip" "NetHunter-fogo-kmods-$DATE.zip" \
    "boot-nethunter-fogo-$krel-$DATE.img" | tee "SHA256SUMS-$DATE")
  ok "artifacts in $OUT"
}

main() {
  local stages=("$@")
  ((${#stages[@]})) || stages=(deps fetch config build crc modules pack)
  find_llvm
  for s in "${stages[@]}"; do
    case $s in
      deps | fetch | config | build | crc | modules | pack) "stage_$s" ;;
      -h | --help) sed -n '2,20p' "$0"; exit 0 ;;
      *) die "unknown stage '$s'" ;;
    esac
  done
}

main "$@"
