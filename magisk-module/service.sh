#!/system/bin/sh
# /dev/vhci for Bluebinder: make sure node is accessible to root chroot tools
[ -c /dev/vhci ] && chmod 0660 /dev/vhci
