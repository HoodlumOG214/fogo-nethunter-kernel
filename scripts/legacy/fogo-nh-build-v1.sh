#!/usr/bin/env bash
# fogo-nh-build.sh - NetHunter kernel pipeline, Moto G 5G 2024 (fogo / SM6375), Linux 5.4
# usage: ./fogo-nh-build.sh [-y] [preflight|build|pack|flash|all]
#   -y  accept default answers (flashing always needs a typed confirmation)
# Run inside tmux: the LTO kernel link is long.
set -Eeuo pipefail

SRC_COMMIT="${SRC_COMMIT:-c229ae0da608}"
SRC_URL="https://github.com/LineageOS/android_kernel_motorola_sm6375"
SRC_BRANCH="lineage-23.2"
TARGET_DEVICE="${TARGET_DEVICE:-fogo}"
BOOT_SIZE=100663296
MIN_FREE_GB=30
YES=0
STAGE=all

# Leaf drivers only: no change to structures shared with the stock vendor modules.
ENABLE_SYMS=(
  WLAN WLAN_VENDOR_RALINK RT2X00 RT2500USB RT73USB RT2800USB
  RT2800USB_RT33XX RT2800USB_RT35XX RT2800USB_RT3573 RT2800USB_RT53XX
  RT2800USB_RT55XX RT2800USB_UNKNOWN EEPROM_93CX6
  WLAN_VENDOR_REALTEK RTL8187 RTL8XXXU RTL8XXXU_UNTESTED
  WLAN_VENDOR_ATH ATH_CARDS ATH_COMMON ATH9K_HTC CARL9170
  WLAN_VENDOR_MEDIATEK MT7601U MT76x0U MT76x2U
  USB_CONFIGFS_F_HID USB_CONFIGFS_RNDIS USB_CONFIGFS_ECM
  USB_CONFIGFS_ECM_SUBSET USB_CONFIGFS_MASS_STORAGE USB_CONFIGFS_ACM
)
DISABLE_SYMS=(ANDROID_PARANOID_NETWORK)
# Must be identical to the stock config or the stock vendor modules will not load.
CRITICAL_SYMS=(MODULES MODVERSIONS LOCALVERSION LTO_CLANG THINLTO CFI_CLANG SHADOW_CALL_STACK)

say()  { printf '%s\n' "$*"; }
ok()   { printf '[ OK ] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[FAIL] %s\n' "$*" >&2; exit 1; }

ask() {
  local p="$1" d="$2" a=""
  if [[ $YES -eq 1 ]]; then printf '%s\n' "$d"; return 0; fi
  printf '%s [%s]: ' "$p" "$d" >/dev/tty
  read -r a </dev/tty || a=""
  printf '%s\n' "${a:-$d}"
}

confirm() {
  local p="$1" d="${2:-y}" a=""
  if [[ $YES -eq 1 ]]; then [[ "$d" == y ]]; return; fi
  printf '%s [%s]: ' "$p" "$d" >/dev/tty
  read -r a </dev/tty || a=""
  a="${a:-$d}"
  [[ "$a" =~ ^[Yy] ]]
}

typed() {
  local a=""
  printf '%s ' "$1" >/dev/tty
  read -r a </dev/tty || a=""
  [[ "$a" == "$2" ]]
}

pick() {
  local label="$1"
  local -n arr="$2"
  local n=${#arr[@]} i choice=1
  if [[ $n -eq 0 ]]; then return 1; fi
  if [[ $n -eq 1 || $YES -eq 1 ]]; then printf '%s\n' "${arr[0]}"; return 0; fi
  {
    echo "Multiple candidates for $label:"
    for ((i = 0; i < n; i++)); do printf '  %d) %s\n' $((i + 1)) "${arr[i]}"; done
  } >/dev/tty
  printf 'Choose 1-%d [1]: ' "$n" >/dev/tty
  read -r choice </dev/tty || choice=1
  choice="${choice:-1}"
  if [[ "$choice" =~ ^[0-9]+$ ]] && ((choice >= 1 && choice <= n)); then :; else choice=1; fi
  printf '%s\n' "${arr[choice - 1]}"
}

cfg_val() {
  local v
  v=$(grep -E "^CONFIG_$2=" "$1" | head -1 || true)
  printf '%s' "${v:-unset}"
}

# ---------------------------------------------------------------- preflight

pf_deps() {
  local c pkgs=()
  for c in make gcc bc bison flex perl python3 openssl cpio xz git rsync adb fastboot file strings sha256sum awk find tar findmnt; do
    if command -v "$c" >/dev/null 2>&1; then continue; fi
    case "$c" in
      make | gcc) pkgs+=(build-essential) ;;
      strings) pkgs+=(binutils) ;;
      xz) pkgs+=(xz-utils) ;;
      findmnt) pkgs+=(util-linux) ;;
      *) pkgs+=("$c") ;;
    esac
  done
  if printf '#include <openssl/bio.h>\n' | gcc -E -x c - >/dev/null 2>&1; then :; else pkgs+=(libssl-dev); fi
  if printf '#include <gelf.h>\n' | gcc -E -x c - >/dev/null 2>&1; then :; else pkgs+=(libelf-dev); fi
  if command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then :; else pkgs+=(gcc-aarch64-linux-gnu); fi
  if command -v arm-linux-gnueabi-gcc >/dev/null 2>&1; then :; else pkgs+=(gcc-arm-linux-gnueabi); fi
  if find_llvm; then :; else pkgs+=(clang-21 lld-21 llvm-21); fi
  if [[ ${#pkgs[@]} -gt 0 ]]; then
    say "Missing packages: ${pkgs[*]}"
    confirm "Install with apt now?" y || die "install them and rerun"
    sudo apt-get install -y "${pkgs[@]}" || die "apt failed (if dpkg is half-configured: sudo apt --fix-broken install)"
  fi
  find_llvm || die "no usable LLVM toolchain in /usr/lib/llvm-*/bin"
  export PATH="$LLVM_BIN:$PATH"
  ok "toolchain: $("$LLVM_BIN/clang" --version | head -1)"
  local t=(--target=aarch64-linux-gnu -c -x c - -o /dev/null)
  if echo 'int f(void){return 0;}' | "$LLVM_BIN/clang" "${t[@]}" -ffixed-x18 -fsanitize=shadow-call-stack >/dev/null 2>&1; then
    ok "clang supports shadow-call-stack"
  else
    die "clang cannot build the stock config's ShadowCallStack"
  fi
  if echo 'int f(void){return 0;}' | "$LLVM_BIN/clang" "${t[@]}" -flto=thin -fsanitize=cfi-icall >/dev/null 2>&1; then
    ok "clang supports ThinLTO + CFI"
  else
    die "clang cannot build the stock config's ThinLTO/CFI"
  fi
}

find_llvm() {
  local d
  if [[ -n "${LLVM_BIN:-}" && -x "$LLVM_BIN/clang" ]]; then return 0; fi
  for d in $(ls -d /usr/lib/llvm-*/bin 2>/dev/null | sort -rV); do
    if [[ -x "$d/clang" && -x "$d/ld.lld" && -x "$d/llvm-ar" && -x "$d/llvm-nm" && -x "$d/llvm-objcopy" && -x "$d/llvm-objdump" && -x "$d/llvm-strip" ]]; then
      LLVM_BIN="$d"
      return 0
    fi
  done
  return 1
}

pf_device() {
  local state serial_count
  adb start-server >/dev/null 2>&1 || true
  serial_count=$(adb devices | awk 'NR>1 && $2=="device"' | wc -l)
  if [[ "$serial_count" -gt 1 ]]; then die "several adb devices; export ANDROID_SERIAL=<serial>"; fi
  state=$(adb get-state 2>/dev/null || echo none)
  [[ "$state" == "device" ]] || die "no adb device (unlock phone, enable USB debugging, accept the RSA prompt)"
  DEV=$(adb shell getprop ro.product.device | tr -d '\r')
  [[ "$DEV" == "$TARGET_DEVICE" ]] || die "device is '$DEV', expected '$TARGET_DEVICE'"
  REL=$(adb shell uname -r | tr -d '\r')
  SLOT=$(adb shell getprop ro.boot.slot_suffix | tr -d '\r')
  [[ -n "$SLOT" ]] || die "no A/B slot suffix reported"
  local vbs
  vbs=$(adb shell getprop ro.boot.verifiedbootstate | tr -d '\r')
  if [[ "$vbs" == "orange" ]]; then ok "bootloader unlocked (verifiedbootstate=orange)"; else warn "verifiedbootstate=$vbs; flashing a custom boot needs an unlocked bootloader"; fi
  if [[ "$REL" == *"$SRC_COMMIT"* ]]; then
    ok "running kernel $REL matches source commit $SRC_COMMIT"
  else
    die "running kernel is $REL but SRC_COMMIT=$SRC_COMMIT; export SRC_COMMIT=<hash in uname -r> and rerun"
  fi
  ok "device $DEV slot $SLOT serial $(adb get-serialno | tr -d '\r')"
}

pf_resources() {
  local avail mem swap
  avail=$(df -P -BG "$OUT" | awk 'NR==2{gsub("G","",$4); print $4}')
  if [[ "$avail" -lt "$MIN_FREE_GB" ]]; then die "only ${avail}G free on $OUT, need ${MIN_FREE_GB}G"; fi
  mem=$(free -g | awk '/^Mem:/{print $2}')
  swap=$(free -g | awk '/^Swap:/{print $2}')
  if [[ $((mem + swap)) -lt 14 ]]; then warn "RAM+swap is $((mem + swap))G; the LTO link may be killed by the OOM killer"; fi
  ok "disk ${avail}G free on output, RAM ${mem}G + swap ${swap}G"
}

scan_roots() {
  findmnt -rn -o TARGET,FSTYPE | awk '$2 ~ /^(ext[234]|xfs|btrfs|ntfs3?|fuseblk|exfat|f2fs)$/ {print $1}' | sort -u
}

pf_scan() {
  local r
  SCAN="$WORK/scan.txt"
  if [[ -s "$SCAN" && -n "$(find "$SCAN" -mmin -720 2>/dev/null)" ]]; then
    if confirm "Reuse file search from the last 12 hours?" y; then return 0; fi
  fi
  say "Searching every mounted disk for required files (a few minutes)..."
  : >"$SCAN"
  while read -r r; do
    find "$r" -xdev \( -name flatpak -o -name .cache -o -name node_modules -o -name .var -o -name .steam -o -name lost+found -o -name '.Trash*' \) -prune -o \
      -type f \( -name running.config -o -name magiskboot -o -name boot.img -o -name SHA256SUMS -o -name holi-qgki_defconfig -o -name 'Magisk*.apk' \) -print 2>/dev/null >>"$SCAN" || true
  done < <(scan_roots)
  sort -u -o "$SCAN" "$SCAN"
  ok "search done: $(wc -l <"$SCAN") candidate files"
}

pf_magiskboot() {
  local c apk
  CAND=()
  while read -r c; do
    [[ -x "$c" ]] || continue
    if file -b "$c" | grep -q 'x86-64'; then CAND+=("$c"); fi
  done < <(grep -E '/magiskboot$' "$SCAN" || true)
  if MAGISKBOOT=$(pick "magiskboot (x86-64)" CAND); then ok "magiskboot: $MAGISKBOOT"; return 0; fi
  apk=$(grep -E '/Magisk[^/]*\.apk$' "$SCAN" | head -1 || true)
  [[ -n "$apk" ]] || die "no magiskboot and no Magisk APK found on this PC"
  mkdir -p "$WORK/tools"
  unzip -p "$apk" lib/x86_64/libmagiskboot.so >"$WORK/tools/magiskboot" 2>/dev/null || die "could not extract magiskboot from $apk"
  chmod +x "$WORK/tools/magiskboot"
  MAGISKBOOT="$WORK/tools/magiskboot"
  ok "magiskboot extracted from $apk"
}

pf_boot() {
  local line sz h s good T="$WORK/preboot"
  local sums=() verified=() other=() ordered=()
  mapfile -t sums < <(grep -E '/SHA256SUMS$' "$SCAN" || true)
  while read -r line; do
    sz=$(stat -c %s "$line" 2>/dev/null || echo 0)
    [[ "$sz" -eq "$BOOT_SIZE" ]] || continue
    h=$(sha256sum "$line" | cut -d' ' -f1)
    good=0
    for s in "${sums[@]}"; do
      if grep -qi "^$h  *boot.img\$" "$s" 2>/dev/null; then good=1; break; fi
    done
    if [[ $good -eq 1 ]]; then verified+=("$line"); else other+=("$line"); fi
  done < <(grep -E '/boot\.img$' "$SCAN" || true)
  ordered=("${verified[@]}" "${other[@]}")
  for line in "${ordered[@]}"; do
    rm -rf "$T"
    mkdir -p "$T"
    cp "$line" "$T/boot.img"
    (cd "$T" && "$MAGISKBOOT" unpack boot.img >/dev/null 2>&1) || continue
    if [[ -f "$T/kernel" ]] && grep -a -q -F "Linux version $REL " "$T/kernel"; then
      STOCK_BOOT="$line"
      ok "stock boot.img: $line (kernel string matches the running phone)"
      rm -rf "$T"
      return 0
    fi
  done
  rm -rf "$T"
  die "no 96 MiB boot.img whose kernel is $REL. Dump it: adb shell su -c 'dd if=/dev/block/by-name/boot$SLOT of=/data/local/tmp/boot.img' ; adb pull /data/local/tmp/boot.img"
}

pf_src() {
  local line d
  CAND=()
  while read -r line; do
    d="${line%/arch/arm64/configs/vendor/holi-qgki_defconfig}"
    [[ -e "$d/.git" ]] || continue
    if git -C "$d" cat-file -e "${SRC_COMMIT}^{commit}" 2>/dev/null; then CAND+=("$d"); fi
  done < <(grep -E '/arch/arm64/configs/vendor/holi-qgki_defconfig$' "$SCAN" || true)
  if SRC=$(pick "kernel source containing $SRC_COMMIT" CAND); then ok "kernel source: $SRC"; return 0; fi
  warn "no local kernel tree contains commit $SRC_COMMIT"
  confirm "Clone $SRC_BRANCH from LineageOS into $OUT/src-clone?" y || die "kernel source required"
  SRC="$OUT/src-clone"
  if [[ -e "$SRC/.git" ]]; then :; else git clone --filter=blob:none -b "$SRC_BRANCH" "$SRC_URL" "$SRC" || die "clone failed"; fi
  git -C "$SRC" cat-file -e "${SRC_COMMIT}^{commit}" 2>/dev/null || die "commit $SRC_COMMIT is not on $SRC_BRANCH; set SRC_COMMIT"
  ok "kernel source cloned: $SRC"
}

pf_config() {
  RUNCFG="$WORK/running.config"
  adb exec-out zcat /proc/config.gz >"$RUNCFG" 2>/dev/null || true
  if [[ -s "$RUNCFG" ]] && grep -q '^# Linux/arm64' "$RUNCFG"; then
    ok "live kernel config pulled from the phone"
    return 0
  fi
  local c
  CAND=()
  while read -r c; do CAND+=("$c"); done < <(grep -E '/running\.config$' "$SCAN" || true)
  RUNCFG=$(pick "running.config" CAND) || die "cannot read /proc/config.gz and no running.config on disk"
  warn "using saved config $RUNCFG"
}

preflight() {
  say "---- preflight ----"
  pf_deps
  pf_device
  pf_resources
  pf_scan
  pf_magiskboot
  pf_boot
  pf_src
  pf_config
  BOOT_NAME=$(ask "Output boot image filename" "boot-nethunter-fogo-${REL}-$(date +%Y%m%d).img")
  RESTORE_NAME=$(ask "Rollback script filename" "restore-stock.sh")
  ok "preflight passed"
}

# -------------------------------------------------------------------- build

do_build() {
  say "---- build ----"
  local WT="$WORK/src-$SRC_COMMIT" O="$WORK/kbuild" full s v rv n j mem
  mkdir -p "$O"
  if [[ -e "$WT/.git" ]]; then
    git -C "$WT" reset --hard -q "$SRC_COMMIT"
    git -C "$WT" clean -fdxq
  else
    git -C "$SRC" worktree prune
    git -C "$SRC" worktree add --detach "$WT" "$SRC_COMMIT" || die "git worktree failed"
  fi
  full=$(git -C "$WT" rev-parse HEAD)
  [[ "$full" == "$SRC_COMMIT"* ]] || die "worktree is at $full, expected $SRC_COMMIT"

  cp "$RUNCFG" "$O/.config"
  local CFG=()
  for s in "${ENABLE_SYMS[@]}"; do CFG+=(--enable "$s"); done
  for s in "${DISABLE_SYMS[@]}"; do CFG+=(--disable "$s"); done
  "$WT/scripts/config" --file "$O/.config" "${CFG[@]}"

  MK=(-C "$WT" O="$O" ARCH=arm64 LLVM=1 LLVM_IAS=1
    CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump
    STRIP=llvm-strip READELF=llvm-readelf HOSTCC=clang HOSTCXX=clang++
    CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_COMPAT=arm-linux-gnueabi-
    PYTHON=python3 KCFLAGS=-Wno-error)
  make "${MK[@]}" olddefconfig 2>&1 | tail -5

  for s in "${CRITICAL_SYMS[@]}"; do
    v=$(cfg_val "$RUNCFG" "$s")
    rv=$(cfg_val "$O/.config" "$s")
    [[ "$v" == "$rv" ]] || die "olddefconfig changed CONFIG_$s ($v -> $rv); stock vendor modules would not load"
  done
  ok "critical config symbols identical to the stock kernel"
  for s in "${ENABLE_SYMS[@]}"; do
    if grep -q "^CONFIG_$s=[ym]\$" "$O/.config"; then :; else warn "CONFIG_$s not enabled (missing dependency or symbol absent in this tree)"; fi
  done
  diff <(grep -E '^(# )?CONFIG_' "$RUNCFG" | sort) <(grep -E '^(# )?CONFIG_' "$O/.config" | sort) >"$WORK/config.diff" || true
  say "config differences vs stock: $(grep -c '^[<>]' "$WORK/config.diff") lines (see $WORK/config.diff)"

  mem=$(free -g | awk '/^Mem:/{print $2}')
  n=$(nproc)
  j=$((mem / 2))
  if [[ $j -gt $n ]]; then j=$n; fi
  if [[ $j -lt 2 ]]; then j=2; fi
  j=$(ask "Parallel jobs" "$j")
  say "Building Image with -j$j ..."
  make "${MK[@]}" -j"$j" Image 2>&1 | tee "$WORK/make.log" || die "build failed; last lines: $(tail -5 "$WORK/make.log" | tr '\n' ' ')"

  IMG="$O/arch/arm64/boot/Image"
  [[ -f "$IMG" ]] || die "Image not produced"
  # The Image also holds the bare format string "Linux version %s (%s)", so match the real banner literally.
  if grep -a -q -F "Linux version $REL " "$IMG"; then :; else
    die "built Image has no banner 'Linux version $REL ' (a dirty tree or wrong commit changes it); modules would be rejected"
  fi
  ok "Image built: $(stat -c %s "$IMG") bytes, banner matches $REL"
}

# --------------------------------------------------------------------- pack

do_pack() {
  say "---- pack ----"
  local P="$WORK/pack" V="$WORK/verify" O="$WORK/kbuild" out
  IMG="$O/arch/arm64/boot/Image"
  [[ -f "$IMG" ]] || die "no built Image; run the build stage"
  rm -rf "$P" "$V"
  mkdir -p "$P" "$V"
  cp "$STOCK_BOOT" "$P/boot.img"
  (cd "$P" && "$MAGISKBOOT" unpack -h boot.img) >>"$LOGF" 2>&1 || die "magiskboot unpack failed"
  [[ -f "$P/kernel" ]] || die "boot.img has no kernel section"
  cp "$IMG" "$P/kernel"
  (cd "$P" && "$MAGISKBOOT" repack boot.img "$P/new-boot.img") >>"$LOGF" 2>&1 || die "magiskboot repack failed"
  [[ -f "$P/new-boot.img" ]] || die "repack produced nothing"
  if [[ "$(stat -c %s "$P/new-boot.img")" -gt "$BOOT_SIZE" ]]; then die "new boot image exceeds the 96 MiB boot partition"; fi

  cp "$P/new-boot.img" "$V/boot.img"
  (cd "$V" && "$MAGISKBOOT" unpack boot.img >/dev/null 2>&1) || die "verification unpack failed"
  [[ "$(sha256sum <"$V/kernel")" == "$(sha256sum <"$IMG")" ]] || die "kernel inside the new boot.img differs from the built Image"
  ok "new boot.img carries the built kernel"

  out="$OUT/$BOOT_NAME"
  cp "$P/new-boot.img" "$out"
  cp "$STOCK_BOOT" "$OUT/stock-boot.img"
  {
    printf '#!/usr/bin/env bash\n'
    printf '# Restores the stock boot image (verified against the running kernel at build time).\n'
    printf 'set -e\n'
    printf 'adb reboot bootloader 2>/dev/null || true\n'
    printf 'echo "Waiting for fastboot (hold Vol-Down + Power if the phone is bootlooping)"\n'
    printf 'until fastboot devices | grep -q fastboot; do sleep 2; done\n'
    printf 'fastboot flash boot%s %q\n' "$SLOT" "$OUT/stock-boot.img"
    printf 'fastboot reboot\n'
  } >"$OUT/$RESTORE_NAME"
  chmod +x "$OUT/$RESTORE_NAME"
  (cd "$OUT" && sha256sum "$BOOT_NAME" stock-boot.img >SHA256SUMS)
  printf '%s\n' "$out" >"$OUT/.last_boot"
  ok "boot image : $out"
  ok "rollback   : $OUT/$RESTORE_NAME"
}

# -------------------------------------------------------------------- flash

post_verify() {
  local i s v
  say "Waiting for Android to finish booting..."
  adb wait-for-device
  for i in $(seq 1 90); do
    if [[ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == "1" ]]; then break; fi
    sleep 2
  done
  say "uname -r: $(adb shell uname -r | tr -d '\r')"
  adb exec-out zcat /proc/config.gz >"$WORK/new-running.config" 2>/dev/null || true
  for s in "${ENABLE_SYMS[@]}"; do
    v=$(cfg_val "$WORK/new-running.config" "$s")
    say "  CONFIG_$s: $v"
  done
  adb shell 'dmesg 2>/dev/null | grep -iE "disagrees about version|Unknown symbol|version magic"' || say "  no module version errors visible (dmesg may need root)"
}

do_flash() {
  say "---- flash ----"
  local img mode i vb
  [[ -f "$OUT/.last_boot" ]] || die "no packed image yet; run the pack stage"
  img=$(cat "$OUT/.last_boot")
  [[ -f "$img" ]] || die "missing $img"
  say "Image    : $img"
  say "Rollback : $OUT/$RESTORE_NAME"
  if typed "Type FLASH to reboot into the bootloader and continue:" FLASH; then :; else
    say "Not flashing. Image is ready: $img"
    return 0
  fi
  adb reboot bootloader
  for i in $(seq 1 30); do
    if fastboot devices | grep -q fastboot; then break; fi
    sleep 2
  done
  fastboot devices | grep -q fastboot || die "phone not visible in fastboot"
  if fastboot getvar unlocked 2>&1 | grep -qi 'unlocked: *yes'; then ok "bootloader unlocked"; else warn "could not confirm unlocked state"; fi
  fastboot getvar current-slot 2>&1 | grep -q "current-slot: *${SLOT#_}" || die "fastboot slot differs from adb slot $SLOT"
  while true; do
    mode=$(ask "1 = fastboot boot (RAM test, writes nothing)  2 = flash boot$SLOT  3 = abort" 1)
    case "$mode" in
      1)
        if fastboot boot "$img"; then
          ok "booted from RAM"
          post_verify
          say "If it works, rerun: $0 flash   and choose 2 to make it permanent."
          return 0
        fi
        warn "fastboot boot failed (common with boot header v4); choose 2 to flash"
        ;;
      2)
        fastboot flash "boot$SLOT" "$img" || die "flash failed; run $OUT/$RESTORE_NAME"
        vb="$(dirname "$STOCK_BOOT")/vbmeta.img"
        if [[ -f "$vb" ]] && confirm "Also flash stock vbmeta with verity/verification disabled?" n; then
          fastboot --disable-verity --disable-verification flash "vbmeta$SLOT" "$vb" || warn "vbmeta flash failed"
        fi
        fastboot reboot
        post_verify
        say "If the phone bootloops: hold Vol-Down + Power for fastboot, then run $OUT/$RESTORE_NAME"
        return 0
        ;;
      *)
        say "Aborted. Phone is in fastboot; 'fastboot reboot' to leave."
        return 0
        ;;
    esac
  done
}

# --------------------------------------------------------------------- main

main() {
  for a in "$@"; do
    case "$a" in
      -y | --yes) YES=1 ;;
      preflight | build | pack | flash | all) STAGE="$a" ;;
      -h | --help) sed -n '2,5p' "$0"; exit 0 ;;
      *) die "unknown argument: $a" ;;
    esac
  done
  say "== fogo NetHunter kernel pipeline =="
  OUT=$(ask "Output directory" "/mnt/storage/fogo-nethunter-out")
  mkdir -p "$OUT/work" || die "cannot create $OUT"
  WORK="$OUT/work"
  LOGF="$OUT/$(ask "Log file name" "pipeline-$(date +%Y%m%d-%H%M%S).log")"
  exec > >(tee -a "$LOGF") 2>&1
  preflight
  case "$STAGE" in
    preflight) ;;
    build) do_build ;;
    pack) do_pack ;;
    flash) do_flash ;;
    all) do_build; do_pack; do_flash ;;
  esac
  ok "stage '$STAGE' complete. Log: $LOGF"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
