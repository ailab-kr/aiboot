#!/bin/bash
# Build llama-server (unmodified llama.cpp) for NVIDIA GPUs with OpenCuda instead of the NVIDIA CUDA toolkit.
# The result needs only the driver's libcuda.so.1 at run time (no cudart / cuBLAS).
# Needs: cmake >= 3.20, clang/lld/llvm (tested with 21), python3. Configuration from OpenCuda cards/apps/llama-cpp.md.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/../common/versions.sh"
cd "$WORK"
[ -d opencuda ] || git clone -q "$OPENCUDA_REPO" opencuda
git -C opencuda checkout -q "$OPENCUDA_COMMIT"
cmake -S opencuda -B opencuda/build -DCMAKE_BUILD_TYPE=Release
cmake --build opencuda/build -j"$JOBS"
TK=$WORK/opencuda/build/toolkit
cmake -S llama.cpp -B build-ocu-nv -DCMAKE_TOOLCHAIN_FILE="$TK/cmake/OcuCUDA.cmake" -DOCU_TARGET=nvidia \
  -DGGML_CUDA=ON -DGGML_NATIVE=OFF -DCMAKE_CUDA_ARCHITECTURES=50 \
  -DGGML_CUDA_FA=OFF -DGGML_CUDA_GRAPHS=OFF -DGGML_CUDA_NO_VMM=ON -DGGML_CUDA_NO_PEER_COPY=ON -DGGML_CUDA_NCCL=OFF \
  -DBUILD_SHARED_LIBS=OFF -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DGGML_CCACHE=OFF -DCMAKE_BUILD_TYPE=Release
cmake --build build-ocu-nv -j"$JOBS" --target llama-server
cp build-ocu-nv/bin/llama-server llama-server-cuda && strip llama-server-cuda
ldd llama-server-cuda
