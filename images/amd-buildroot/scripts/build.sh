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
export AIBOOT_NV_PARTS   # read by post-build.sh (AIBOOT_CONFIG=all)
make -C "$BR_SRC" BR2_EXTERNAL="$EXT" O="$BR_OUT" aiboot_amd_defconfig
MODE=split
if [ "$AIBOOT_CONFIG" = all ]; then
  cat "$EXT/configs/all.fragment" >> "$BR_OUT/.config"
  if [ -n "${AIBOOT_NV_PARTS:-}" ]; then
    echo "build.sh: NVIDIA user space from $AIBOOT_NV_PARTS goes into the image: do not publish it" >&2
  else
    echo "build.sh: no NVIDIA user space in the image (read at boot from the driver package on the stick)"
  fi
fi
if [ "${1:-}" = --efi ]; then
  MODE=efi
  cat "$EXT/configs/single-efi.fragment" >> "$BR_OUT/.config"
fi
make -C "$BR_SRC" O="$BR_OUT" olddefconfig
# Buildroot writes the initramfs path into the kernel configuration only when the kernel is configured. After a
# switch between split and efi it says "Rebuilding kernel with initramfs" but keeps the old (empty) path, and the
# EFI file comes out without the rootfs. Reconfigure the kernel whenever the form changes.
LAST=$(cat "$BR_OUT/.aiboot-form" 2>/dev/null || true)
# The same when a kernel fragment changed since the last build (Buildroot does not track fragment edits).
FRAG_NEWER=0
for f in "$EXT"/kernel*.fragment; do [ "$f" -nt "$BR_OUT/.aiboot-form" ] && FRAG_NEWER=1; done
if [ -d "$BR_OUT/build" ] && ls -d "$BR_OUT"/build/linux-[0-9]* >/dev/null 2>&1 &&
   { [ "$LAST" != "$MODE" ] || [ $FRAG_NEWER = 1 ]; }; then
  echo "build.sh: form (${LAST:-unknown} -> $MODE) or a kernel fragment changed: reconfiguring the kernel"
  make -C "$BR_SRC" O="$BR_OUT" linux-reconfigure BR2_JLEVEL="${AIBOOT_JOBS:-2}" >/dev/null
fi
# Parallel jobs: llama.cpp's Vulkan shader sources need well over 1 GB of RAM per compiler process. With
# Buildroot's default (CPUs + 1) a 16-thread WSL2 VM with 6 GB ran out of memory (cc1plus killed), so cap the
# jobs at one per 1.5 GB of RAM. AIBOOT_JOBS overrides.
MEM_KB=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
JOBS=${AIBOOT_JOBS:-$(( MEM_KB * 2 / 3 / 1048576 ))}
[ "$JOBS" -ge 1 ] || JOBS=1; [ "$JOBS" -le "$(nproc)" ] || JOBS=$(nproc)
echo "build.sh: $JOBS parallel jobs ($(( MEM_KB / 1048576 )) GB RAM, $(nproc) CPUs)"
t0=$(date +%s)
make -C "$BR_SRC" O="$BR_OUT" BR2_JLEVEL="$JOBS"
echo "$MODE" > "$BR_OUT/.aiboot-form"
echo "build took $(( $(date +%s) - t0 )) s"
ls -l "$BR_OUT/images"
if [ "$MODE" = efi ] && [ "$(stat -c %s "$BR_OUT/images/bzImage")" -lt 40000000 ]; then
  echo "build.sh: bzImage is too small for an EFI file with the rootfs inside" >&2; exit 1
fi
