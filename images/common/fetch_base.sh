#!/bin/bash
# Fetch the parts every image shares: Ubuntu kernel + modules, busybox, the model, llama.cpp source.
# Debian packages are downloaded and extracted only (nothing is installed on the build host).
# Build host: Ubuntu 26.04 x86-64 (or WSL2) with apt, git, curl, zstd, cpio.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/versions.sh"
cd "$WORK"; mkdir -p debs base
# linux-firmware-realtek: only rtl_nic (wired Realtek NICs) is used, see hw_parts.sh
( cd debs && apt-get download "linux-image-$UBUNTU_KERNEL" "linux-modules-$UBUNTU_KERNEL" busybox-static linux-firmware-realtek )
for d in debs/linux-image-*.deb debs/linux-modules-[0-9]*.deb debs/busybox-static_*.deb debs/linux-firmware-realtek_*.deb; do
  dpkg-deb -x "$d" base; done
cp "base/boot/vmlinuz-$UBUNTU_KERNEL" vmlinuz
MODEL=models/$(basename "$MODEL_URL"); mkdir -p models; [ -s "$MODEL" ] || curl -fL -o "$MODEL" "$MODEL_URL"
[ -d llama.cpp ] || git clone -q "$LLAMA_REPO" llama.cpp
git -C llama.cpp fetch -q origin "$LLAMA_COMMIT" 2>/dev/null || true
git -C llama.cpp checkout -q "$LLAMA_COMMIT"
echo "kernel: $(ls -l vmlinuz | awk '{print $5}') bytes, model: $(ls -l "$MODEL" | awk '{print $5}') bytes"
