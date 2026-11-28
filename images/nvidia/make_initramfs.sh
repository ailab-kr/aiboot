#!/bin/bash
# Assemble the NVIDIA image: one zstd initramfs with busybox, nvidia.ko + nvidia-uvm.ko, GSP firmware (ga10x files
# only; Turing tu10x files are left out), the engine(s) and the model.
#   AIBOOT_ENGINES="vulkan"            (default) Vulkan llama-server + NVIDIA Vulkan user space
#   AIBOOT_ENGINES="vulkan opencuda"   also the OpenCuda llama-server (libcuda + PTX JIT); pick it at boot with
#                                      the kernel argument aiengine=opencuda
#   AIBOOT_ENGINES="opencuda"          the v2 layout (OpenCuda only)
# Run after ../common/fetch_base.sh, fetch_nvidia.sh, ../unified/build_llama_vulkan.sh (vulkan) and/or
# build_llama_opencuda.sh (opencuda).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/../common/versions.sh"; source "$HERE/../common/nvidia_parts.sh"; source "$HERE/../common/hw_parts.sh"
ENGINES=${AIBOOT_ENGINES:-vulkan}
cd "$WORK"; R=$WORK/root_nv
rm -rf "$R"; mkdir -p "$R"/{bin,sbin,proc,sys,dev,tmp,run,etc,models,var/log,usr/bin,usr/sbin,$NV_LIB}
cp base/usr/bin/busybox "$R/bin/"
ln -sf busybox "$R/bin/sh"   # init runs `busybox --install -s /bin` for the other applets
nvidia_kernel_parts lib/modules/nv
for e in $ENGINES; do
  case $e in
    vulkan)   nvidia_vulkan_parts; cp llama-server-vk "$R/bin/llama-server-vk" ;;
    opencuda) nvidia_cuda_parts;   cp llama-server-cuda "$R/bin/llama-server-cuda" ;;
    *) echo "unknown engine: $e" >&2; exit 1 ;;
  esac
done
echo "$ENGINES" > "$R/etc/engines"
# glibc, C++ runtime, Vulkan loader and X libraries the NVIDIA ICD links against, from the build host
for b in "$R"/bin/llama-server-* "$R"/$NV_LIB/*.so*; do
  for lib in $(ldd "$b" 2>/dev/null | grep -oE '/[^ ]+\.so[^ ]*'); do
    case $lib in */libcuda.so*|*/libnvidia*|*/libGLX_nvidia*) continue ;; esac
    [ -e "$R$lib" ] || { mkdir -p "$R$(dirname "$lib")"; cp -L "$lib" "$R$lib"; }
  done
done
MODEL=models/$(basename "$MODEL_URL"); cp "$MODEL" "$R/models/"
hw_parts   # storage + wired network drivers and Realtek NIC firmware for physical PCs
cp "$HERE/../common/init" "$R/init"; chmod +x "$R/init"
install -m 0755 "$HERE/../../tools/collect.sh" "$R/usr/bin/collect.sh"
du -sh "$R"/lib/modules "$R"/lib/firmware "$R/$NV_LIB" "$R"/bin "$R"/models
( cd "$R" && find . | cpio -o -H newc 2>/dev/null | zstd -3 -T0 -q -f -o "$WORK/initrd_nv.zst" )
ls -l "$WORK/initrd_nv.zst"
