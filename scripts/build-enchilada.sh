#!/usr/bin/env bash
# Build boot.img + rootfs.img for the OnePlus 6 (enchilada) from Arch Linux ARM.
# Runs unprivileged (fakeroot for ownership, mke2fs -d, android-tools).
set -euo pipefail

REPO=$(git rev-parse --show-toplevel)
OUT=${ENCHILADA_OUT:-$REPO/out/oneplus-enchilada}
SIZE=${ENCHILADA_ROOTFS_SIZE:-6G}

for var in ENCHILADA_ALARM_TARBALL ENCHILADA_KERNEL_APK ENCHILADA_FIRMWARE_APK ENCHILADA_INITRAMFS ENCHILADA_OVERLAY; do
	if [ -z "${!var:-}" ]; then
		echo "error: $var is not set (run through: nix run .#build-enchilada)" >&2
		exit 1
	fi
done
for tool in tar mke2fs img2simg mkbootimg fakeroot; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		echo "error: $tool not found (run through: nix run .#build-enchilada)" >&2
		exit 1
	fi
done

mkdir -p "$OUT"
WORK=$(mktemp -d)
cleanup() {
	rm -rf "$WORK"
}
trap cleanup EXIT

echo "== extract kernel and firmware packages =="
mkdir -p "$WORK/kernel" "$WORK/firmware" "$WORK/root"
tar --warning=no-unknown-keyword -xzf "$ENCHILADA_KERNEL_APK" -C "$WORK/kernel" 2>/dev/null
tar --warning=no-unknown-keyword -xzf "$ENCHILADA_FIRMWARE_APK" -C "$WORK/firmware" 2>/dev/null

VMLINUZ="$WORK/kernel/boot/vmlinuz"
DTB="$WORK/kernel/boot/dtbs/qcom/sdm845-oneplus-enchilada.dtb"
if [ ! -f "$VMLINUZ" ] || [ ! -f "$DTB" ]; then
	echo "error: kernel APK did not contain vmlinuz or sdm845-oneplus-enchilada.dtb" >&2
	exit 1
fi

echo "== build boot.img =="
mkbootimg \
	--header_version 0 \
	--base 0x00000000 \
	--pagesize 4096 \
	--kernel_offset 0x00008000 \
	--ramdisk_offset 0x01000000 \
	--tags_offset 0x00000100 \
	--os_version 11.0.0 \
	--os_patch_level 2021-08 \
	--cmdline "console=ttyMSM0,115200" \
	--kernel "$VMLINUZ" \
	--ramdisk "$ENCHILADA_INITRAMFS" \
	--second "$DTB" \
	-o "$OUT/boot.img"

echo "== assemble rootfs image =="
export ENCHILADA_WORK="$WORK"
export ENCHILADA_ROOTFS_SIZE="$SIZE"
export ENCHILADA_OUT_DIR="$OUT"
export ENCHILADA_KERNEL_DIR="$WORK/kernel"
export ENCHILADA_FIRMWARE_DIR="$WORK/firmware"
fakeroot -- bash "$REPO/scripts/make-rootfs.sh"

cp "$REPO/scripts/flash-enchilada.sh" "$OUT/flash.sh"
chmod 755 "$OUT/flash.sh"
(
	cd "$OUT"
	sha256sum boot.img rootfs.img > oneplus-enchilada.sha256
)
ls -lh "$OUT"
echo "done: $OUT/boot.img and $OUT/rootfs.img"
