#!/usr/bin/env bash
# Build boot.img + rootfs.img for the OnePlus 6 (enchilada) from Arch Linux ARM.
# Runs unprivileged: rootfs assembly uses an unprivileged user namespace,
# fakeroot-free, with android-tools and e2fsprogs.
set -euo pipefail

REPO=$(git rev-parse --show-toplevel)
OUT=${ENCHILADA_OUT:-$REPO/out/oneplus-enchilada}
SIZE=${ENCHILADA_ROOTFS_SIZE:-}
DENIAL=${ENCHILADA_DENIAL:-1}
DROIDLOOM=${ENCHILADA_DROIDLOOM:-1}

case "$DENIAL" in
0 | 1) ;;
*) echo "error: ENCHILADA_DENIAL must be 0 or 1 (got '$DENIAL')" >&2; exit 1 ;;
esac
case "$DROIDLOOM" in
0 | 1) ;;
*) echo "error: ENCHILADA_DROIDLOOM must be 0 or 1 (got '$DROIDLOOM')" >&2; exit 1 ;;
esac
if [ "$DROIDLOOM" = 1 ] && [ "$DENIAL" = 0 ]; then
	echo "error: ENCHILADA_DROIDLOOM=1 requires ENCHILADA_DENIAL=1" >&2
	exit 1
fi

for var in ENCHILADA_ALARM_TARBALL ENCHILADA_KERNEL_APK ENCHILADA_FIRMWARE_APK \
	ENCHILADA_ADRENO_A630_APK ENCHILADA_ADRENO_A630_SQE_APK ENCHILADA_FDROID_APK \
	ENCHILADA_INITRAMFS ENCHILADA_OVERLAY; do
	if [ -z "${!var:-}" ]; then
		echo "error: $var is not set (run through: nix run .#build-enchilada)" >&2
		exit 1
	fi
done
if [ "$DENIAL" = 1 ]; then
	for var in ENCHILADA_DEVICE_DIR ENCHILADA_DENIAL_KEY ENCHILADA_DENIAL_CONF ENCHILADA_DROIDLOOM_CONF ENCHILADA_PACKAGE_LIST; do
		if [ -z "${!var:-}" ]; then
			echo "error: $var is not set (run through: nix run .#build-enchilada)" >&2
			exit 1
		fi
	done
	if [ "$(uname -m)" != aarch64 ] && [ -z "${ENCHILADA_QEMU:-}" ]; then
		echo "error: ENCHILADA_QEMU is not set (run through: nix run .#build-enchilada)" >&2
		exit 1
	fi
fi
tools="tar mke2fs img2simg mkbootimg unshare depmod dtc python3"
[ "$DENIAL" = 1 ] && tools="$tools pacman pacman-key mkfs.erofs"
for tool in $tools; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		echo "error: $tool not found (run through: nix run .#build-enchilada)" >&2
		exit 1
	fi
done

mkdir -p "$OUT"
WORK=$(mktemp -d)
cleanup() {
	# Rootfs files may belong to subordinate uids from the build user
	# namespace; remove the work tree from a matching namespace.
	unshare --map-auto --map-root-user rm -rf "$WORK" 2>/dev/null ||
		rm -rf "$WORK" 2>/dev/null || true
}
trap cleanup EXIT

# The Nix store copy of the overlay is read-only (dirs 0555, files 0444).
# Stage a copy with normal owner-writable modes before it is copied into the
# root filesystem.
OVERLAY="$WORK/overlay"
cp -a "$ENCHILADA_OVERLAY" "$OVERLAY"
chmod -R u+rwX "$OVERLAY"
export ENCHILADA_OVERLAY="$OVERLAY"
if [ "$DENIAL" = 1 ]; then
	DEVICE="$WORK/device"
	cp -a "$ENCHILADA_DEVICE_DIR" "$DEVICE"
	chmod -R u+rwX "$DEVICE"
fi

echo "== extract kernel and firmware packages =="
mkdir -p "$WORK/kernel" "$WORK/firmware" "$WORK/root"
tar --warning=no-unknown-keyword -xzf "$ENCHILADA_KERNEL_APK" -C "$WORK/kernel" 2>/dev/null
tar --warning=no-unknown-keyword -xzf "$ENCHILADA_FIRMWARE_APK" -C "$WORK/firmware" 2>/dev/null
# The pmOS kernel APK ships empty modules.dep/modules.alias, so regenerate
# module metadata; GPU firmware is split into separate pmOS APKs.
tar --warning=no-unknown-keyword -xzf "$ENCHILADA_ADRENO_A630_APK" -C "$WORK/firmware" 2>/dev/null
tar --warning=no-unknown-keyword -xzf "$ENCHILADA_ADRENO_A630_SQE_APK" -C "$WORK/firmware" 2>/dev/null
for fw in usr/lib/firmware/qcom/a630_gmu.bin usr/lib/firmware/qcom/a630_sqe.fw; do
	if [ ! -f "$WORK/firmware/$fw" ]; then
		echo "error: GPU firmware APK did not provide $fw" >&2
		exit 1
	fi
done

VMLINUZ="$WORK/kernel/boot/vmlinuz"
DTB="$WORK/kernel/boot/dtbs/qcom/sdm845-oneplus-enchilada.dtb"
if [ ! -f "$VMLINUZ" ] || [ ! -f "$DTB" ]; then
	echo "error: kernel APK did not contain vmlinuz or sdm845-oneplus-enchilada.dtb" >&2
	exit 1
fi
# The OnePlus 6 bootloader expects the DTB appended to the gzip kernel image
# (Image.gz-dtb), not in the Android boot header's second area (pmOS deviceinfo
# sets deviceinfo_append_dtb=true and deviceinfo_bootimg_dtb_second=false).
# Drop wcn3990-pmu's default pinctrl state: its PM8998 GPIO3 SW_CTRL write is
# rejected by the SPMI arbiter (-EPERM), which fails the pwrseq probe and
# leaves Wi-Fi without its PMU. The bootloader leaves GPIO3 configured.
if ! dtc -I dtb -O dts "$DTB" -o "$WORK/enchilada.dts" 2>/dev/null; then
	echo "error: could not decompile sdm845-oneplus-enchilada.dtb" >&2
	exit 1
fi
python3 - "$WORK/enchilada.dts" <<'PY'
import re
import sys
from pathlib import Path
p = Path(sys.argv[1])
lines = p.read_text().splitlines(keepends=True)
out = []
i = 0
found = False
while i < len(lines):
    m = re.match(r'^\s*wcn3990-pmu\s*\{\s*$', lines[i])
    if not m:
        out.append(lines[i])
        i += 1
        continue
    found = True
    depth = 0
    block = []
    while i < len(lines):
        block.append(lines[i])
        depth += lines[i].count('{') - lines[i].count('}')
        i += 1
        if depth == 0:
            break
    for line in block:
        if re.match(r'^\s*pinctrl-0 = <', line) or re.match(r'^\s*pinctrl-names = "default";', line):
            continue
        out.append(line)
if not found:
    raise SystemExit('wcn3990-pmu node not found in DTB')
p.write_text(''.join(out))
PY
DTB_PATCHED="$WORK/sdm845-oneplus-enchilada.dtb"
if ! dtc -I dts -O dtb "$WORK/enchilada.dts" -o "$DTB_PATCHED" 2>/dev/null; then
	echo "error: could not recompile the patched DTB" >&2
	exit 1
fi
KERNEL_IMAGE="$WORK/Image.gz-dtb"
cat "$VMLINUZ" "$DTB_PATCHED" > "$KERNEL_IMAGE"
KERNEL_RELEASE=$(find "$WORK/kernel/usr/lib/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f\n')
if [ -z "$KERNEL_RELEASE" ] || [ "$(printf '%s\n' "$KERNEL_RELEASE" | wc -l)" != 1 ]; then
	echo "error: kernel APK did not contain exactly one modules release" >&2
	exit 1
fi
# modules.dep, modules.alias and their binary forms are empty in the pmOS
# kernel APK, so kmod cannot resolve dependencies or autoload drivers (USB
# gadget, remoteproc/fastrpc, audio, etc.). depmod needs lib/modules under
# the basedir; the extracted APK uses usr/lib/modules.
if [ -e "$WORK/kernel/lib" ] || [ -L "$WORK/kernel/lib" ]; then
	echo "error: unexpected lib path in kernel APK" >&2
	exit 1
fi
ln -s usr/lib "$WORK/kernel/lib"
if ! depmod -a -b "$WORK/kernel" "$KERNEL_RELEASE"; then
	echo "error: depmod failed on the kernel modules" >&2
	exit 1
fi
rm -f "$WORK/kernel/lib"
if [ "$DENIAL" = 1 ]; then
	export ENCHILADA_DEVICE="$DEVICE"
fi

BOOT_TAIL=
if [ "$DENIAL" = 1 ]; then
	echo "== build boot tail (erofs) =="
	TAIL_STAGE="$WORK/tail"
	mkdir -p "$TAIL_STAGE"
	cp -a "$WORK/kernel/usr/lib/modules/$KERNEL_RELEASE" "$TAIL_STAGE/$KERNEL_RELEASE"
	rm -f "$TAIL_STAGE/$KERNEL_RELEASE/build" "$TAIL_STAGE/$KERNEL_RELEASE/source"
	cp -a "$DEVICE/boot/tail/." "$TAIL_STAGE/$KERNEL_RELEASE/"
	BOOT_TAIL="$WORK/boot-tail.erofs"
	mkfs.erofs --quiet -b4096 -zlz4hc --all-root -T0 "$BOOT_TAIL" "$TAIL_STAGE"
	echo "boot tail: $(($(stat -c %s "$BOOT_TAIL") / 1024)) KiB"
fi

echo "== build boot.img =="
mkbootimg \
	--header_version 0 \
	--base 0x00000000 \
	--pagesize 4096 \
	--kernel_offset 0x00008000 \
	--ramdisk_offset 0x01000000 \
	--second_offset 0x00f00000 \
	--tags_offset 0x00000100 \
	--cmdline "console=ttyMSM0,115200" \
	--kernel "$KERNEL_IMAGE" \
	--ramdisk "$ENCHILADA_INITRAMFS" \
	-o "$OUT/boot.img"
if [ -n "$BOOT_TAIL" ]; then
	cat "$BOOT_TAIL" >>"$OUT/boot.img"
	boot_size=$(stat -c %s "$OUT/boot.img")
	if [ "$boot_size" -gt $((64 * 1024 * 1024)) ]; then
		echo "error: boot.img with tail is $boot_size bytes (boot partition is 64 MiB)" >&2
		exit 1
	fi
	echo "boot.img: $boot_size bytes (with tail)"
fi

echo "== assemble rootfs image =="
export ENCHILADA_WORK="$WORK"
export ENCHILADA_ROOTFS_SIZE="$SIZE"
export ENCHILADA_OUT_DIR="$OUT"
export ENCHILADA_KERNEL_DIR="$WORK/kernel"
export ENCHILADA_FIRMWARE_DIR="$WORK/firmware"
export ENCHILADA_DENIAL="$DENIAL"
export ENCHILADA_DROIDLOOM="$DROIDLOOM"
unshare --map-auto --map-root-user --mount --pid --fork --mount-proc \
	bash "$REPO/scripts/make-rootfs.sh"

cp "$REPO/scripts/flash-enchilada.sh" "$OUT/flash.sh"
chmod 755 "$OUT/flash.sh"
(
	cd "$OUT"
	sha256sum boot.img rootfs.img > oneplus-enchilada.sha256
)
ls -lh "$OUT"
echo "done: $OUT/boot.img and $OUT/rootfs.img"
