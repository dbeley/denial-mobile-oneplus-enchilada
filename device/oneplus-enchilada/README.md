# OnePlus 6 (enchilada) — Phonewave device profile

Phonewave-compatible device files for the OnePlus 6, adapted from
`denialwm/phonewave`'s `devices/<codename>/` layout:

- `device.toml` — hardware facts (sdm845, Samsung SOFEF00 AMOLED
  1080×2280 @ 60 Hz, Synaptics RMI4 touch, PMI8998 haptics, PM8998 RTC).
- `boot/tail/` — files installed into the running kernel release directory
  (`/usr/lib/modules/7.1.0-rc1-sdm845/` in this build, where Phonewave's
  services look for a boot-image tail):
  - `phone.conf` turns on `dmail` and `rtc-offset`; `sensors=sdsp` is
    commented out because Phonewave's `stock-sensors` expects logical
    partitions in `super`, while the OnePlus 6 has physical
    `vendor_a`/`odm_a` partitions.
  - `dmail/device.toml` has the SDM845 IPA v3.5.1 endpoints derived from
    mainline `ipa_data-v3.5.1.c` (`rx = 2`, `tx = 10`); untested on phone.
  - `denial/outputs.conf` names the internal 1080×2280 @ 60 Hz panel for
    Denial.
- `rootfs/` — device rootfs files copied into the image (the PMI8998
  haptics udev tag for `hapticd`).

Still missing for a full Phonewave device: stock-firmware bindings adapted
to the physical vendor/odm/modem partitions, an sdm845 audio UCM and voice
profile, camera tuning, and packing the tail into the boot image with
Phonewave's early userspace (`image/init-boot` / `image/boot-tail`).
