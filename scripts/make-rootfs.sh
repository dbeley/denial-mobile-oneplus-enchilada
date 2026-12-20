#!/usr/bin/env bash
# Runs inside an unprivileged user namespace as root (see build-enchilada.sh):
# extract ALARM, apply the overlay + kernel/firmware, optionally install
# Denial/Phonewave with pacman (Arm scripts through qemu binfmt), and write a
# sparse ext4 rootfs.img labelled ALARM.
set -euo pipefail

ROOT="$ENCHILADA_WORK/root"
OUT="$ENCHILADA_OUT_DIR"
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
DENIAL=${ENCHILADA_DENIAL:-1}
DROIDLOOM=${ENCHILADA_DROIDLOOM:-1}
if [ "$DENIAL" = 1 ] && [ -z "${ENCHILADA_DEVICE:-}" ]; then
	echo "error: ENCHILADA_DEVICE is not set (run through: nix run .#build-enchilada)" >&2
	exit 1
fi

mounts=()
unmount_chroot() {
	local i
	for ((i = ${#mounts[@]} - 1; i >= 0; i--)); do
		umount "${mounts[i]}" 2>/dev/null || true
	done
	mounts=()
}
trap unmount_chroot EXIT

rm -rf "$ROOT"
mkdir -p "$ROOT"

echo "== unpack Arch Linux ARM =="
tar --warning=no-unknown-keyword --numeric-owner --same-permissions -xzpf \
	"$ENCHILADA_ALARM_TARBALL" -C "$ROOT"

echo "== overlay =="
cp -a --no-preserve=ownership "$ENCHILADA_OVERLAY"/. "$ROOT"/
if [ "$DENIAL" = 1 ]; then
	# phonewave-system owns the phone's USB network (usb0 at 10.77.71.2/30
	# with a DHCP server for the host); drop the stage-1 static network so
	# the two do not fight over usb0.
	rm -f "$ROOT/etc/systemd/network/20-usb0.network"
	# Denial setup's first-user refuses while a person account exists; the
	# ALARM base's alarm user (UID 1000) would make setup loop back to the
	# start. Remove it (and leave root for bring-up).
	for f in passwd shadow group gshadow subuid subgid; do
		[ -f "$ROOT/etc/$f" ] && sed -i '/^alarm:/d' "$ROOT/etc/$f"
	done
	rm -rf "$ROOT/home/alarm" "$ROOT/var/spool/mail/alarm" "$ROOT/var/mail/alarm"
	# Device-specific rootfs files (udev rules etc.).
	cp -a --no-preserve=ownership "$ENCHILADA_DEVICE/rootfs/." "$ROOT"/
fi
chown -Rh 0:0 "$ROOT/etc/ssh" "$ROOT/etc/systemd" "$ROOT/etc/modules-load.d" "$ROOT/usr/local/sbin"
chmod 755 "$ROOT/usr/local/sbin/enchilada-usb-gadget"
mkdir -p \
	"$ROOT/etc/systemd/system/multi-user.target.wants" \
	"$ROOT/etc/systemd/system/getty.target.wants"

echo "== kernel modules and firmware =="
install -d "$ROOT/usr/lib/modules"
if [ "$DENIAL" != 1 ]; then
	cp -a "$ENCHILADA_KERNEL_DIR/usr/lib/modules/." "$ROOT/usr/lib/modules/"
fi
install -d "$ROOT/usr/lib/firmware"
cp -a "$ENCHILADA_FIRMWARE_DIR/usr/lib/firmware/." "$ROOT/usr/lib/firmware/"
# The pmOS firmware package also carries the OnePlus 6's stock sensor config
# and registry (and ADSP/audio data) under /usr/share/qcom. The device's
# sensors staging helper serves the sensor files from there.
if [ -d "$ENCHILADA_FIRMWARE_DIR/usr/share/qcom" ]; then
	install -d "$ROOT/usr/share/qcom"
	cp -a "$ENCHILADA_FIRMWARE_DIR/usr/share/qcom/." "$ROOT/usr/share/qcom/"
fi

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

if [ "$DENIAL" = 1 ]; then
	echo "== Denial / Phonewave packages (pacman via qemu binfmt) =="
	# Private /dev, /proc, /run, /tmp in the target root while Arm package
	# scripts and hooks run, so nothing touches the host or leaks into the
	# image (the /run tmpfs also holds the qemu binary).
	install -d -m 755 "$ROOT/dev" "$ROOT/proc" "$ROOT/run" "$ROOT/sys" "$ROOT/tmp"
	mount -t tmpfs -o mode=0755 tmpfs "$ROOT/dev"
	mounts+=("$ROOT/dev")
	for node in null zero full random urandom tty; do
		touch "$ROOT/dev/$node"
		mount --bind "/dev/$node" "$ROOT/dev/$node"
		mounts+=("$ROOT/dev/$node")
	done
	ln -s /proc/self/fd "$ROOT/dev/fd"
	ln -s /proc/self/fd/0 "$ROOT/dev/stdin"
	ln -s /proc/self/fd/1 "$ROOT/dev/stdout"
	ln -s /proc/self/fd/2 "$ROOT/dev/stderr"
	mount -t proc proc "$ROOT/proc"
	mounts+=("$ROOT/proc")
	mount -t tmpfs -o mode=0755 tmpfs "$ROOT/run"
	mounts+=("$ROOT/run")
	mount -t tmpfs -o mode=1777 tmpfs "$ROOT/tmp"
	mounts+=("$ROOT/tmp")
	if mount -t sysfs sysfs "$ROOT/sys" 2>/dev/null; then
		mounts+=("$ROOT/sys")
	fi

	if [ "$(uname -m)" != aarch64 ]; then
		mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc
		install -d -m 755 "$ROOT/run/binfmt"
		install -m 755 "$ENCHILADA_QEMU" "$ROOT/run/binfmt/qemu-aarch64"
		printf '%s' ':qemu-aarch64:M::\x7f\x45\x4c\x46\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\xb7\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\x00\xff\xfe\xff\xff\xff:/run/binfmt/qemu-aarch64:P' \
			> /proc/sys/fs/binfmt_misc/register
	fi

	# Build-time pacman config in the root's tmpfs, and the build keyring
	# (outside the image): ALARM + Denial keys. The phone makes its own
	# keyring on first boot (phonewave-system's pacman-keyring.service).
	BUILD_CONF="$ROOT/tmp/pacman-build.conf"
	GNUPG="$ROOT/etc/pacman.d/gnupg"
	rm -rf "$GNUPG"
	{
		cat <<'EOF'
[options]
Architecture = aarch64
SigLevel = Required DatabaseOptional
LocalFileSigLevel = Optional
ParallelDownloads = 5
DisableSandbox
EOF
		cat "$ENCHILADA_DENIAL_CONF"
		if [ "$DROIDLOOM" = 1 ]; then
			cat "$ENCHILADA_DROIDLOOM_CONF"
		fi
		cat <<'EOF'

[core]
Server = http://mirror.archlinuxarm.org/$arch/$repo
[extra]
Server = http://mirror.archlinuxarm.org/$arch/$repo
[alarm]
Server = http://mirror.archlinuxarm.org/$arch/$repo
[aur]
Server = http://mirror.archlinuxarm.org/$arch/$repo
EOF
	} >"$BUILD_CONF"

	PACMAN_KEY=(pacman-key --config "$BUILD_CONF" --gpgdir "$GNUPG")
	"${PACMAN_KEY[@]}" --init >/dev/null
	"${PACMAN_KEY[@]}" --populate-from "$ROOT/usr/share/pacman/keyrings" \
		--populate archlinuxarm >/dev/null
	"${PACMAN_KEY[@]}" --add "$ENCHILADA_DENIAL_KEY" >/dev/null
	"${PACMAN_KEY[@]}" --lsign-key AE4108FA5E91E26BE0EE331E0F5B3AD16E023091 >/dev/null

	mapfile -t packages < <(grep -Ev '^[[:space:]]*(#|$)' "$ENCHILADA_PACKAGE_LIST")
	if [ "$DROIDLOOM" = 1 ]; then
		packages+=(droidloom-runtime droidloom-image droidloom-gapps)
	fi
	cache=${ENCHILADA_PACMAN_CACHE:-$ENCHILADA_WORK/pacman-cache}
	mkdir -p "$cache" "$ROOT/etc/pacman.d/hooks" "$ROOT/var/cache/pacman/pkg"
	mount --bind "$cache" "$ROOT/var/cache/pacman/pkg"
	mounts+=("$ROOT/var/cache/pacman/pkg")

	# Run Arch Linux ARM's own pacman inside the chroot with a clean
	# environment, so scripts and hooks find the root's tools in PATH.
	# Downloads need a resolver inside the chroot; put the ALARM
	# resolv.conf symlink back afterwards.
	resolv_link=
	if [ -L "$ROOT/etc/resolv.conf" ]; then
		resolv_link=$(readlink "$ROOT/etc/resolv.conf")
	fi
	rm -f "$ROOT/etc/resolv.conf"
	cp -L /etc/resolv.conf "$ROOT/etc/resolv.conf"
	chroot_env=(/usr/bin/env -i PATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/bin HOME=/root LANG=C.UTF-8)
	chroot "$ROOT" "${chroot_env[@]}" /usr/bin/pacman \
		--config /tmp/pacman-build.conf \
		--gpgdir /etc/pacman.d/gnupg \
		--cachedir /var/cache/pacman/pkg \
		--logfile /tmp/pacman.log \
		-Syu --noconfirm "${packages[@]}"
	rm -f "$ROOT/etc/resolv.conf"
	if [ -n "$resolv_link" ]; then
		ln -s "$resolv_link" "$ROOT/etc/resolv.conf"
	fi

	# The ALARM kernel package is unused (the boot image carries the pmOS
	# kernel and modules tail), and its mkinitcpio preset errors on later
	# pacman hook runs once the ALARM modules are gone. Remove the package so
	# it is not updated or left in /boot.
	chroot "$ROOT" "${chroot_env[@]}" /usr/bin/pacman \
		--config /tmp/pacman-build.conf \
		--gpgdir /etc/pacman.d/gnupg \
		--cachedir /var/cache/pacman/pkg \
		--logfile /tmp/pacman.log \
		-R --noconfirm linux-aarch64

	# phonewave-system ships the phone's /etc/pacman.d/denial.conf and the
	# scripts that put it before Arch's repositories and apply NoExtract.
	chroot "$ROOT" "${chroot_env[@]}" /usr/lib/phonewave-system/pacman-repos
	chroot "$ROOT" "${chroot_env[@]}" /usr/lib/phonewave-system/pacman-noextract
	rm -f "$ROOT/etc/pacman.conf.before-denial-first" \
		"$ROOT/etc/pacman.conf.before-noextract-file"
	if [ "$DROIDLOOM" = 1 ]; then
		install -m 644 "$ENCHILADA_DROIDLOOM_CONF" "$ROOT/etc/pacman.d/droidloom.conf"
		printf '\nInclude = /etc/pacman.d/droidloom.conf\n' >>"$ROOT/etc/pacman.conf"
	fi

	# First boot is the phone's own: setup mode (no user yet), empty
	# machine-id, new SSH host keys and pacman keyring.
	chroot "$ROOT" "${chroot_env[@]}" /usr/lib/phonewave-system/setup-session

	# The pmOS sdm845 kernel is built without CONFIG_SECURITY_LANDLOCK, so
	# pacman's download sandbox cannot start (and switching to DownloadUser
	# fails before downloading). Disable the sandbox in the installed system;
	# the build chroot above uses its own pacman config.
	if ! grep -qx 'DisableSandbox' "$ROOT/etc/pacman.conf"; then
		sed -i '/^\[options\]/a DisableSandbox' "$ROOT/etc/pacman.conf"
	fi

	# Device overrides of files owned by packages (the OnePlus 6 modem
	# bring-up script matches the pmOS kernel's remoteproc name).
	if [ -d "$ENCHILADA_DEVICE/rootfs-post" ]; then
		cp -a --no-preserve=ownership "$ENCHILADA_DEVICE/rootfs-post/." "$ROOT"/
		chmod 755 "$ROOT/usr/lib/dmail/modem-setup" 2>/dev/null || true
	fi

	# Denial watches ~/.local/share/applications from session start; create it
	# in the user skeleton so new accounts watch Droidloom's desktop exports
	# directly instead of missing the directory when it first appears.
	install -d -m 0755 "$ROOT/etc/skel/.local/share/applications"

	# Bundle the pinned F-Droid APK for the droidloom.service startup hook to
	# install once Android is ready (rootfs-post/usr/local/bin/droidloom-preinstall).
	if [ "$DROIDLOOM" = 1 ]; then
		if [ ! -f "${ENCHILADA_FDROID_APK:-}" ]; then
			echo "error: ENCHILADA_FDROID_APK is not set or missing" >&2
			exit 1
		fi
		install -Dm644 "$ENCHILADA_FDROID_APK" \
			"$ROOT/usr/share/oneplus-enchilada/apks/org.fdroid.fdroid.apk"
	fi

	# linux-firmware ships the OnePlus 6 bdwlan blob with CTRY_DEFAULT
	# (US/DFS-FCC), which makes the WCN3990 firmware assert when a 5 GHz EU
	# channel such as 124 is used. Give the oneplus_sdm845 board-2 entry the
	# world-roaming regdomain (or ENCHILADA_WIFI_REGDOMAIN) and recompute its
	# checksum.
	BOARD2="$ROOT/usr/lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin"
	if [ ! -f "$BOARD2" ]; then
		echo "error: linux-firmware-atheros did not install $BOARD2" >&2
		exit 1
	fi
	python3 "$SCRIPT_DIR/patch-wcn3990-board.py" "$BOARD2" \
		--regdomain "${ENCHILADA_WIFI_REGDOMAIN:-world}"

	# The running kernel's modules and device tail come from the boot
	# image's erofs tail, mounted at /usr/lib/modules by the initramfs.
	# Drop the ALARM kernel modules/initramfs files pacman installed.
	rm -rf "$ROOT"/usr/lib/modules/*
	install -d "$ROOT/usr/lib/modules"
	: >"$ROOT/etc/machine-id"
	rm -rf "$ROOT"/etc/ssh/ssh_host_* "$ROOT/etc/pacman.d/gnupg" \
		"$ROOT"/var/lib/pacman/sync/* "$ROOT/tmp/pacman-build.conf" \
		"$ROOT/tmp/pacman.log"
	rm -f "$ROOT/etc/.updated" "$ROOT/var/.updated"
	echo LANG=C.UTF-8 >"$ROOT/etc/locale.conf"
	touch "$ROOT/usr/lib/clock-epoch"

	unmount_chroot
	chmod 0755 "$ROOT/dev" "$ROOT/run"
	chmod 0555 "$ROOT/proc" "$ROOT/sys"
	chmod 1777 "$ROOT/tmp"
fi

# Root password: the ALARM default (root / root) is left untouched.

# The OnePlus 6 userdata partition is 110 GiB. Build the filesystem at that
# size by default so flashing gives a fully usable root without a separate
# resize step; override ENCHILADA_ROOTFS_SIZE (e.g. 8G) for smaller tests.
if [ -n "${ENCHILADA_ROOTFS_SIZE:-}" ]; then
	SIZE="$ENCHILADA_ROOTFS_SIZE"
else
	SIZE="110G"
fi

echo "== ext4 image ($SIZE) =="
rm -f "$OUT/rootfs.raw" "$OUT/rootfs.img"
mke2fs -q -t ext4 -L ALARM -m 1 -O ^orphan_file \
	-E root_owner=0:0 -d "$ROOT" "$OUT/rootfs.raw" "$SIZE"
img2simg "$OUT/rootfs.raw" "$OUT/rootfs.img"
rm -f "$OUT/rootfs.raw"
echo "rootfs.img written"
