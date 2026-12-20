# OnePlus 6 (enchilada) — Phonewave device profile

Phonewave-compatible device files for the OnePlus 6, adapted from
`denialwm/phonewave`'s `devices/<codename>/` layout:

- `device.toml` — hardware facts (sdm845, Samsung SOFEF00 AMOLED
  1080×2280 @ 60 Hz, Synaptics RMI4 touch, PMI8998 haptics, PM8998 RTC).
- `boot/tail/` — packed after the boot payload in the boot image's EROFS tail,
  mounted read-only at `/usr/lib/modules/7.1.0-rc1-sdm845/` by the
  initramfs (where Phonewave's services look for a boot-image tail):
  - `phone.conf` turns on `dmail`, `sensors=sdsp` and `rtc-offset`.
  - `dmail/device.toml` has the SDM845 IPA v3.5.1 endpoints derived from
    mainline `ipa_data-v3.5.1.c` (`rx = 2`, `tx = 10`); untested on phone.
  - `denial/outputs.conf` names the internal 1080×2280 @ 60 Hz panel for
    Denial.
  - `braun/imx519.toml`, `braun/imx376.toml` and `braun/imx371.toml` set the
    rear roles and override the camera rotation reported by the pmOS DTB
    (which stores the counter-clockwise correction where V4L2 expects the
    clockwise mounting rotation), so previews render upright instead of 180°
    upside down.
  - `steinerd/top` sets the sensor-core axis pointing at the screen's top
    edge to `+y`, confirmed with `steinerctl raw accel 25` while holding the
    phone upright in portrait.
  - The image also ships the Adreno a630 GPU firmware (`a630_gmu.bin`,
    `a630_sqe.fw` from pmOS, plus the device-signed `a630_zap.mbn` from
    `firmware-oneplus-sdm845`) and regenerates the kernel module
    dependency/alias metadata with `depmod`.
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
  - `/etc/wireplumber/wireplumber.conf.d/60-enchilada.conf` forces the
    OnePlus 6 card to S16LE: PipeWire otherwise selects S24_LE, which this
    sdm845 DSP plays back far quieter than S16LE (the same workaround
    `51-phone-audio.conf` applies to the Moto G42).
- `rootfs-post/` — files copied after the Denial packages are installed, to
  override package content:
  - `/usr/lib/dmail/modem-setup` matches the pmOS kernel's MSS remoteproc
    (`4080000.remoteproc`, not named `modem`) and starts `rmtfs` and
    `tqftpserv` before powering the modem, so the WLFW QRTR service and
    `wlan0` come up.
  - `/etc/firefox/policies/policies.json` sets compact, dark, touch-friendly
    Firefox defaults; `/etc/chromium-flags.conf` launches Chromium on native
    Wayland with touch input enabled, and the Denial drop-in
    `/etc/systemd/system/denial.service.d/15-wayland-browsers.conf` sets
    `MOZ_ENABLE_WAYLAND=1` for Firefox.
  - `/usr/local/bin/droidloom-preinstall` is run by
    `/etc/systemd/user/droidloom.service.d/30-preinstall-apks.conf` after
    Droidloom starts; it installs any bundled APK still missing from the
    phone user's Android cell. The build bundles F-Droid as
    `/usr/share/oneplus-enchilada/apks/org.fdroid.fdroid.apk`.
  - The build precreates `/etc/skel/.local/share/applications` so Denial's
    launcher watches the user's application directory from session start;
    Droidloom's exported Android app entries then appear in the drawer
    without waiting for a periodic rescan.

Sensor axis orientation is calibrated: upright portrait reads +9.8 on the
sensor Y axis, and `boot/tail/steinerd/top` contains `+y`.

The initramfs provides the rescue early userspace needed by this device
configuration (Phonewave-derived fastboot, dropbear SSH, ACM serial shell and
framebuffer instructions; writes only `userdata` + active-slot `boot`).

Verified on the phone: display/GPU through Denial setup mode, setup completing
into the first user, FastRPC ADSP/CDSP/SLPI and `steinerctl` sensor list, the
`sdm845` audio card with HiFi and Voice Call UCM verbs, hapticd, USB ECM/ACM
and SSH, slot-success marking, and Wi-Fi on 2.4 GHz and 5 GHz (channel 124)
with the modem remoteproc and WLFW service up. The phone-ready app set and
Droidloom (including GApps) are installed and `droidloomd` reports Android
ready. Still missing for a full Phonewave device: actual audio playback/mic/
Voice Call validation, telephony/SMS/data/VoLTE, Droidloom app UI validation,
and camera tuning; optionally migrate to Phonewave's upstream
`image/init-boot` / `image/boot-tail` layout for upstream parity.
