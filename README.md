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
| `boot.img` | header v0 boot image: mainline sdm845 gzip kernel (`7.1.0-rc1-sdm845`) with `sdm845-oneplus-enchilada.dtb` appended as `Image.gz-dtb`, initramfs with rescue early userspace (fastboot, ACM shell, dropbear SSH, framebuffer status), and, in Denial builds, an appended EROFS boot tail with the kernel modules + device tail |
| `flash.sh` | standalone copy of the flash script |
| `oneplus-enchilada.sha256` | checksums of `boot.img` and `rootfs.img` |

The rootfs starts from the official generic Arch Linux ARM aarch64 tarball
(pinned by hash), then adds:

- the small overlay in `rootfs-overlay/`: USB gadget service, serial gettys,
  sshd with root password login for bring-up, systemd-networkd (and a static
  172.16.42.1/24 `usb0` network only in the bare base build);
- the OnePlus 6 mainline kernel modules + firmware (from postmarketOS'
  `linux-postmarketos-qcom-sdm845`, `firmware-oneplus-sdm845`, and the Adreno
  a630 `firmware-qcom-adreno-a630`/`-sqe` packages). Module metadata is
  regenerated with `depmod` because the pmOS kernel APK ships empty
  `modules.dep`/`modules.alias` files;
- with `ENCHILADA_DENIAL=1` (default): Denial, `denial-flutter-engine`, the
  Denial apps, `phonewave-system` and its shared dependency set (packages from
  `denial/packages.list`, pinned Denial repo key in `denial/`), installed by
  Arch's own pacman inside the chroot. `phonewave-system` also supplies the
  phone's `/etc/pacman.d/denial.conf`, USB network (10.77.71.2/30), sshd
  key-only defaults, setup-mode `denial.service` drop-in, and first-boot
  pacman keyring service. The package list also preinstalls a phone-ready app
  set: Nautilus, Papers, GNOME Clocks/Calculator/Weather/Notes/Podcasts,
  GNOME System Monitor, Resources, Loupe, Clapper, Amberol, Fragments,
  Firefox, Chromium, Key Rack, LibreOffice Fresh, Denial Gaming, Denial Steam
  and the Denial Plugin Manager. Firefox gets compact/dark policies and a
  Wayland-enabling Denial drop-in; Chromium gets native-Wayland/touch flags;
  Droidloom bundles F-Droid (pinned APK) and installs it automatically after
  Android becomes ready;
- the OnePlus 6 Phonewave device profile in `device/oneplus-enchilada/`:
  `device.toml` hardware facts, the tail files (`phone.conf` enabling
  `dmail`, `sensors=sdsp` and `rtc-offset`, SDM845 IPA endpoints, Denial
  panel `outputs.conf`) packed after the boot payload in the boot image's
  EROFS tail, the PMI8998 haptics udev rule, an sdm845 audio UCM profile
  (OnePlus 6 HiFi and Voice Call), a device-specific sensor staging helper
  that serves the stock sensor config/registry from the pmOS
  `firmware-oneplus-sdm845` package's `/usr/share/qcom` data, and the
  calibrated `steinerd/top` (`+y`);
- Denial-specific rootfs fixes in `scripts/make-rootfs.sh` and
  `device/oneplus-enchilada/rootfs-post/`: the ALARM `alarm` account (UID
  1000) is removed so Denial's setup can create the first user instead of
  looping, the pmOS kernel's modem remoteproc name is handled by a OnePlus 6
  `dmail` `modem-setup` override (starting `rmtfs`/`tqftpserv` before the
  modem), the `linux-firmware` WCN3990 `oneplus_sdm845` board-2 entry gets
  the world-roaming regulatory domain so EU/5 GHz channels work without
  tripping a WLAN firmware assertion, and `DisableSandbox` is set in
  `/etc/pacman.conf` because this kernel has no Landlock support. The unused
  ALARM `linux-aarch64` package is removed so its mkinitcpio preset does not
  fail on later `pacman` hook runs and it cannot overwrite the kernel modules
  mount.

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
| `ENCHILADA_DROIDLOOM` | `1` | add Droidloom's unsigned HTTPS repository and preinstall `droidloom-runtime`, `droidloom-image` and `droidloom-gapps`; set `0` to omit Droidloom; requires `ENCHILADA_DENIAL=1` |
| `ENCHILADA_ROOTFS_SIZE` | `110G` | ext4 filesystem size; default fills the OnePlus 6 userdata partition, override (e.g. `8G`) for smaller test images |
| `ENCHILADA_PACMAN_CACHE` | work dir | cache downloaded Arch/Denial packages between builds |
| `ENCHILADA_WIFI_REGDOMAIN` | `world` | regulatory domain for the WCN3990 `oneplus_sdm845` board-2 entry: `world` (world-roaming SKU, default), an ISO alpha2 code, or `0xHEX` |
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
- checks `fastboot getvar product` is `enchilada` (or the bootloader's
  `sdm845`),
- writes only `boot_<active-slot>` and `userdata`,
- never changes slots and never touches bootloader/firmware partitions.

If the phone loops back to fastboot instead of booting, retry once with the
Android dtbo overlay erased on the active slot (postmarketOS recommends this
for mainline on enchilada):

```sh
nix run .#flash-enchilada -- ./out/oneplus-enchilada --erase-dtbo
```

If a previous installation left a GPT disk image inside `userdata`, its stale
backup header at the partition's last block can be copied back over the ext4
superblock/group descriptors on boot (`EXT4-fs: group descriptors corrupted`,
or rescue reason `Cannot mount ... (ext4)`). This image is plain ext4, not a
GPT; erase/zero the stale backup GPT block (or start from an erased userdata
partition) before booting.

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

The ALARM default root password is `root`. In the Denial build the ALARM
`alarm` account (UID 1000) is removed so Denial setup's `first-user` sees no
pre-existing person account and can create the first user; password SSH stays
enabled for bring-up even though `phonewave-system` defaults to key-only. On
first boot the phone starts in Denial's setup mode (`denial-setup`, no user
account yet) and creates its own pacman keyring (`pacman-keyring.service`);
the Denial repositories are listed before Arch's in `/etc/pacman.conf`.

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

**Verified on the phone (2026-12-20).** The image boots systemd with no
failed units and `slot-success.service` marks slot A successful. Denial starts
on the 1080×2280 `DSI-1` panel using Adreno 630 GPU firmware, Turnip/Impeller
Vulkan and direct KMS scanout; touch, volume/power keys and headset-jack input
devices are registered. FastRPC boots ADSP/CDSP/SLPI and `steinerctl` lists
accel, gyro, magnetometer, proximity and light sensors; the `sdm845`/OnePlus 6
sound card exposes the HiFi and Voice Call UCM verbs; hapticd finds the PMI8998
actuator; USB ECM/ACM networking and SSH at `10.77.71.2` work. Setup completes
and creates the first user. `dmail` starts `rmtfs`/`tqftpserv` and the modem
remoteproc, and `wlan0` comes up automatically: Wi-Fi scans, connects on
2.4 GHz and 5 GHz (including channel 124/5620 MHz), and obtains an IPv4
address. `pacman -Sy`/`pacman -Syu` work with pacman's sandbox disabled (the
pmOS kernel lacks Landlock) and the unused ALARM kernel package removed;
Denial's Packages store uses the same pacman configuration through its
`denial-packages` service and installs/removes packages. The root filesystem
is built at 110 GiB to fill `userdata` directly. Droidloom runtime/image/GApps
and the phone app set are installed; the build bundles F-Droid and
`droidloom.service` installs it into Android on start, and `droidloomd` runs
and reports Android ready.

Still open: telephony/SMS/data/VoLTE validation, actual audio playback/mic and
Voice Call validation, camera tuning, automatic update setup,
suspend/Bluetooth audio, UI validation of a Droidloom Android app, and a
linux-perpetua kernel (see `docs/denial-next.md`).

## How it works

- `flake.nix` pins the ALARM tarball, the pmOS kernel APK, the OnePlus
  firmware APK, the Adreno a630 GPU firmware APKs and the F-Droid APK by
  SHA-256; builds the
  initramfs with Nix (static aarch64 busybox + dropbear, the
  Phonewave-derived rescue fastboot/key-held helpers and Terminus 16x32 font
  in `initramfs/rescue/`, `erofs.ko`, `evdev.ko`, and the USB gadget function
  modules plus their `u_serial`/`u_ether` dependencies), vendors the Denial
  repository key in `denial/`, and provides a static aarch64 qemu for x86_64
  hosts.
- `scripts/build-enchilada.sh` extracts the APKs, runs `depmod` to regenerate
  the kernel module metadata, patches the DTB to drop `wcn3990-pmu`'s default
  pinctrl state (its PM8998 GPIO3 write is rejected by SPMI; the bootloader
  already configures it), builds the device's EROFS boot tail (`mkfs.erofs`,
  with kernel modules, `phone.conf`, dmail and Denial output settings), packs
  `boot.img` with `mkbootimg` (DTB appended to the gzip kernel as
  `Image.gz-dtb`, matching pmOS deviceinfo), appends the tail after the
  ramdisk within the 64 MiB boot partition, then runs
  `scripts/make-rootfs.sh` inside an unprivileged user namespace (no
  fakeroot, no host root needed).
- `scripts/make-rootfs.sh` unpacks ALARM, applies `rootfs-overlay/`, adds
  kernel modules (bare base only; Denial builds mount the boot tail) and
  firmware (OnePlus plus Adreno a630 GPU) plus the firmware package's
  `/usr/share/qcom` sensor/DSP data.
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
  `pacman-noextract` and `setup-session`, drops the `alarm` account, disables
  pacman's sandbox in `/etc/pacman.conf` (the kernel has no Landlock), removes
  the unused ALARM `linux-aarch64` package, copies the OnePlus 6 device rootfs
  files and `rootfs-post` override (`/usr/lib/dmail/modem-setup`), patches the
  WCN3990 `oneplus_sdm845` `board-2.bin` regulatory domain/checksum with
  `scripts/patch-wcn3990-board.py`, removes the throwaway keyring, and writes a
  sparse ext4 image with `mke2fs -d` + `img2simg`. The filesystem defaults to
  110 GiB (the full OnePlus 6 userdata partition), so an installed image is
  already resized; override `ENCHILADA_ROOTFS_SIZE` for smaller test builds.
- `scripts/flash-enchilada.sh` verifies hashes and flashes only the active
  slot's boot + userdata.

The ALARM tarball, kernel, firmware and Denial key are pinned by hash, but
Arch Linux ARM and Denial packages are fetched from their live repositories,
so a rebuild can pick up package updates.

## Hardware status ceiling

Same as the shared mainline sdm845 OnePlus 6 support: display, GPU, USB,
Wi-Fi (2.4 GHz and 5 GHz), modem bring-up, sensors, haptics, RTC and the audio
card/UCM probes are verified on this phone. Still unverified or open:
telephony/SMS/data/VoLTE, audio playback/mic/Voice Call, camera, suspend,
Bluetooth audio and Droidloom Android-app UI validation. Fingerprint is
unsupported. See `docs/denial-next.md` for the remaining steps.
