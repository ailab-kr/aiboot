#!/bin/bash
# Fetch AMD and Intel GPU firmware, Mesa Vulkan drivers (RADV, ANV, lavapipe) and the Vulkan loader. Extract only.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/../common/versions.sh"
cd "$WORK"; mkdir -p gpudebs gpu
( cd gpudebs && apt-get download linux-firmware-amd-graphics linux-firmware-intel-graphics mesa-vulkan-drivers libvulkan1 )
for d in gpudebs/*.deb; do dpkg-deb -x "$d" gpu; done
du -sh gpu/usr/lib/firmware/amdgpu gpu/usr/lib/firmware/i915 gpu/usr/lib/firmware/xe 2>/dev/null || true
ls gpu/usr/share/vulkan/icd.d/
