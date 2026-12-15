# From bare Arch Linux ARM to Denial Mobile on the OnePlus 6

## Short answer to "how hard is it?"

Stage 1 (this repo: a booting ALARM base with USB networking) removes the
kernel/boot/rootfs unknowns. Denial Mobile itself is **not a separate OS
port**: Denial's own image builder produces one generic Arch Linux ARM
`userdata.img` and needs from the phone only:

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
| Add `archlinuxarm-keyring` + Denial pacman repos and install `denial`, apps, Droidloom, phonewave-system on a copy of the rootfs | days |
| Port Phonewave `devices/oneplus-enchilada/`: `device.toml` hardware facts, UCM/voice profile, udev/haptics/rtc units, and a boot image (kernel + modules erofs tail) | ~1–2 weeks |
| Suspend, modem/data/voice, camera tuning, Droidloom setup | weeks |
| Optional: replace the pmOS kernel with a Linux Perpetua build (`devices/enchilada/{device,kernel.config}` + `/chosen/fdt-handoff` in the DTS, `devices/handoff/test` + `devices/check`) | ~1–3 weeks |

The hard blockers are the same as on every sdm845 mainline phone (no
fingerprint, partial camera), not the distro plumbing.

## Concrete next steps in this repo

1. **Install Denial repos into the rootfs overlay**
   - Add `etc/pacman.d/denial.conf` (or a separate pacman config):
     `[denial] Server = https://packages.denialwm.org/arch/$arch`,
     `[denial-phone] Server = https://packages.denialwm.org/phone/$arch`,
     plus the Denial key from `phonewave/image/rootfs/usr/share/phonewave-system/denial-repo-key.asc`.
   - Run pacman for the aarch64 rootfs (qemu-user) or add a `nix` derivation
     that uses `image/build` from `denialwm/phonewave` (which already runs
     ARM pacman/hooks through qemu in a user namespace).
2. **Device files**
   - Create `phones/oneplus-enchilada/` modelled on
     `denialwm/phonewave:devices/aston`:
     - `device.toml`: codename, model, soc sdm845, dtb
       `qcom/sdm845-oneplus-enchilada`, display 1080×2280, touch controller
       (RMI4 / `rmi_i2c`), haptics (`qcom-spmi-haptics`), audio UCM.
     - `boot/`: wrap this repo's `boot.img` (or a Perpetua kernel with modules
       erofs tail) using Denial's `devices/boot/android-*` tooling (OnePlus 6
       is pre-GKI, header v0/v2, no `init_boot`).
     - `rootfs/`: enable `zram-swap`, `rtc-offset`, `hapticd`,
       `callaudio`/UCM config, USB gadget setup consistent with Denial's
       initramfs.
3. **Kernel path**
   - Short term: keep the pmOS `linux-postmarketos-qcom-sdm845` 7.1-rc1
     kernel (boots today).
   - Long term: add `devices/enchilada` to `denialwm/linux-perpetua` with
     the `/chosen/fdt-handoff` node for the stock OnePlus 6 dtbo/FDT,
     `arch/arm64/configs/sdm845.config` fragment and an `android-v2` boot
     adapter test; then switch the boot image to that kernel.
4. **Flashing**
   - Keep the safe pattern from `scripts/flash-enchilada.sh`: active slot
     only, boot + userdata, hash check, no slot switch.
