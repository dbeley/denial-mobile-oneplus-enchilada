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

          # Static aarch64 busybox for the initramfs.
          busybox = pkgs.pkgsCross.aarch64-multiplatform.pkgsStatic.busybox;

          # Static aarch64 qemu for running pacman hooks/scripts in the
          # aarch64 rootfs during the image build (x86_64-linux hosts only).
          qemuUser =
            if system == "x86_64-linux" then
              "${pkgs.pkgsStatic.qemu-user}/bin/qemu-aarch64"
            else
              "";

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
              mkdir -p "$root/bin" "$root/dev" "$root/proc" "$root/sys" "$root/newroot" "$root/run"
              cp ${busybox}/bin/busybox "$root/bin/busybox"
              cp ${./initramfs/init} "$root/init"
              # EROFS is a module in the pmOS kernel; the initramfs mounts
              # the boot image's tail with it.
              mkdir -p "$PWD/kernel-extract"
              tar --warning=no-unknown-keyword -xzf ${kernelApk} -C "$PWD/kernel-extract" \
                --wildcards 'usr/lib/modules/*/kernel/fs/erofs/erofs.ko.zst' 2>/dev/null
              zstd -dc "$PWD"/kernel-extract/usr/lib/modules/*/kernel/fs/erofs/erofs.ko.zst > "$root/erofs.ko"
              chmod 755 "$root/init" "$root/bin/busybox"
              chmod 644 "$root/erofs.ko"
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
          ];

          buildEnchilada = pkgs.writeShellApplication {
            name = "enchilada-build";
            runtimeInputs = runtime;
            text = ''
              export ENCHILADA_ALARM_TARBALL="${alarmTarball}"
              export ENCHILADA_KERNEL_APK="${kernelApk}"
              export ENCHILADA_FIRMWARE_APK="${firmwareApk}"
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
