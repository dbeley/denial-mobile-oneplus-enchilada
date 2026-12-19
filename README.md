# OnePlus 6 (enchilada) — Arch Linux ARM + Denial Mobile base

NixOS-first, reproducible build of an Arch Linux ARM (aarch64) system for the
OnePlus 6. By default the rootfs is a Denial Mobile / Phonewave system:
Denial's compositor and apps, `phonewave-system`, the shared Phonewave package
set, and Denial's signed pacman repositories. Set `ENCHILADA_DENIAL=0` for the
bare Arch Linux ARM base from stage 1.

Everything needed to build and flash comes from the flake; nothing from
Arch/Debian hosts is required.

What the build produces in `out/oneplus-enchilada/`:

| File | What it is |
|---|---|
| `rootfs.img` | Android-sparse ext4 image, label `ALARM`, flashed to `userdata` |
| `boot.img` | header v0 boot image: mainline sdm845 kernel (`7.1.0-rc1-sdm845`), `sdm845-oneplus-enchilada.dtb` in `second`, initramfs with rescue early userspace (fastboot, ACM shell, dropbear SSH, framebuffer status), and, in Denial builds, an appended EROFS boot tail with the kernel modules + device tail |
| `flash.sh` | standalone copy of the flash script |
| `oneplus-enchilada.sha256` | checksums of `boot.img` and `rootfs.img` |

The rootfs starts from the official generic Arch Linux ARM aarch64 tarball
(pinned by hash), then adds:

- the small overlay in `rootfs-overlay/`: USB gadget service, serial gettys,
  sshd with root password login for bring-up, systemd-networkd (and a static
  172.16.42.1/24 `usb0` network only in the bare base build);
- the OnePlus 6 mainline kernel modules + firmware (from postmarketOS'
  `linux-postmarketos-qcom-sdm845` and `firmware-oneplus-sdm845` packages);
- with `ENCHILADA_DENIAL=1` (default): Denial, `denial-flutter-engine`, the
  Denial apps, `phonewave-system` and its shared dependency set (packages from
  `denial/packages.list`, pinned Denial repo key in `denial/`), installed by
  Arch's own pacman inside the chroot. `phonewave-system` also supplies the
  phone's `/etc/pacman.d/denial.conf`, USB network (10.77.71.2/30), sshd
  key-only defaults, setup-mode `denial.service` drop-in, and first-boot
  pacman keyring service;
- the OnePlus 6 Phonewave device profile in `device/oneplus-enchilada/`:
  `device.toml` hardware facts, the tail files (`phone.conf` enabling
  `dmail`, `sensors=sdsp` and `rtc-offset`, SDM845 IPA endpoints, Denial
  panel `outputs.conf`) packed after the kernel/DTB in the boot image's
  EROFS tail, the PMI8998 haptics udev rule, an sdm845 audio UCM profile
  (OnePlus 6 HiFi and Voice Call), and a device-specific sensor staging
  helper that serves the stock sensor config/registry from the pmOS
  `firmware-oneplus-sdm845` package's `/usr/share/qcom` data.

## Build and flash on NixOS

```sh
nix run .#build-enchilada
nix run .#flash-enchilada -- ./out/oneplus-enchilada
```

Useful environment variables:

| Variable | Default | Purpose |
|---|---|---|
| `ENCHILADA_OUT` | `./out/oneplus-enchilada` | output directory |
| `ENCHILADA_DENIAL` | `1` | install Denial/Phonewave packages from the signed repos; `0` builds the bare ALARM base |
| `ENCHILADA_DROIDLOOM` | `0` | also add Droidloom's repository and install `droidloom-runtime`/`droidloom-image` (unsigned HTTPS repo, large); requires `ENCHILADA_DENIAL=1` |
| `ENCHILADA_ROOTFS_SIZE` | auto | ext4 filesystem size; auto is content + 25% + 512 MiB (min 2 GiB), override e.g. `8G` |
| `ENCHILADA_PACMAN_CACHE` | work dir | cache downloaded Arch/Denial packages between builds |
| `TMPDIR` | `/tmp` | build work directory (needs room for the installed root, package cache and raw ext4 image) |

Build prerequisites on NixOS:

- unprivileged user namespaces with a subordinate UID/GID range
  (`unshare --map-auto --map-root-user` must work; this is how the rootfs
  installation runs without host root and without fakeroot);
- for fastboot flashing, current nixpkgs uses systemd's built-in uaccess
  rules; put the tools in your environment if you want them outside the
  flake apps:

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

**Denial build (default).** `phonewave-system` configures `usb0` as
`10.77.71.2/30` with a DHCP server for the host (`10.77.71.1`), and sshd listens
on `10.77.71.2`. The stage-1 static `172.16.42.1/24` network file is omitted.
On the NixOS host, find the new USB interface (`ip -br link`, usually
`enp...` or `usb0`) and either take DHCP or set the address statically:

```sh
sudo ip addr add 10.77.71.1/30 dev <iface>
sudo ip link set <iface> up
ssh root@10.77.71.2
```

The ALARM default root password is `root` (user `alarm` also exists with
password `alarm`); password SSH is kept for bring-up even though
`phonewave-system` defaults to key-only. On first boot the phone starts in
Denial's setup mode (`denial-setup`, no user account yet) and creates its own
pacman keyring (`pacman-keyring.service`); the Denial repositories are listed
before Arch's in `/etc/pacman.conf`.

**Bare base (`ENCHILADA_DENIAL=0`).** The stage-1 static network applies
instead: give the host `172.16.42.2/24` on the USB interface and
`ssh root@172.16.42.1`.

There is also a getty on the USB ACM serial node (host `/dev/ttyACM*`) and on
the debug UART kernel console in both builds.

**Rescue.** If `userdata` has no installed system, `/etc/phone-rescue` exists
in the installed root (removed on this one visit), a volume key is held
during boot, or `/etc/stay-in-rescue` is present in the initramfs, the
initramfs stays as PID 1 instead of switching to systemd. It draws the
install instructions on the bootloader framebuffer and exposes:

- fastboot on USB, writing only `userdata` and the active slot's `boot`
  partition (raw or sparse images; `scripts/flash-enchilada.sh` works against
  it, except `--erase-dtbo`, which needs the bootloader's fastboot);
- an unauthenticated BusyBox shell on the ACM serial node (host
  `/dev/ttyACM*`);
- dropbear SSH at `10.77.71.2` (key-only; the initramfs has no authorized
  keys by default, so rescue entry is fastboot or the ACM shell).

Not provisioned yet: Wi-Fi provisioning, telephony/VoLTE (dmail is enabled
with an untested SDM845 IPA data-path config), audio/sensor/voice-call
testing on the phone (sdm845 HiFi and Voice Call UCM profiles plus the
sensor stack are installed), GPU-specific device configuration, disk resize
to the full userdata partition, automatic update setup, and a linux-perpetua
kernel (see `docs/denial-next.md`). The Denial packages and device profile
are installed, but the remaining hardware integration and validation that
would make the phone usable day-to-day is the next step.

## How it works

- `flake.nix` pins the ALARM tarball, the pmOS kernel APK and the OnePlus
  firmware APK by SHA-256; builds the initramfs with Nix (static aarch64
  busybox + dropbear, the Phonewave-derived rescue fastboot/key-held helpers
  and Terminus 16x32 font in `initramfs/rescue/`, `erofs.ko`, `evdev.ko` and
  the USB gadget function modules), vendors the Denial repository key in
  `denial/`, and provides a static aarch64 qemu for x86_64 hosts.
- `scripts/build-enchilada.sh` extracts the APKs, builds the device's EROFS
  boot tail (`mkfs.erofs`, with kernel modules, `phone.conf`, dmail and
  Denial output settings), packs `boot.img` with `mkbootimg`, appends the
  tail after the DTB within the 64 MiB boot partition, then runs
  `scripts/make-rootfs.sh` inside an unprivileged user namespace (no
  fakeroot, no host root needed).
- `scripts/make-rootfs.sh` unpacks ALARM, applies `rootfs-overlay/`, adds
  kernel modules (bare base only; Denial builds mount the boot tail) and
  firmware plus the firmware package's `/usr/share/qcom` sensor/DSP data.
  The initramfs loads the kernel's `erofs.ko`, mounts `userdata` read-only to
  check it, finds the active `boot` partition by its EROFS tail magic,
  computes the header's tail offset, checks the magic at that position, and
  mounts the tail read-only at `/usr/lib/modules` before remounting the root
  read-write. In the bare base build the modules stay inline in the rootfs
  and the boot image has no tail. The initramfs also includes `evdev.ko`;
  the configfs gadget controller and input drivers are built into the pmOS
  kernel. With Denial enabled it mounts private
  `/dev`, `/proc`, `/run`, `/tmp`, registers a fresh `binfmt_misc` entry for
  the static `qemu-aarch64` (x86_64 hosts), initializes a throwaway pacman
  keyring with the ALARM + Denial keys, and runs Arch's own pacman inside the
  chroot against Denial's repositories before ALARM's to install the package
  list. It then runs `phonewave-system`'s `pacman-repos`,
  `pacman-noextract` and `setup-session`, copies the OnePlus 6 device rootfs
  overlay and tail files (`device/oneplus-enchilada/`) into the rootfs,
  removes the throwaway keyring, and writes a sparse ext4 image with
  `mke2fs -d` + `img2simg`. The Android-sparse image is sized automatically
  from the content.
- `scripts/flash-enchilada.sh` verifies hashes and flashes only the active
  slot's boot + userdata.

The ALARM tarball, kernel, firmware and Denial key are pinned by hash, but
Arch Linux ARM and Denial packages are fetched from their live repositories,
so a rebuild can pick up package updates.

## Hardware status ceiling

Same as the shared mainline sdm845 OnePlus 6 support: display (Denial's
compositor is installed; boot verification on this device is still pending),
touch, USB, Wi-Fi (ath10k), Bluetooth, audio (HiFi/Voice Call UCM profiles
installed; needs phone validation); sensors work at kernel level and the
Phonewave sensor stack is installed (`sensors=sdsp`, hexagonrpcd staging
helper, steinerd) but still needs on-phone validation; camera partial,
fingerprint unsupported, calls/VoLTE unverified. Booting the full Denial
session still needs the remaining device work and boot tail described in
`docs/denial-next.md`.
