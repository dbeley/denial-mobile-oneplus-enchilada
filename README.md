# OnePlus 6 (enchilada) — Arch Linux ARM base

NixOS-first, reproducible build of a **bare Arch Linux ARM (aarch64)** system
for the OnePlus 6, intended as the stepping stone to Denial Mobile on this
phone. Everything needed to build and flash comes from the flake; nothing
from Arch/Debian hosts is required.

What the build produces in `out/oneplus-enchilada/`:

| File | What it is |
|---|---|
| `rootfs.img` | Android-sparse ext4 image, label `ALARM`, flashed to `userdata` |
| `boot.img` | header v0 boot image: mainline sdm845 kernel (`7.1.0-rc1-sdm845`), `sdm845-oneplus-enchilada.dtb` in `second`, minimal initramfs |
| `flash.sh` | standalone copy of the flash script |
| `oneplus-enchilada.sha256` | checksums of `boot.img` and `rootfs.img` |

The rootfs is the official generic Arch Linux ARM aarch64 tarball (pinned by
hash) plus a small overlay: sshd enabled with root login over the USB gadget
network, `systemd-networkd` on `usb0` (172.16.42.1/24), an ECM+ACM USB gadget
unit, serial getty on `ttyMSM0`/`ttyGS0`, and the OnePlus 6 mainline kernel
modules + firmware (from postmarketOS' `linux-postmarketos-qcom-sdm845` and
`firmware-oneplus-sdm845` packages).

## Build and flash on NixOS

```sh
nix run .#build-enchilada
nix run .#flash-enchilada -- ./out/oneplus-enchilada
```

Useful environment variables:

| Variable | Default | Purpose |
|---|---|---|
| `ENCHILADA_OUT` | `./out/oneplus-enchilada` | output directory |
| `ENCHILADA_ROOTFS_SIZE` | `6G` | ext4 filesystem size (the userdata partition is larger; resize later) |

NixOS prerequisites for fastboot (current nixpkgs):

```nix
environment.systemPackages = [ pkgs.android-tools ];
```

Systemd's built-in uaccess rules grant the logged-in user access to the
phone; `android-udev-rules` has been removed from nixpkgs in favour of them.
The flake apps already bundle `fastboot`, so this line is only needed if you
also want `fastboot`/`adb` in your normal shell. On older NixOS releases
(where systemd did not yet ship those rules) the equivalent was adding
`android-udev-rules` to `services.udev.packages` and your user to
`adbusers`.

Then unplug/replug the phone or reload udev, put the phone in fastboot
(Volume Up + Power), and run the flash app. The flash script:
- verifies the sha256 file,
- checks `fastboot getvar product` is `enchilada`,
- writes only `boot_<active-slot>` and `userdata`,
- never changes slots and never touches bootloader/firmware partitions.

If the phone loops back to fastboot instead of booting, retry once with the
Android dtbo overlay erased on the active slot (postmarketOS recommends this
for mainline on enchilada):

```sh
nix run .#flash-enchilada -- ./out/oneplus-enchilada --erase-dtbo
```

## First boot

The kernel command line is `console=ttyMSM0,115200`; the initramfs finds the
GPT partition named `userdata` (via `/sys/class/block/sd*/uevent`), mounts
its ext4 root read-write and `switch_root`s into systemd.

Log in over USB:

1. On the NixOS host, find the new USB interface (`ip -br link`, usually
   `enp...` or `usb0`).
2. Give the host an address: `sudo ip addr add 172.16.42.2/24 dev <iface>`
   and `sudo ip link set <iface> up`.
3. `ssh root@172.16.42.1` — the Arch Linux ARM default root password is
   `root` (user `alarm` also exists with password `alarm`).

There is also a getty on the USB ACM serial node (host `/dev/ttyACM*`) and on
the debug UART kernel console.

Not provisioned in this first stage (see `docs/denial-next.md`): Wi-Fi,
modem/telephony, GUI/compositor, Denial packages, disk resize to the full
userdata partition, automatic update setup.

## How it works

- `flake.nix` pins the ALARM tarball, the pmOS kernel APK and the OnePlus
  firmware APK by SHA-256; builds the static-busybox initramfs with Nix.
- `scripts/build-enchilada.sh` extracts the APKs, packs `boot.img` with
  `mkbootimg`, then runs `scripts/make-rootfs.sh` under `fakeroot` so
  ownership and setuid bits are correct without root or user namespaces.
- `scripts/make-rootfs.sh` unpacks ALARM, applies `rootfs-overlay/`, adds
  kernel modules and firmware, enables the services, and writes a sparse
  ext4 image with `mke2fs -d` + `img2simg`.
- `scripts/flash-enchilada.sh` verifies hashes and flashes only the active
  slot's boot + userdata.

## Hardware status ceiling

Same as the shared mainline sdm845 OnePlus 6 support: display (though no
compositor installed yet), touch, USB, Wi-Fi (ath10k), Bluetooth, audio
(needs UCM), sensors work at kernel level; camera partial, fingerprint
unsupported, calls/VoLTE unverified. This repo's stage 1 only guarantees
the kernel/rootfs boot path and USB networking.
