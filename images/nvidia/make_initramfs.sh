#!/bin/bash
# Assemble the NVIDIA image (v2): one zstd initramfs with busybox, nvidia.ko + nvidia-uvm.ko, GSP firmware
# (ga10x files only; Turing tu10x files are left out), libcuda + ptxjit, the OpenCuda llama-server and the model.
# Run after ../common/fetch_base.sh, fetch_nvidia.sh and build_llama_opencuda.sh.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/../common/versions.sh"
cd "$WORK"; R=$WORK/root_nv; NVM=nv/lib/modules/$UBUNTU_KERNEL/kernel/nvidia-$NVIDIA_BRANCH-open
rm -rf "$R"; mkdir -p "$R"/{bin,proc,sys,dev,tmp,lib/modules,lib/firmware/nvidia/$NVIDIA_VERSION,usr/lib/x86_64-linux-gnu}
cp base/usr/bin/busybox "$R/bin/"
for a in sh mount ip cat echo sleep ls free dmesg insmod grep cut; do ln -sf busybox "$R/bin/$a"; done
cp "$NVM/nvidia.ko" "$NVM/nvidia-uvm.ko" "$R/lib/modules/"
cp nv/lib/firmware/nvidia/"$NVIDIA_VERSION"/{gsp_ga10x.bin,ucodes_ga10x.bin} "$R/lib/firmware/nvidia/$NVIDIA_VERSION/"
cp -L nv/usr/lib/x86_64-linux-gnu/{libcuda.so.1,libnvidia-ptxjitcompiler.so.1} "$R/usr/lib/x86_64-linux-gnu/"
cp llama-server-cuda "$R/bin/llama-server"
# glibc and C++ runtime from the build host (same distribution as the kernel)
for b in "$R/bin/llama-server" "$R/usr/lib/x86_64-linux-gnu/libcuda.so.1"; do
  for lib in $(ldd "$b" | grep -oE '/[^ ]+\.so[^ ]*' | grep -v -e libcuda -e libnvidia); do
    mkdir -p "$R$(dirname "$lib")"; [ -e "$R$lib" ] || cp -L "$lib" "$R$lib"; done
done
cp models/model.gguf "$R/model.gguf"
cp "$HERE/init" "$R/init"; chmod +x "$R/init"
du -sh "$R"/lib/modules "$R"/lib/firmware "$R"/usr/lib "$R"/bin/llama-server "$R"/model.gguf
( cd "$R" && find . | cpio -o -H newc 2>/dev/null | zstd -3 -T0 -q -f -o "$WORK/initrd_nv.zst" )
ls -l "$WORK/initrd_nv.zst"
