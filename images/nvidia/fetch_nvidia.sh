#!/bin/bash
# Fetch NVIDIA open kernel modules (built and signed for the Ubuntu kernel), GSP firmware and driver user space.
# Downloaded and extracted only. Redistribution terms of these files are not reviewed yet: do not publish the result.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/../common/versions.sh"
cd "$WORK"; mkdir -p nvdebs nv
( cd nvdebs && apt-get download "linux-modules-nvidia-$NVIDIA_BRANCH-open-$UBUNTU_KERNEL" \
    "nvidia-firmware-$NVIDIA_BRANCH-$NVIDIA_VERSION" "libnvidia-compute-$NVIDIA_BRANCH" "nvidia-kernel-common-$NVIDIA_BRANCH" )
for d in nvdebs/*.deb; do dpkg-deb -x "$d" nv; done
find nv -name 'nvidia*.ko' -exec ls -l {} \; | awk '{print $5, $NF}'
ls -l nv/lib/firmware/nvidia/"$NVIDIA_VERSION"/ | awk 'NR>1{print $5, $NF}'
