# 1. Unlock the bootloader

**Starting point:** a stock, unrooted Moto G 5G (2024) on Motorola's Android.
**End point:** bootloader unlocked; the phone shows an "unlocked" warning screen at boot.

> ⚠️ **Unlocking factory-resets the phone.** Back up photos, 2FA apps (export or transfer your authenticator *before* you start) and anything else you care about.

## 0. Confirm it's a `fogo`

Settings → About phone → Model should be **moto g 5G – 2024** (XT2417-x). With USB debugging on (step 2 below):

```bash
adb shell getprop ro.product.device     # -> fogo
```

Variants sold by carriers (especially many US carrier models) **cannot** be unlocked: Motorola won't issue a code. Check before going further. If "OEM unlocking" is greyed out after the phone has been online for a while, your unit probably isn't eligible.

## 1. Install platform tools on your PC

```bash
# Debian / Kali / Ubuntu
sudo apt install android-tools-adb android-tools-fastboot
# or the newest from Google: https://developer.android.com/tools/releases/platform-tools
adb version && fastboot --version
```

Use a good USB-C **data** cable plugged straight into the PC (no hub).

## 2. Enable developer options

1. Settings → About phone → tap **Build number** 7 times.
2. Settings → System → Developer options:
   - **OEM unlocking** → on (needs internet; may need a Motorola/Google account signed in)
   - **USB debugging** → on
3. Plug in and accept the RSA prompt on the phone:
   ```bash
   adb devices        # -> <serial>  device
   ```

## 3. Get the unlock data

```bash
adb reboot bootloader
fastboot devices                    # phone listed?
fastboot oem get_unlock_data
```

The output looks like five lines prefixed with `(bootloader)`. Join them into **one string with no spaces or prefixes**. For example:

```
(bootloader) 0A40040192024205#4C4D3556313230
(bootloader) 30373731363031303332323239#BD00
(bootloader) 8A672BA4746C2CE02328A2AC0C39F95
(bootloader) 1A3E5#1F53280002000000000000000
(bootloader) 0000000
```
becomes `0A40040192024205#4C4D355631323030373731363031303332323239#BD008A672BA4746C2CE02328A2AC0C39F951A3E5#1F532800020000000000000000000000`

## 4. Request the code from Motorola

1. Go to Motorola's **Unlock Your Bootloader** page (search "motorola unlock bootloader"; it's on `motorola.com` / `en-us.support.motorola.com`) and sign in with a Motorola ID.
2. Paste the string and click **Can my device be unlocked?**
3. Agree to the terms and **Request Unlock Key**. The code arrives by email.

## 5. Unlock

```bash
fastboot oem unlock <UNLOCK_CODE>
fastboot oem unlock <UNLOCK_CODE>   # Motorola usually asks you to run it twice to confirm
```

Confirm on the phone with the volume and power keys if prompted. The phone wipes itself and reboots.

## Verify

```bash
fastboot getvar unlocked            # -> unlocked: yes
# after it boots (set up Developer options + USB debugging again):
adb shell getprop ro.boot.verifiedbootstate    # -> orange
```

From now on every boot shows a "bootloader unlocked" warning. That's expected.

**Next:** [2. Install LineageOS](02-install-lineageos.md)
