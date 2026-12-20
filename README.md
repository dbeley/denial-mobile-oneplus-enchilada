# OnePlus 6 (enchilada) - Arch Linux ARM + Denial

NixOS-first build of Arch Linux ARM (aarch64) for the OnePlus 6, running
Denial Mobile / Phonewave by default. Set `ENCHILADA_DENIAL=0` for a bare
Arch Linux ARM system.

## Requirements

- NixOS with flakes enabled and unprivileged user namespaces
  (`unshare --map-auto --map-root-user` must work).
- OnePlus 6 connected over USB in fastboot (Volume Up + Power).

## Build

```sh
nix run .#build-enchilada
```

Outputs in `out/oneplus-enchilada/`: `boot.img`, `rootfs.img`, `flash.sh`,
`oneplus-enchilada.sha256`.

Useful environment variables:

| Variable | Default | Purpose |
|---|---|---|
| `ENCHILADA_OUT` | `./out/oneplus-enchilada` | Output directory |
| `ENCHILADA_DENIAL` | `1` | Denial/Phonewave system; `0` builds bare Arch Linux ARM |
| `ENCHILADA_DROIDLOOM` | `1` | Include Droidloom and its GApps; `0` omits it |
| `ENCHILADA_ROOTFS_SIZE` | `110G` | Root filesystem size (use e.g. `8G` for tests) |

## Flash

```sh
nix run .#flash-enchilada -- ./out/oneplus-enchilada
```

This erases the phone's `userdata` partition. It only writes the active
slot's `boot` and `userdata` partitions.

If the phone boots back to fastboot, retry once with:

```sh
nix run .#flash-enchilada -- ./out/oneplus-enchilada --erase-dtbo
```

## First boot

Connect the phone over USB.

- **Denial build:** the phone is at `10.77.71.2`. Log in with
  `ssh root@10.77.71.2`.
- **Bare Arch Linux ARM build:** give the host interface `172.16.42.2/24`,
  then log in with `ssh root@172.16.42.1`.

The default `root` password is **`root`**. In the bare build, the `alarm`
account (`alarm` / `alarm`) also exists. Change the password after first
boot; this is a bring-up image, so don't expose it on an untrusted network.

If no system is installed or a volume key is held during boot, the phone
stays in rescue mode and exposes fastboot over USB.

## Status

Works on the phone: boot, display/GPU, Denial UI, touch and keys, haptics,
sensors, USB networking and SSH, Wi-Fi 2.4/5 GHz, modem bring-up, pacman and
the Denial package store, Droidloom with F-Droid.

Not working or not validated yet: fingerprint (unsupported), camera tuning,
telephony/SMS/data/VoLTE, audio playback/mic/Voice Call, suspend, Bluetooth
audio, automatic updates, Android app UI in Droidloom.
