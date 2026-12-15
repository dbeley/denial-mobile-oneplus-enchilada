#!/usr/bin/env bash
# Runs under fakeroot: extract ALARM, apply the overlay + kernel/firmware,
# and write a sparse ext4 rootfs.img labelled ALARM.
set -euo pipefail

ROOT="$ENCHILADA_WORK/root"
OUT="$ENCHILADA_OUT_DIR"

rm -rf "$ROOT"
mkdir -p "$ROOT"

echo "== unpack Arch Linux ARM =="
tar --numeric-owner --same-permissions -xzpf "$ENCHILADA_ALARM_TARBALL" -C "$ROOT"

echo "== overlay =="
cp -a --no-preserve=ownership "$ENCHILADA_OVERLAY"/. "$ROOT"/
chown -Rh 0:0 "$ROOT/etc/ssh" "$ROOT/etc/systemd" "$ROOT/etc/modules-load.d" "$ROOT/usr/local/sbin"
chmod 755 "$ROOT/usr/local/sbin/enchilada-usb-gadget"
mkdir -p \
	"$ROOT/etc/systemd/system/multi-user.target.wants" \
	"$ROOT/etc/systemd/system/getty.target.wants"

echo "== kernel modules and firmware =="
install -d "$ROOT/usr/lib/modules"
cp -a "$ENCHILADA_KERNEL_DIR/usr/lib/modules/." "$ROOT/usr/lib/modules/"
install -d "$ROOT/usr/lib/firmware"
cp -a "$ENCHILADA_FIRMWARE_DIR/usr/lib/firmware/." "$ROOT/usr/lib/firmware/"

echo "== enable services =="
ln -sf /usr/lib/systemd/system/sshd.service \
	"$ROOT/etc/systemd/system/multi-user.target.wants/sshd.service"
ln -sf /usr/lib/systemd/system/systemd-networkd.service \
	"$ROOT/etc/systemd/system/multi-user.target.wants/systemd-networkd.service"
ln -sf /etc/systemd/system/usb-gadget-enchilada.service \
	"$ROOT/etc/systemd/system/multi-user.target.wants/usb-gadget-enchilada.service"
ln -sf /usr/lib/systemd/system/serial-getty@.service \
	"$ROOT/etc/systemd/system/getty.target.wants/serial-getty@ttyMSM0.service"
ln -sf /usr/lib/systemd/system/serial-getty@.service \
	"$ROOT/etc/systemd/system/getty.target.wants/serial-getty@ttyGS0.service"
chown -h 0:0 "$ROOT/etc/systemd/system/multi-user.target.wants"/* "$ROOT/etc/systemd/system/getty.target.wants"/* || true

# ALARM ships no fstab entries; the initramfs mounts the root itself.
mkdir -p "$ROOT/mnt" "$ROOT/media"

# Root password: the ALARM default (root / root) is left untouched.

echo "== ext4 image ($ENCHILADA_ROOTFS_SIZE) =="
rm -f "$OUT/rootfs.raw" "$OUT/rootfs.img"
mke2fs -q -t ext4 -L ALARM -m 1 -O ^orphan_file \
	-E root_owner=0:0 -d "$ROOT" "$OUT/rootfs.raw" "$ENCHILADA_ROOTFS_SIZE"
img2simg "$OUT/rootfs.raw" "$OUT/rootfs.img"
rm -f "$OUT/rootfs.raw"
echo "rootfs.img written"
