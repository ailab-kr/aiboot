#!/bin/bash
# Assemble the unified image: NVIDIA parts (see ../nvidia) + amdgpu/xe/i915 module chains + AMD/Intel firmware
# + Mesa Vulkan drivers + the Vulkan llama-server (one engine for every vendor) + the model, in one zstd initramfs.
# NVIDIA uses its own Vulkan ICD by default. AIBOOT_NV_OPENCUDA=1 also packs the OpenCuda llama-server
# (libcuda + PTX JIT) for NVIDIA, picked at boot with the kernel argument aiengine=opencuda.
# Run after ../common/fetch_base.sh, ../nvidia/fetch_nvidia.sh, fetch_amd_intel.sh, build_llama_vulkan.sh
# (and ../nvidia/build_llama_opencuda.sh when AIBOOT_NV_OPENCUDA=1).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/../common/versions.sh"; source "$HERE/../common/nvidia_parts.sh"; source "$HERE/../common/hw_parts.sh"
cd "$WORK"; R=$WORK/root_uni; KV=$UBUNTU_KERNEL; LIB=$NV_LIB
rm -rf "$R"; mkdir -p "$R"/{bin,sbin,proc,sys,dev,tmp,run,etc,models,var/log,usr/bin,usr/sbin,$LIB,usr/share/vulkan/icd.d,lib/modules/$KV}
cp base/usr/bin/busybox "$R/bin/"
ln -sf busybox "$R/bin/sh"   # init runs `busybox --install -s /bin` for the other applets
# NVIDIA: kernel parts + Vulkan ICD; OpenCuda engine only on request
nvidia_kernel_parts lib/modules/nv
nvidia_vulkan_parts
if [ "${AIBOOT_NV_OPENCUDA:-0}" = 1 ]; then nvidia_cuda_parts; cp llama-server-cuda "$R/bin/llama-server-cuda"; fi
# AMD / Intel kernel modules with their dependency chains, in load order
/usr/sbin/depmod -b base/usr "$KV"
for m in amdgpu xe i915; do
  : > "$R/etc/$m.order"
  for f in $(/usr/sbin/modprobe -d base/usr -S "$KV" --show-depends "$m" | awk '/^insmod/{print $2}'); do
    b=$(basename "$f" .zst); [ -e "$R/lib/modules/$KV/$b" ] || zstd -dq "$f" -o "$R/lib/modules/$KV/$b"
    echo "/lib/modules/$KV/$b" >> "$R/etc/$m.order"
  done
done
# firmware stays zstd-compressed: the Ubuntu kernel has CONFIG_FW_LOADER_COMPRESS_ZSTD=y
cp -r gpu/usr/lib/firmware/amdgpu gpu/usr/lib/firmware/i915 gpu/usr/lib/firmware/xe "$R/lib/firmware/"
cp gpu/$LIB/libvulkan_{radeon,intel,lvp}.so "$R/$LIB/"
for j in radeon_icd intel_icd lvp_icd; do
  sed 's|"library_path": ".*/|"library_path": "/usr/lib/x86_64-linux-gnu/|' "gpu/usr/share/vulkan/icd.d/$j.json" > "$R/usr/share/vulkan/icd.d/$j.json"
done
cp -L gpu/$LIB/libvulkan.so.1 "$R/$LIB/"
cp llama-server-vk "$R/bin/llama-server-vk"
# shared libraries from the build host (same distribution as the Mesa packages); RADV and lavapipe pull in libLLVM
for b in "$R"/bin/llama-server-* "$R"/$LIB/*.so*; do
  for lib in $(ldd "$b" 2>/dev/null | grep -oE '/[^ ]+\.so[^ ]*'); do
    case $lib in */libcuda.so*|*/libnvidia*|*/libGLX_nvidia*) continue ;; esac
    [ -e "$R$lib" ] || { mkdir -p "$R$(dirname "$lib")"; cp -L "$lib" "$R$lib"; }
  done
done
MODEL=models/$(basename "$MODEL_URL"); cp "$MODEL" "$R/models/"
hw_parts   # storage + wired network drivers and Realtek NIC firmware for physical PCs
cp "$HERE/../common/init" "$R/init"; chmod +x "$R/init"
install -m 0755 "$HERE/../../tools/collect.sh" "$R/usr/bin/collect.sh"
du -sh "$R"/lib/modules "$R"/lib/firmware "$R"/usr/lib "$R"/bin "$R"/models
echo "module chains: amdgpu $(wc -l < "$R/etc/amdgpu.order"), xe $(wc -l < "$R/etc/xe.order"), i915 $(wc -l < "$R/etc/i915.order")"
( cd "$R" && find . | cpio -o -H newc 2>/dev/null | zstd -3 -T0 -q -f -o "$WORK/initrd_uni.zst" )
ls -l "$WORK/initrd_uni.zst"
