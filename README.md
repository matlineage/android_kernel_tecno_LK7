# Kernel for the Tecno Pova 8 Pro (LK7)

Google's kernel for this phone, built by ourselves, with the stock drivers.

**Status: phase 0 done, it builds and passes the check. Never booted.**

The stock kernel is Google's own build `6.1.157-android14-11-ga8b0b542991e-ab15601211`,
unmodified. `build.sh` uses the same source commit and the same compiler. The drivers
are separate files in vendor_boot, vendor_dlkm, odm_dlkm and system_dlkm. They stay
stock: Tecno has not published the LK7 source, and parts of it (the display helper
`vis_display`, the touch layer `adaptive-ts`, the storage drivers) are nowhere to be found.

## Build

    ./build.sh

It lists missing packages, downloads the source and compiler, builds, checks the result
and writes `out/boot.img`. Set `JOBS=4` to limit it. If it does not end with a checksum
of `boot.img`, do not flash anything.

| | |
|---|---|
| `config/lk7.config` | our settings, with the reason for each |
| `patches/*.patch` | our changes to the source, applied in order (none yet) |
| `stock/` | settings of the stock kernel, and the 3383 symbols the stock drivers need |
| `tools/check_kernel.py` | compares a build with `stock/`. `PASS` means the drivers can load, not that everything works |
| `tools/make_boot.sh` | packs `boot.img` |

## Phases

Go to the next phase only when everything in the current one works. Keep the `boot.img`
of every phase.

### Phase 0: build, no phone

- [x] `build.sh` finishes and the check says `PASS`
- [x] "settings that differ from stock" is 0, or every line has a known reason

### Phase 1: boot our build of the same kernel

The only intended change is `MODULE_SIG_PROTECT`, see `config/lk7.config`. Problems in
this phase come from the build, not from new features.

- [ ] boots, `adb shell uname -r` ends in `-lk7`
- [ ] same number of modules as before: `adb shell 'wc -l < /proc/modules'`
- [ ] no new driver errors: `adb shell dmesg | grep -iE 'disagrees|unknown symbol|protected'`
- [ ] screen, touch, fingerprint, LED matrix
- [ ] Wi-Fi, Bluetooth, mobile data, calls, GPS, NFC
- [ ] sound, microphone, cameras, sensors
- [ ] charging, fast charging, sleep (battery drain overnight)
- [ ] a day of normal use without a reboot

### Phase 2: our own changes

One patch or setting at a time, each with the phase 1 list. The check must still say
`PASS`: options that change kernel structures break the stock drivers.

### Phase 3: drivers from source

Replace one stock driver at a time with one built from Tecno's MT6878 source (Pova 7 and
Camon 40 Pro). Start with something harmless like the LED controller. Leave storage,
charging and power for last or never: mistakes there can damage data or hardware.

### Phase 4: ship it with LineageOS

Use this `boot.img` in the device tree instead of the stock one.

## Test on the phone

Only `boot_b` changes. Settings and data are not touched, and stock comes back with one
command. The bootloader must be unlocked, because the image is not signed.

Before the first test:

1. Back up what matters. A kernel can damage data, even if this one should not.
2. Save the current state to compare with:
   `adb shell 'uname -r; cat /proc/modules' > before.txt` and `adb shell dmesg > dmesg.txt`
3. Have the **stock `boot_b.img`** on the computer and check that it is the one on the
   phone. As root: `adb shell 'head -c 67108864 /dev/block/by-name/boot_b | sha256sum'`
4. Know how to get into fastboot with the **buttons**, and try it. If the kernel does not
   start, adb will not be there to do it.

Then:

    adb reboot bootloader
    fastboot getvar current-slot                  # must say b
    fastboot flash boot_b out/boot.img
    fastboot reboot

Back to stock, from fastboot:

    fastboot flash boot_b boot_b.img
    fastboot set_active b
    fastboot reboot

Slot a does not boot on this phone. After failed starts the bootloader may switch to it,
`set_active b` switches back.

If it does not start, look for the log of the failed start after going back to stock:
`adb shell ls /sys/fs/pstore`.

Whether the bootloader can start a kernel without flashing it (`fastboot boot`) is not known.
