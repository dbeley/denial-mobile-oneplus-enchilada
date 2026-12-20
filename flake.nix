{
  description = "NixOS-first Arch Linux ARM base for the OnePlus 6 (enchilada)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;

      mkFor =
        system:
        let
          pkgs = import nixpkgs { inherit system; };

          # Pinned inputs (aarch64 userspace + mainline sdm845 kernel + firmware).
          alarmTarball = pkgs.fetchurl {
            name = "ArchLinuxARM-aarch64-latest.tar.gz";
            url = "https://de3.mirror.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz";
            hash = "sha256-QqTuqgOJlP/TH6FzJW7y8O9RE1jutBueofhiY5G5sxk=";
          };
          kernelApk = pkgs.fetchurl {
            name = "linux-postmarketos-qcom-sdm845-7.1_rc1-r6.apk";
            url = "https://mirror.postmarketos.org/postmarketos/master/aarch64/linux-postmarketos-qcom-sdm845-7.1_rc1-r6.apk";
            hash = "sha256-Q3I7VehPixtLg+GwCxP0e/gSeJ4xd8rQ4wolkHO5a7U=";
          };
          firmwareApk = pkgs.fetchurl {
            name = "firmware-oneplus-sdm845-19-r0.apk";
            url = "https://mirror.postmarketos.org/postmarketos/master/aarch64/firmware-oneplus-sdm845-19-r0.apk";
            hash = "sha256-2GBJ6P2kpxk3KKnMEIdmC3V1zh6ebcMDWnujvo1MNlQ=";
          };
          adrenoA630Apk = pkgs.fetchurl {
            name = "firmware-qcom-adreno-a630-20260110-r1.apk";
            url = "https://mirror.postmarketos.org/postmarketos/master/aarch64/firmware-qcom-adreno-a630-20260110-r1.apk";
            hash = "sha256-QZX2KEslXrgiAIqq27ePS5lufSiaOQsip67EicB6gV0=";
          };
          adrenoA630SqeApk = pkgs.fetchurl {
            name = "firmware-qcom-adreno-a630-sqe-20260110-r1.apk";
            url = "https://mirror.postmarketos.org/postmarketos/master/aarch64/firmware-qcom-adreno-a630-sqe-20260110-r1.apk";
            hash = "sha256-iThc5IEjTbyVOBAeq1dENE2uPB8Q+wb/OREQY+2ZsUc=";
          };
          fdroidApk = pkgs.fetchurl {
            name = "org.fdroid.fdroid_2000053.apk";
            url = "https://f-droid.org/repo/org.fdroid.fdroid_2000053.apk";
            hash = "sha256-2sVaDRex7ffnKGtIz71wx8UvuzKgCvBixogwpDfEeVk=";
          };

          # Static aarch64 binaries (busybox, dropbear, rescue helpers).
          aarch64Static = pkgs.pkgsCross.aarch64-multiplatform.pkgsStatic;
          busybox = aarch64Static.busybox;
          dropbear = aarch64Static.dropbear;

          # Static aarch64 rescue helpers: Phonewave's fastboot server and
          # volume-key check, built with linux-perpetua's Terminus 16x32 font.
          rescue = pkgs.stdenvNoCC.mkDerivation {
            pname = "oneplus-enchilada-rescue";
            version = "1";
            src = ./initramfs/rescue;
            nativeBuildInputs = [ aarch64Static.stdenv.cc ];
            buildCommand = ''
              mkdir -p "$out/bin" "$PWD/gen"
              sed -n '/fontdata_ter16x32 = {/,/^} };/p' "$src/font_ter16x32.c" |
                grep -o '0x[0-9a-f]\{2\}' | paste -sd , > "$PWD/gen/font.inc"
              [ "$(tr ',' '\n' < "$PWD/gen/font.inc" | wc -l)" = 16384 ] || {
                echo "font_ter16x32.c is not 256 glyphs of 16x32" >&2
                exit 1
              }
              cc=${aarch64Static.stdenv.cc}/bin/aarch64-unknown-linux-musl-gcc
              $cc -static -O2 -pthread -Wall -Wextra -Werror -I"$PWD/gen" \
                -o "$out/bin/fastboot" "$src/fastboot.c"
              $cc -static -O2 -Wall -Wextra -Werror \
                -o "$out/bin/key-held" "$src/key-held.c"
            '';
          };

          # Static aarch64 qemu for running pacman hooks/scripts in the
          # aarch64 rootfs during the image build (x86_64-linux hosts only).
          qemuUser = if system == "x86_64-linux" then "${pkgs.pkgsStatic.qemu-user}/bin/qemu-aarch64" else "";

          initramfs = pkgs.stdenvNoCC.mkDerivation {
            name = "oneplus-enchilada-initramfs.cpio.gz";
            dontUnpack = true;
            nativeBuildInputs = with pkgs; [
              cpio
              gzip
              findutils
              coreutils
              gnutar
              zstd
            ];
            buildCommand = ''
              root=$PWD/root
              mkdir -p "$root/bin" "$root/dev" "$root/proc" "$root/sys" "$root/newroot" \
                "$root/run" "$root/mnt" "$root/tmp" "$root/root" "$root/etc/dropbear" "$root/ko"
              chmod 700 "$root/root" "$root/etc/dropbear"
              chmod 1777 "$root/tmp"
              cp ${busybox}/bin/busybox "$root/bin/busybox"
              cp ${dropbear}/bin/dropbear "$root/bin/dropbear"
              cp ${rescue}/bin/fastboot "$root/bin/fastboot"
              cp ${rescue}/bin/key-held "$root/bin/key-held"
              cp ${./initramfs/init} "$root/init"
              cp ${./initramfs/etc/passwd} "$root/etc/passwd"
              cp ${./initramfs/etc/group} "$root/etc/group"
              cp ${./initramfs/etc/shadow} "$root/etc/shadow"
              cp ${./initramfs/etc/shells} "$root/etc/shells"
              chmod 755 "$root/init" "$root/bin/busybox" "$root/bin/dropbear" \
                "$root/bin/fastboot" "$root/bin/key-held"
              chmod 644 "$root/etc/passwd" "$root/etc/group" "$root/etc/shells"
              chmod 600 "$root/etc/shadow"

              # EROFS and evdev are modules in the pmOS kernel; the boot tail
              # carries all modules, but the initramfs needs EROFS to mount it,
              # evdev for the volume-key rescue check, and USB gadget functions
              # to serve rescue fastboot/serial before the installed root.
              mkdir -p "$PWD/kernel-extract"
              tar --warning=no-unknown-keyword -xzf ${kernelApk} -C "$PWD/kernel-extract" \
                --wildcards \
                'usr/lib/modules/*/kernel/fs/erofs/erofs.ko.zst' \
                'usr/lib/modules/*/kernel/drivers/usb/gadget/libcomposite.ko.zst' \
                'usr/lib/modules/*/kernel/drivers/usb/gadget/function/u_serial.ko.zst' \
                'usr/lib/modules/*/kernel/drivers/usb/gadget/function/u_ether.ko.zst' \
                'usr/lib/modules/*/kernel/drivers/usb/gadget/function/usb_f_ecm.ko.zst' \
                'usr/lib/modules/*/kernel/drivers/usb/gadget/function/usb_f_acm.ko.zst' \
                'usr/lib/modules/*/kernel/drivers/usb/gadget/function/usb_f_fs.ko.zst' \
                'usr/lib/modules/*/kernel/drivers/input/evdev.ko.zst' 2>/dev/null
              modules=
              for d in "$PWD"/kernel-extract/usr/lib/modules/*; do
                [ -d "$d" ] && modules=$d
              done
              [ -n "$modules" ] || { echo "kernel APK holds no modules" >&2; exit 1; }
              zstd -dc "$modules/kernel/fs/erofs/erofs.ko.zst" > "$root/erofs.ko"
              zstd -dc "$modules/kernel/drivers/usb/gadget/libcomposite.ko.zst" \
                > "$root/ko/libcomposite.ko"
              for m in u_serial u_ether; do
                zstd -dc "$modules/kernel/drivers/usb/gadget/function/$m.ko.zst" \
                  > "$root/ko/$m.ko"
              done
              for m in usb_f_ecm usb_f_acm usb_f_fs; do
                zstd -dc "$modules/kernel/drivers/usb/gadget/function/$m.ko.zst" \
                  > "$root/ko/$m.ko"
              done
              zstd -dc "$modules/kernel/drivers/input/evdev.ko.zst" > "$root/ko/evdev.ko"
              chmod 644 "$root/erofs.ko" "$root"/ko/*.ko
              (cd "$root" && find . -print0 | LC_ALL=C sort -z | \
                cpio --null -o -H newc --owner 0:0 --reproducible --quiet) | \
                gzip -9n > "$out"
            '';
          };

          runtime = with pkgs; [
            bash
            coreutils
            findutils
            gnutar
            gzip
            xz
            zstd
            libarchive
            util-linux
            e2fsprogs
            android-tools
            python3
            kmod
            gnused
            gnugrep
            gnupg
            pacman
            erofs-utils
            dtc
          ];

          buildEnchilada = pkgs.writeShellApplication {
            name = "enchilada-build";
            runtimeInputs = runtime;
            text = ''
              export ENCHILADA_ALARM_TARBALL="${alarmTarball}"
              export ENCHILADA_KERNEL_APK="${kernelApk}"
              export ENCHILADA_FIRMWARE_APK="${firmwareApk}"
              export ENCHILADA_ADRENO_A630_APK="${adrenoA630Apk}"
              export ENCHILADA_ADRENO_A630_SQE_APK="${adrenoA630SqeApk}"
              export ENCHILADA_FDROID_APK="${fdroidApk}"
              export ENCHILADA_INITRAMFS="${initramfs}"
              export ENCHILADA_OVERLAY="${./rootfs-overlay}"
              export ENCHILADA_DEVICE_DIR="${./device/oneplus-enchilada}"
              export ENCHILADA_DENIAL_KEY="${./denial/denial-repo-key.asc}"
              export ENCHILADA_DENIAL_CONF="${./denial/denial.conf}"
              export ENCHILADA_DROIDLOOM_CONF="${./denial/droidloom.conf}"
              export ENCHILADA_PACKAGE_LIST="${./denial/packages.list}"
              export ENCHILADA_QEMU="${qemuUser}"
              exec bash ${./scripts/build-enchilada.sh} "$@"
            '';
          };

          flashEnchilada = pkgs.writeShellApplication {
            name = "enchilada-flash";
            runtimeInputs = with pkgs; [
              android-tools
              coreutils
              gnugrep
              gawk
            ];
            text = ''
              exec bash ${./scripts/flash-enchilada.sh} "$@"
            '';
          };
        in
        {
          packages = {
            build-enchilada = buildEnchilada;
            flash-enchilada = flashEnchilada;
            initramfs = initramfs;
          };
          apps = {
            build-enchilada = {
              type = "app";
              program = "${buildEnchilada}/bin/enchilada-build";
            };
            flash-enchilada = {
              type = "app";
              program = "${flashEnchilada}/bin/enchilada-flash";
            };
            default = {
              type = "app";
              program = "${buildEnchilada}/bin/enchilada-build";
            };
          };
          devShells.default = pkgs.mkShell {
            packages = runtime ++ [
              pkgs.android-tools
            ];
          };
        };
    in
    {
      packages = forAllSystems (system: (mkFor system).packages);
      apps = forAllSystems (system: (mkFor system).apps);
      devShells = forAllSystems (system: {
        default = (mkFor system).devShells.default;
      });
      formatter = forAllSystems (system: (import nixpkgs { inherit system; }).nixfmt);
    };
}
