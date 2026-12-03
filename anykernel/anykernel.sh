### AnyKernel3 Ramdisk Mod Script — NetHunter kernel for Moto G 5G 2024 (fogo)
## based on osm0sis AnyKernel3

### AnyKernel setup
properties() { '
kernel.string=NetHunter fogo 5.4.302-moto-gc229ae0da608
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
device.name1=fogo
device.name2=fogos
device.name3=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties

### AnyKernel install
BLOCK=boot;
IS_SLOT_DEVICE=1;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

. tools/ak3-core.sh;

# Kernel-only swap: on LineageOS 23.2 for fogo the ramdisk (and Magisk) sit in boot.img;
# split_boot/flash_boot replace only the kernel section, so Magisk root is preserved.
split_boot;
flash_boot;

# --- NetHunter kernel modules -> Magisk module (vendor is read-only / verity-protected)
MODDIR=/data/adb/modules/nethunter-kmods;
if [ -d /data/adb ] && touch /data/adb/.ak3-w 2>/dev/null; then
  rm -f /data/adb/.ak3-w;
  ui_print " " "Installing kernel modules to $MODDIR ...";
  rm -rf $MODDIR /data/adb/modules_update/nethunter-kmods;
  mkdir -p $MODDIR;
  cp -rf $AKHOME/nhmods/* $MODDIR/;
  set_perm_recursive 0 0 755 644 $MODDIR;
  chmod 755 $MODDIR/post-fs-data.sh $MODDIR/service.sh;
  ui_print "  $(ls $MODDIR/lib/*.ko | wc -l) modules installed (load list: $MODDIR/modules.load)";
else
  ui_print " " "! /data/adb not writable from here (encrypted /data in recovery?)." \
           "  Kernel was flashed. Install NetHunter-fogo-kmods-*.zip from the Magisk app" \
           "  after boot to get the modules.";
fi;
## end install
