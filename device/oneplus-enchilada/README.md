# OnePlus 6 (enchilada) — Phonewave device profile

Phonewave-compatible device files for the OnePlus 6, adapted from
`denialwm/phonewave`'s `devices/<codename>/` layout:

- `device.toml` — hardware facts (sdm845, Samsung SOFEF00 AMOLED
  1080×2280 @ 60 Hz, Synaptics RMI4 touch, PMI8998 haptics, PM8998 RTC).
- `boot/tail/` — packed after the kernel/DTB in the boot image's EROFS tail,
  mounted read-only at `/usr/lib/modules/7.1.0-rc1-sdm845/` by the
  initramfs (where Phonewave's services look for a boot-image tail):
  - `phone.conf` turns on `dmail`, `sensors=sdsp` and `rtc-offset`.
  - `dmail/device.toml` has the SDM845 IPA v3.5.1 endpoints derived from
    mainline `ipa_data-v3.5.1.c` (`rx = 2`, `tx = 10`); untested on phone.
  - `denial/outputs.conf` names the internal 1080×2280 @ 60 Hz panel for
    Denial.
- `rootfs/` — device rootfs files copied into the image:
  - the PMI8998 haptics udev tag for `hapticd`;
  - a drop-in for `hexagonrpcd-stock-sensors@.service` and the
    device-specific `stock-sensors` helper. The OnePlus 6 has physical
    `vendor_a`/`odm_a` partitions (no `super`), so Phonewave's super-based
    reader cannot stage its sensor files. The helper instead serves the
    stock sensor configs and registry shipped by postmarketOS'
    `firmware-oneplus-sdm845` package under
    `/usr/share/qcom/sdm845/OnePlus/oneplus6/sensors`, and overlays the
    persist partition's registry/factory data when `run-persist.mount`
    makes it available.
  - the OnePlus 6 ALSA UCM profile (`/usr/share/alsa/ucm2/OnePlus/enchilada`)
    with the card-name symlinks for the `sdm845` sound card, vendored from
    the sdm845-mainline `alsa-ucm-conf` tree (BSD-3-Clause, commit
    `1b8d290e5aa2ca16b7f2fa8d74910ad19ef88b3a`). It provides HiFi
    (Speaker on MAX98927 via QUAT_MI2S, bottom/top/headset mics on WCD9340
    SLIMBUS) and Voice Call (earpiece on WCD9340 RX0 + bottom mic) profiles;
  - a systemd preset disabling `alsa-restore.service`/`alsa-state.service`
    so a stale mixer state does not override the UCM boot sequence and leave
    the speaker silent.

Sensor axis orientation (`steinerd/top`) is not calibrated yet: it defaults
to `+y`. On the phone, stand it upright and check `steinerctl raw accel 25`,
then add `boot/tail/steinerd/top` (`+x`, `-y`, `-x` or `+y`).

The initramfs provides the rescue early userspace needed by this device
configuration (Phonewave-derived fastboot, dropbear SSH, ACM serial shell and
framebuffer instructions; writes only `userdata` + active-slot `boot`).

Still missing for a full Phonewave device: camera tuning and on-phone
validation of the audio/sensor/modem routes; optionally migrating to
Phonewave's upstream `image/init-boot` / `image/boot-tail` layout for upstream
parity.
