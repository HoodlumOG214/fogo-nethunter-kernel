# chroot-tools: one-word helpers for the Kali chroot

Copy these into the NetHunter Kali chroot and link them onto `PATH`:

```bash
# from the PC
for f in chroot-tools/*.sh; do adb push "$f" /sdcard/Download/; done
# in NetHunter Terminal -> Kali (as root)
cp /sdcard/Download/{bt-up,bt-down,wifi-mon,wifi-managed}.sh /root/ && chmod 755 /root/*.sh
ln -sf /root/bt-up.sh        /usr/local/bin/btup
ln -sf /root/bt-down.sh      /usr/local/bin/btdown
ln -sf /root/wifi-mon.sh     /usr/local/bin/mon
ln -sf /root/wifi-managed.sh /usr/local/bin/managed
```

| Command | What it does |
|---|---|
| `btup` | loads `hci_vhci` if needed, turns **Android** Bluetooth off (`cmd bluetooth_manager disable`), starts `bluebinder`, brings `hci0` up, (re)starts `bluetoothd`, powers on. Safe to run again. |
| `btdown` | stops bluetoothd and bluebinder, takes `hci0` down, unloads `hci_vhci`. Turn Android Bluetooth back on afterwards: `svc bluetooth enable` in a Root shell |
| `mon [iface]` | monitor mode. With no argument it uses a USB adapter if one is present, otherwise **internal `wlan0`**: it turns Android Wi-Fi off, sets `con_mode=4` and brings `wlan0` up in monitor mode |
| `managed [iface]` | undoes `mon`. For `wlan0` it sets `con_mode=0` and re-enables Android Wi-Fi |

The scripts reach Android through `chroot /proc/1/root /system/bin/sh` (the NetHunter chroot mounts `/proc`), so they work from a plain Kali shell.

## Before `btup`: release Bluetooth from Android

NetHunter can only use the internal Bluetooth after Android has let go of it. `btup` tries to do this itself, but the reliable way is to do it by hand first:

1. **NetHunter Terminal** → **⋮ (3-dot menu, top right)** → **New session** → **Root shell**
2. Run `svc bluetooth disable` (prints `disable: Success`)
3. Go back to a **Kali** session and run `btup`

When you're done: `btdown` in Kali, then `svc bluetooth enable` in the root shell.

## Example session

```bash
# Root shell (⋮ -> New session -> Root shell):
svc bluetooth disable

# Kali session:
btup                                  # hci0 ... Bus: Virtual ... UP RUNNING
bluetoothctl scan on
btdown

mon                                   # Interface wlan0 / type monitor
airodump-ng wlan0
managed
```

Notes:
- If `btup` prints `Can't init device hci0: Connection timed out` with BD address `00:00:00:00:00:00`, Android hadn't released the controller yet (for example, Bluetooth was turned on seconds earlier). Run `btdown`, wait a few seconds, then `btup` again.
- `mon` on `wlan0` drops the phone's Wi-Fi, and with it wireless adb and any VPN over Wi-Fi. Mobile data stays up.
- `wifi-mon.sh` also tries to `insmod /sdcard/88XXau.ko` (the out-of-tree RTL8812AU driver, see [docs/06](../docs/06-build-from-source.md#out-of-tree-rtl8812au--8821au)) if that file exists, and then prefers the USB interface (`mon wlan1`). Only put a clang + CFI build there (`scripts/build-88XXau.sh`): a GCC build reboots the phone.
