#!/bin/sh
# Keep only the amdgpu firmware for Phoenix (Radeon 740M/760M/780M, gfx1103)
# and drop development leftovers. $1 is the Buildroot target directory.
T="$1"
# Without a target directory the commands below would act on the build host's own /lib/firmware and /usr.
case "$T" in ""|/) echo "post-build.sh: no target directory given" >&2; exit 1 ;; esac
[ -d "$T/etc" ] || { echo "post-build.sh: '$T' is not a Buildroot target directory" >&2; exit 1; }
FW="$T/lib/firmware/amdgpu"
if [ -d "$FW" ]; then
  find "$FW" -type f ! \( -name 'gc_11_0_1*' -o -name 'psp_13_0_4*' -o -name 'dcn_3_1_4*' \
      -o -name 'sdma_6_0_1*' -o -name 'vcn_4_0_2*' \) -delete
fi
# keep rtl_nic too: the mini PC's wired ports are Realtek 2.5GbE (r8169 driver). i915 and xe (Intel GPUs) are there
# only in the all-vendor build, which selects them; they are kept whole (about 32 MB).
find "$T/lib/firmware" -mindepth 1 -maxdepth 1 ! -name amdgpu ! -name rtl_nic ! -name i915 ! -name xe \
  -exec rm -rf {} + 2>/dev/null
rm -rf "$T/usr/include" "$T/usr/share/man" "$T/usr/share/doc"
mkdir -p "$T/models"

# NVIDIA user space for the all-vendor build (AIBOOT_CONFIG=all): the Vulkan ICD and its helpers and the GSP
# firmware, from the extracted Ubuntu packages in $AIBOOT_NV_PARTS (images/nvidia/fetch_nvidia.sh). They are
# NVIDIA binaries built against an old glibc (newest symbol GLIBC_2.10), so they run on this image's glibc.
# Not redistributable as far as anyone here checked: never publish an image built with them.
if [ -e "$T/lib/modules/nv/nvidia.ko" ] && [ -n "${AIBOOT_NV_PARTS:-}" ]; then
  NV="$AIBOOT_NV_PARTS"; L=usr/lib/x86_64-linux-gnu; V=$(basename "$(ls -d "$NV"/lib/firmware/nvidia/*/ | head -1)")
  for f in libGLX_nvidia.so.0 "libnvidia-glcore.so.$V" "libnvidia-glvkspirv.so.$V" "libnvidia-gpucomp.so.$V" \
           "libnvidia-glsi.so.$V" "libnvidia-tls.so.$V"; do
    cp -L "$NV/$L/$f" "$T/usr/lib/"
  done
  mkdir -p "$T/usr/share/vulkan/icd.d" "$T/lib/firmware/nvidia/$V"
  sed 's|"library_path": ".*"|"library_path": "/usr/lib/libGLX_nvidia.so.0"|' \
    "$NV/usr/share/vulkan/icd.d/nvidia_icd.json" > "$T/usr/share/vulkan/icd.d/nvidia_icd.json"
  cp "$NV/lib/firmware/nvidia/$V/gsp_ga10x.bin" "$NV/lib/firmware/nvidia/$V/ucodes_ga10x.bin" "$T/lib/firmware/nvidia/$V/"
  echo "post-build.sh: NVIDIA $V user space and GSP firmware added"
elif [ -e "$T/lib/modules/nv/nvidia.ko" ]; then
  # the image that may be published: S99llama unpacks NVIDIA's user space and firmware at boot from NVIDIA's own
  # driver package (NVIDIA-Linux-x86_64-<version>.run) that the user copied onto the stick
  if [ -e "$T/usr/share/vulkan/icd.d/nvidia_icd.json" ]; then
    echo "post-build.sh: NVIDIA user space from an earlier build is in $T: use a fresh output directory" >&2; exit 1
  fi
  echo "post-build.sh: no NVIDIA user space in the image; read from the stick at boot"
fi

# The aiboot version this image was built from, printed on the userspace line (for reports from the field).
V=$(git -C "$(dirname "$0")" describe --tags --always --dirty 2>/dev/null || echo unknown)
echo "$V ${AIBOOT_CONFIG:-amd}" > "$T/etc/aiboot-version"

# Evidence collector for hardware boots (docs/hardware-boot-checklist.ko.md).
install -m 0755 "$(dirname "$0")/../../../tools/collect.sh" "$T/usr/bin/collect.sh"
chmod 0755 "$T/usr/libexec/aishell" "$T/etc/init.d/S99llama"
# tty1: a root shell only with the kernel argument aishell=1 (/usr/libexec/aishell).
grep -q '^tty1::' "$T/etc/inittab" || echo 'tty1::respawn:/usr/libexec/aishell' >> "$T/etc/inittab"
