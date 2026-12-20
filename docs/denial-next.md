# From bare Arch Linux ARM to Denial Mobile on the OnePlus 6

## Status

- Stage 1 (bare ALARM base with USB networking): done (`ENCHILADA_DENIAL=0`).
- Stage 2 (Denial + apps + Phonewave system package rootfs): done in this
  repo (`ENCHILADA_DENIAL=1`, the default). The rootfs now installs from
  Denial's signed repositories before Arch Linux ARM's, uses the pinned
  Denial repository key, runs `phonewave-system`'s repository/NoExtract
  setup and first-boot `setup-session`, and installs Droidloom
  (`droidloom-runtime`, `droidloom-image`, `droidloom-gapps` from the unsigned
  Droidloom repository) by default; set `ENCHILADA_DROIDLOOM=0` to omit it.
- Stage 3 (Phonewave device profile): `device/oneplus-enchilada/`
  carries `device.toml` (verified against the pmOS 7.1-rc1 DTB/panel and
  pm8xxx/pm8998 nodes), `boot/tail/phone.conf` (enables `dmail`,
  `sensors=sdsp` and `rtc-offset`), an SDM845 IPA v3.5.1
  `dmail/device.toml` derived from mainline `ipa_data-v3.5.1.c`,
  `denial/outputs.conf` for the 1080×2280 @ 60 Hz panel, the PMI8998
  haptics udev rule, a device-specific `stock-sensors` helper/drop-in
  serving the stock sensor config/registry from `firmware-oneplus-sdm845`'s
  `/usr/share/qcom` files (the phone has no `super` partition), the
  sdm845-mainline OnePlus 6 ALSA UCM profile (`OnePlus/enchilada`, HiFi and
  Voice Call, `conf.d/sdm845/OnePlus 6.conf`), and `boot/tail/steinerd/top`
  (`+y`, calibrated on the phone). The build runs `depmod` to replace the
  pmOS APK's empty module dependency/alias metadata, merges the Adreno a630
  GPU firmware (`a630_gmu.bin`, `a630_sqe.fw`) from pmOS into the rootfs,
  builds the EROFS boot tail (kernel modules + device tail) with `mkfs.erofs`,
  appends it to `boot.img` after the boot payload, and mounts it at
  `/usr/lib/modules` from the initramfs (which loads the kernel's `erofs.ko`);
  the Denial rootfs carries no kernel modules. The boot image appends the DTB
  to the gzip kernel (`Image.gz-dtb`) as pmOS deviceinfo expects, with the
  `wcn3990-pmu` node's rejected PM8998 GPIO3 pinctrl state removed so the
  Wi-Fi pwrseq probe succeeds. The initramfs also carries Phonewave-derived
  rescue early userspace (fastboot on FunctionFS, ACM serial shell, dropbear
  SSH, framebuffer instructions) that stays in rescue when `userdata` has no
  system, `/etc/phone-rescue` exists, a volume key is held, or
  `/etc/stay-in-rescue` is present; its fastboot writes only `userdata` and the
  active slot's `boot`. It installs the rootfs part and copies `/usr/share/qcom`
  from the firmware package. The rootfs drops ALARM's `alarm` account (UID
  1000) so Denial's first-user setup completes, and carries a `rootfs-post`
  override of `/usr/lib/dmail/modem-setup` that matches the pmOS MSS remoteproc
  and starts `rmtfs`/`tqftpserv` before powering the modem. The build also
  patches linux-firmware's WCN3990 `oneplus_sdm845` board-2 entry to the
  world-roaming regulatory domain (recomputing its bdwlan XOR checksum) so
  EU/5 GHz channels work. `/etc/pacman.conf` gets `DisableSandbox` because the
  pmOS kernel is built without Landlock, so pacman's download sandbox would
  otherwise fail immediately, and the unused ALARM `linux-aarch64` package is
  removed so its mkinitcpio preset cannot break `pacman` hooks.
- Verified on the phone (2026-12-20): systemd runs with no failed units,
  `slot-success.service` marks slot A successful, Denial starts on `DSI-1`
  with Adreno 630/Turnip Vulkan and direct KMS scanout, setup completes and
  creates the first user, FastRPC boots ADSP/CDSP/SLPI, `steinerctl list`
  shows the sensors, the `sdm845` sound card exposes HiFi/Voice Call UCM verbs,
  hapticd finds the actuator, USB ECM/ACM networking and SSH work, `dmail`
  brings up `rmtfs`/`tqftpserv` and the modem, and Wi-Fi scans and connects on
  2.4 GHz and 5 GHz (channel 124/5620 MHz) with DHCP.
- Still open: telephony/SMS/data/VoLTE validation, actual audio playback/mic
  and Voice Call testing, camera tuning, automatic updates, suspend/Bluetooth
  audio, UI validation of a Droidloom Android app and optionally
  linux-perpetua. Droidloom service is running and reports Android ready.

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
| Boot ALARM over USB on enchilada (this repo) | done, verified on phone (2026-12-20) |
| Add Denial repos + `denial`, apps, `phonewave-system` to the rootfs (this repo) | done (`denial/`, `scripts/make-rootfs.sh`) |
| Add Droidloom Android runtime (unsigned repo, with GApps) | included by default via `ENCHILADA_DROIDLOOM=1`; service running, Android app UI still to validate |
| Port Phonewave `devices/oneplus-enchilada/`: `device.toml` hardware facts, UCM/voice profile, udev/haptics/rtc units, and a boot image (kernel + modules erofs tail) | done, verified on phone (2026-12-20) |
| Suspend, telephony/data/voice validation, camera tuning | weeks |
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
   - Sensors (done): `steinerctl list` shows accel/gyro/magnetometer/light/
     proximity on the phone; upright portrait reads +9.8 on Y, so
     `boot/tail/steinerd/top` is `+y`.
   - Audio: the bundled OnePlus 6 UCM covers HiFi speaker/headphones/mics
     and Voice Call earpiece/mic and `alsaucm -c sdm845 list _verbs` shows
     both verbs on the phone; still test actual playback/mic and callaudio
     switching, and the Voice Call path needs the modem and Q6Voice.
   - Boot image (done): the DTB is appended to the gzip kernel (`Image.gz-dtb`),
     and the build runs `depmod` (the pmOS APK ships empty module metadata),
     merges Adreno a630 GPU firmware, and packs the kernel modules and device
     tail into an EROFS filesystem (`mkfs.erofs`, ~23 MiB) appended to
     `boot.img` after the ramdisk, fitting the 64 MiB boot partition (header v0,
     total ~40 MiB). The initramfs loads the kernel's `erofs.ko`, finds the
     active `boot` partition, computes the tail offset from the header and
     checks the EROFS magic, then mounts it at `/usr/lib/modules`; the Denial
     rootfs carries no kernel modules.
   - Rescue early userspace (done): `initramfs/init` stays as PID 1 in
     rescue and serves Phonewave-style fastboot on USB FunctionFS, SSH
     (`10.77.71.2`), an ACM serial shell, and instructions on the
     bootloader's framebuffer, using static helpers from
     `initramfs/rescue/` and the kernel's `evdev` + gadget function modules
     embedded in the initramfs. Fastboot writes only `userdata` and the
     active slot's `boot`, and learns the slot from the tail-bearing boot
     partition when the bootloader passes none.
   - Reset/setup (done): ALARM's `alarm` account is removed so Denial setup's
     `first-user` creates the first user instead of looping.
   - Wi-Fi/modem (done): the DTB drops the rejected `wcn3990-pmu` pinctrl
     state; `rootfs-post/usr/lib/dmail/modem-setup` starts `rmtfs`/`tqftpserv`
     before the modem rproc; and `scripts/patch-wcn3990-board.py` sets the
     WCN3990 `oneplus_sdm845` board-2 entry to the world-roaming regdomain.
     On the phone `wlan0` comes up automatically and connects on 2.4 GHz and
     5 GHz (channel 124/5620 MHz).
   - Still open for boot: optionally migrate to Phonewave's upstream
     `image/init-boot` / `image/boot-tail` layout for upstream parity;
     stock firmware remains in the rootfs rather than being bound from
     stock partitions.
   - Model the finished directory on `denialwm/phonewave:devices/aston`
     (or another sdm845-era device) so it can be submitted upstream.

2. **Kernel path**
   - Short term: keep the pmOS `linux-postmarketos-qcom-sdm845` 7.1-rc1
     kernel (boots today). The unused ALARM `linux-aarch64` package is
     removed from the rootfs so pacman does not update it or run its broken
     mkinitcpio preset.
   - Long term: add `devices/enchilada` to `denialwm/linux-perpetua` with
     the `/chosen/fdt-handoff` node for the stock OnePlus 6 dtbo/FDT,
     `arch/arm64/configs/sdm845.config` fragment and an `android-v2` boot
     adapter test; then switch the boot image to that kernel.

3. **First-boot / hardware bring-up**
   - Done on the phone: systemd reaches multi-user with no failed units,
     `denial.service` runs on the Adreno 630 panel, setup completes and creates
     the first user, SSH works at `10.77.71.2`, `slot-success.service` marks
     slot A successful, `steinerctl`/audio card/UCM/hapticd are up,
     `dmail` + `rmtfs`/`tqftpserv` bring up the modem and Wi-Fi, and
     `pacman -Syu` works with the sandbox disabled for the Landlock-less
     kernel and the ALARM kernel package removed; Denial's Packages store
     (`denial-packages`, which shares `/etc/pacman.conf`) installs and
     removes packages.
   - Still verify actual audio playback/mic/Voice Call,
     telephony/SMS/data/VoLTE, and suspend.
   - Camera tuning remains.

4. **Flashing**
   - Keep the safe pattern from `scripts/flash-enchilada.sh`: active slot
     only, boot + userdata, hash check, no slot switch.
   - The rescue fastboot in the initramfs speaks the same protocol and
     writes only `userdata` + active-slot `boot`, so the same script works
     from rescue (except `--erase-dtbo`, which needs the bootloader's
     fastboot). Denial's upstream `init_boot` flow remains for its own boot
     images; this repo stays on Android-v0 `boot.img`.
