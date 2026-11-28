#!/bin/bash
# Build llama-server with the Vulkan backend (AMD RADV / Intel ANV at run time; CPU fallback when no device).
# Needs: libvulkan-dev, glslc, spirv-headers, cmake, a C++17 compiler.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/../common/versions.sh"
cd "$WORK"
cmake -S llama.cpp -B build-vk -DGGML_VULKAN=ON -DGGML_NATIVE=OFF -DBUILD_SHARED_LIBS=OFF \
  -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DCMAKE_BUILD_TYPE=Release
cmake --build build-vk -j"$JOBS" --target llama-server
cp build-vk/bin/llama-server llama-server-vk && strip llama-server-vk
ldd llama-server-vk | grep -i vulkan
