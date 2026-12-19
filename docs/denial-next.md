# From bare Arch Linux ARM to Denial Mobile on the OnePlus 6

## Status

- Stage 1 (bare ALARM base with USB networking): done (`ENCHILADA_DENIAL=0`).
- Stage 2 (Denial + apps + Phonewave system package rootfs): done in this
  repo (`ENCHILADA_DENIAL=1`, the default). The rootfs now installs from
  Denial's signed repositories before Arch Linux ARM's, uses the pinned
  Denial repository key, runs `phonewave-system`'s repository/NoExtract
  setup and first-boot `setup-session`, and can optionally add Droidloom
  (`ENCHILADA_DROIDLOOM=1`).
- Stage 3 (Phonewave device profile): `device/oneplus-enchilada/`
  carries `device.toml` (verified against the pmOS 7.1-rc1 DTB/panel and
  pm8xxx/pm8998 nodes), `boot/tail/phone.conf` (enables `dmail`,
  `sensors=sdsp` and `rtc-offset`), an SDM845 IPA v3.5.1
  `dmail/device.toml` derived from mainline `ipa_data-v3.5.1.c`,
  `denial/outputs.conf` for the 1080×2280 @ 60 Hz panel, the PMI8998
  haptics udev rule, a device-specific `stock-sensors` helper/drop-in
  serving the stock sensor config/registry from `firmware-oneplus-sdm845`'s
  `/usr/share/qcom` files (the phone has no `super` partition), and the
  sdm845-mainline OnePlus 6 ALSA UCM profile (`OnePlus/enchilada`, HiFi and
  Voice Call, `conf.d/sdm845/OnePlus 6.conf`). The build builds the EROFS
  boot tail (kernel modules + device tail) with `mkfs.erofs`, appends it to
  `boot.img` after the DTB, and mounts it at `/usr/lib/modules` from the
  initramfs (which loads the kernel's `erofs.ko`); the Denial rootfs carries
  no kernel modules. The initramfs also carries Phonewave-derived rescue
  early userspace (fastboot on FunctionFS, ACM serial shell, dropbear SSH,
  framebuffer instructions) that stays in rescue when `userdata` has no
  system, `/etc/phone-rescue` exists, a volume key is held, or
  `/etc/stay-in-rescue` is present; its fastboot writes only `userdata` and
  the active slot's `boot`. It installs the rootfs part and copies
  `/usr/share/qcom` from the firmware package.
- Still open: camera tuning, sensor axis calibration (`steinerd/top`), and
  hardware validation of modem, audio, sensors and Voice Call. The phone
  still needs these to become a usable daily Denial device.

## Short answer to "how hard is it?"

Denial Mobile itself is **not a separate OS port**: Denial's own image builder
produces one generic Arch Linux ARM `userdata.img` and needs from the phone
only:

1. a working mainline kernel on the active boot partition (Perpetua in
   Denial's builds, or the sdm845-mainline 7.x kernel used here),
2. Phonewave's device files (`devices/<codename>/`: `device.toml`, boot
   image tail with modules/firmware, rootfs tweaks),
3. the Arch packages from `packages.denialwm.org` (`[denial]` and
   `[denial-phone]`: compositor, apps, Droidloom, phonewave-system,
   droidloom, callaudio, etc.) and the init_boot early userspace.

So on top of this base the work is roughly:

| Step | Effort |
|---|---|
| Boot ALARM over USB on enchilada (this repo) | done/being tested |
| Add Denial repos + `denial`, apps, `phonewave-system` to the rootfs (this repo) | done (`denial/`, `scripts/make-rootfs.sh`) |
| Add Droidloom Android runtime (unsigned repo, opt-in) | done behind `ENCHILADA_DROIDLOOM=1`; needs boot testing |
| Port Phonewave `devices/oneplus-enchilada/`: `device.toml` hardware facts, UCM/voice profile, udev/haptics/rtc units, and a boot image (kernel + modules erofs tail) | ~1–2 weeks |
| Suspend, modem/data/voice, camera tuning, Droidloom setup | weeks |
| Optional: replace the pmOS kernel with a Linux Perpetua build (`devices/enchilada/{device,kernel.config}` + `/chosen/fdt-handoff` in the DTS, `devices/handoff/test` + `devices/check`) | ~1–3 weeks |

The hard blockers are the same as on every sdm845 mainline phone (no
fingerprint, partial camera), not the distro plumbing.

## Concrete next steps in this repo

1. **Finish Phonewave device files (`device/oneplus-enchilada/`)**
   - Done: `device.toml`, `boot/tail/phone.conf` (`dmail`, `sensors=sdsp`,
     `rtc-offset`), `boot/tail/dmail/device.toml` (SDM845 IPA v3.5.1
     endpoints), `boot/tail/denial/outputs.conf`, the PMI8998 haptics udev
     rule, the `stock-sensors` helper/drop-in serving the firmware
     package's sensor config and registry, and build installation into the
     rootfs and the boot image's EROFS tail.
   - Sensors: verify `steinerctl list` shows accel/gyro/light/proximity and
     calibrate `steinerd/top` (`+x`, `-x`, `-y` or `+y`) with
     `steinerctl raw accel 25` on the phone; add `boot/tail/steinerd/top`.
   - Audio: the bundled OnePlus 6 UCM covers HiFi speaker/headphones/mics
     and Voice Call earpiece/mic; verify `alsaucm`/PipeWire profiles and
     callaudio switching on the phone. The call path also needs the modem
     and Q6Voice.
   - Boot image (done): the build packs the kernel modules and device tail
     into an EROFS filesystem (`mkfs.erofs`, ~23 MiB) appended to `boot.img`
     after the DTB, fitting the 64 MiB boot partition (header v0, total
     ~40 MiB). The initramfs loads the kernel's `erofs.ko`, finds the active
     `boot` partition, computes the tail offset from the header and checks
     the EROFS magic, then mounts it at `/usr/lib/modules`; the Denial
     rootfs carries no kernel modules.
   - Rescue early userspace (done): `initramfs/init` stays as PID 1 in
     rescue and serves Phonewave-style fastboot on USB FunctionFS, SSH
     (`10.77.71.2`), an ACM serial shell, and instructions on the
     bootloader's framebuffer, using static helpers from
     `initramfs/rescue/` and the kernel's `evdev` + gadget function modules
     embedded in the initramfs. Fastboot writes only `userdata` and the
     active slot's `boot`, and learns the slot from the tail-bearing boot
     partition when the bootloader passes none.
   - Still open for boot: optionally migrate to Phonewave's upstream
     `image/init-boot` / `image/boot-tail` layout for upstream parity;
     stock firmware remains in the rootfs rather than being bound from
     stock partitions.
   - Model the finished directory on `denialwm/phonewave:devices/aston`
     (or another sdm845-era device) so it can be submitted upstream.

2. **Kernel path**
   - Short term: keep the pmOS `linux-postmarketos-qcom-sdm845` 7.1-rc1
     kernel (boots today). The ALARM root also has an unused ALARM kernel
     package that pacman updates; consider excluding it from the image once
     the boot path is final.
   - Long term: add `devices/enchilada` to `denialwm/linux-perpetua` with
     the `/chosen/fdt-handoff` node for the stock OnePlus 6 dtbo/FDT,
     `arch/arm64/configs/sdm845.config` fragment and an `android-v2` boot
     adapter test; then switch the boot image to that kernel.

3. **First-boot / hardware bring-up**
   - Boot the Denial-enabled image and check that `denial.service` reaches
     setup mode, SSH works at `10.77.71.2`, and the shared Phonewave
     services don't break boot on sdm845 (`mesa-denial` is currently the
     upstream shared package set; verify the Adreno 630 path or pin a
     different Mesa).
   - Verify `pacman-keyring.service` creates the phone's keyring and
     `pacman -Syu` works with the Denial repos first.
   - Check `steinerctl list`/`steinerctl raw accel 25` on the phone and add
     the calibrated `steinerd/top` axis; check `dmailctl` modem setup with
     the IPA data-path file.
   - Then add modem/telephony, audio UCM, suspend and camera work per the
     Phonewave device port.

4. **Flashing**
   - Keep the safe pattern from `scripts/flash-enchilada.sh`: active slot
     only, boot + userdata, hash check, no slot switch.
   - The rescue fastboot in the initramfs speaks the same protocol and
     writes only `userdata` + active-slot `boot`, so the same script works
     from rescue (except `--erase-dtbo`, which needs the bootloader's
     fastboot). Denial's upstream `init_boot` flow remains for its own boot
     images; this repo stays on Android-v0 `boot.img`.
