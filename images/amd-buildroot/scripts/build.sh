#!/bin/bash
# Build the AMD image.
#   build.sh        -> output/images/bzImage + rootfs.cpio.zst (kernel and initramfs apart)
#   build.sh --efi  -> output/images/bzImage with the rootfs inside (one EFI file)
# The first build downloads the toolchain and all sources (about 40 min on 8 cores).
set -eu
. "$(dirname "$0")/common.sh"
[ -f "$BR_SRC/Makefile" ] || { echo "run scripts/fetch.sh first" >&2; exit 1; }

# Buildroot rejects the uutils `install` that some distributions ship
# (seen on Ubuntu 26.04). Put GNU install first in PATH for this build only.
if ! install --version 2>/dev/null | grep -q 'GNU coreutils'; then
  G=$(command -v gnuinstall || true)
  [ -n "$G" ] || { echo "GNU install not found (Ubuntu: it is /usr/bin/gnuinstall)" >&2; exit 1; }
  mkdir -p "$AIBOOT_WORK/shim"; ln -sf "$G" "$AIBOOT_WORK/shim/install"
  export PATH=$AIBOOT_WORK/shim:$PATH
fi
# Buildroot refuses a PATH with spaces. WSL appends the Windows PATH (/mnt/c/Program Files/...), so drop
# every entry with a space for this build only.
case $PATH in *" "*)
  PATH=$(printf '%s' "$PATH" | tr ':' '\n' | grep -v ' ' | paste -sd: -); export PATH
  echo "build.sh: removed PATH entries containing spaces (WSL adds the Windows PATH)" ;;
esac
# Buildroot refuses to run configure as root unless told otherwise.
[ "$(id -u)" = 0 ] && export FORCE_UNSAFE_CONFIGURE=1

chmod +x "$EXT/post-build.sh" "$EXT/overlay/etc/init.d/S99llama"
make -C "$BR_SRC" BR2_EXTERNAL="$EXT" O="$BR_OUT" aiboot_amd_defconfig
if [ "${1:-}" = --efi ]; then
  cat "$EXT/configs/single-efi.fragment" >> "$BR_OUT/.config"
  make -C "$BR_SRC" O="$BR_OUT" olddefconfig
fi
t0=$(date +%s)
make -C "$BR_SRC" O="$BR_OUT"
echo "build took $(( $(date +%s) - t0 )) s"
ls -l "$BR_OUT/images"
