#!/usr/bin/env bash
# Flash an Arch Linux ARM image built for the OnePlus 6 (enchilada).
# Usage: enchilada-flash [OUT_DIR] [--erase-dtbo]
#   OUT_DIR defaults to ./out/oneplus-enchilada
# Writes only the active slot's boot partition and userdata; never switches
# slots and never touches bootloader/firmware partitions.
set -euo pipefail

DIR=${1:-./out/oneplus-enchilada}
if [ "${DIR#-}" != "$DIR" ]; then
	DIR=./out/oneplus-enchilada
else
	shift
fi
ERASE_DTBO=
while [ $# -gt 0 ]; do
	case "$1" in
		--erase-dtbo) ERASE_DTBO=1 ;;
		*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
	shift
done

BOOT="$DIR/boot.img"
ROOTFS="$DIR/rootfs.img"
if [ ! -f "$BOOT" ] || [ ! -f "$ROOTFS" ]; then
	echo "error: missing $BOOT or $ROOTFS (build first: nix run .#build-enchilada)" >&2
	exit 1
fi
if ! command -v fastboot >/dev/null 2>&1; then
	echo "error: fastboot not found (run through: nix run .#flash-enchilada)" >&2
	exit 1
fi
if [ -f "$DIR/oneplus-enchilada.sha256" ]; then
	(cd "$DIR" && sha256sum -c oneplus-enchilada.sha256)
fi

PRODUCT=$(fastboot getvar product 2>&1 | awk -F': ' '/^product:/ {print $2}' | tr -d '\r' | tail -1 || true)
if [ -n "$PRODUCT" ]; then
	echo "fastboot product: $PRODUCT"
	case "$PRODUCT" in
		enchilada|oneplus-enchilada|sdm845) ;;
		*) echo "warning: expected product 'enchilada' or 'sdm845', got '$PRODUCT'" >&2 ;;
	esac
fi
SLOT=$(fastboot getvar current-slot 2>&1 | awk -F': ' '/^current-slot:/ {print $2}' | tr -d '\r' | tail -1 || true)
case "$SLOT" in
	b) SUFFIX=_b ;;
	*) SLOT=a; SUFFIX=_a ;;
esac
echo "Active slot: $SLOT (will write boot$SUFFIX and userdata only)"
echo "This erases Android's userdata and replaces the active boot image."
echo "Ctrl-C to abort; continuing in 5 s."
sleep 5

if [ -n "$ERASE_DTBO" ]; then
	fastboot erase "dtbo$SUFFIX"
fi
fastboot flash "boot$SUFFIX" "$BOOT"
fastboot flash userdata "$ROOTFS"
fastboot reboot
echo "flashed. First boot: connect USB; after boot the phone should appear as usb0 gadget."
