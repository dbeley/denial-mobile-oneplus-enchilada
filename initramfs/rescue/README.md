# Rescue early userspace helpers

Static aarch64 programs packed into the initramfs for the OnePlus 6's rescue
mode (no installed system, `/etc/phone-rescue`, a held volume key, or
`/etc/stay-in-rescue` in the initramfs):

- `fastboot.c` — adapted from `denialwm/phonewave`'s
  `image/fastboot/fastboot.c` (commit
  `acd0cfcb33333e46f2df31c7228fbeea2dda5fdc`, GPL-2.0-only). It serves the
  fastboot protocol on USB FunctionFS and draws instructions on the
  bootloader's framebuffer. This version writes only `userdata` and the
  active slot's `boot` partition (no `denial`/`init_boot`), learns the slot
  from `/run/enchilada-boot-slot` when the bootloader passes none, and
  reports product `enchilada`.
- `key-held.c` — adapted from the same Phonewave tree (GPL-2.0-only); exits
  0 while a volume key is held so the initramfs stays in rescue.
- `font_ter16x32.c` — the kernel's Terminus 16x32 font from
  `denialwm/linux-perpetua` `lib/fonts/font_ter16x32.c` (commit
  `5cdfaa5481fbaa94096c61782a4b75c17062ea39`, GPL-2.0), used by fastboot's
  framebuffer text.

The files keep their upstream licenses; the flake builds them with a static
aarch64 musl cross compiler.
