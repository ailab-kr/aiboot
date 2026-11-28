# Unified image (NVIDIA + AMD + Intel)

One initramfs for any x86-64 PC. At boot, [`init`](init) reads the PCI display-class vendor ID and picks the path:

| Vendor ID | Path |
|---|---|
| 10de | `nvidia.ko` + `nvidia-uvm.ko` + NVIDIA Vulkan ICD + `llama-server` (Vulkan); with `aiengine=opencuda` the OpenCuda build instead, if the image was built with `AIBOOT_NV_OPENCUDA=1` |
| 1002 | amdgpu and its module chain + AMD firmware + Mesa RADV + `llama-server` (Vulkan) |
| 8086 | xe / i915 and their chains + Intel firmware + Mesa ANV + `llama-server` (Vulkan) |
| none | `llama-server` (Vulkan build) on the CPU |

Kernel argument `aiforce=lvp` forces the software Vulkan driver (lavapipe) to test the Vulkan path without a GPU.

## Build

Extra packages on top of [`../nvidia`](../nvidia/README.md): `libvulkan-dev glslc spirv-headers`.

```sh
bash ../common/fetch_base.sh
bash ../nvidia/fetch_nvidia.sh
bash ../nvidia/build_llama_opencuda.sh   # only with AIBOOT_NV_OPENCUDA=1
bash fetch_amd_intel.sh               # linux-firmware-{amd,intel}-graphics, mesa-vulkan-drivers, libvulkan1 (extracted)
bash build_llama_vulkan.sh            # llama-server with GGML_VULKAN=ON
bash make_initramfs.sh                # -> $WORK/initrd_uni.zst
bash ../common/boot_qemu.sh "$WORK/initrd_uni.zst" 4G 4
bash ../common/boot_qemu.sh "$WORK/initrd_uni.zst" 4G 4 aiforce=lvp
```

## Contents of v3 (measured 2026-11-28, before the Vulkan-default change)

v3 carried the OpenCuda build and libcuda for NVIDIA. With Vulkan as the NVIDIA default the image drops libcuda +
PTX JIT (149 MB) and the OpenCuda server (154 MB) and adds the NVIDIA Vulkan ICD and helpers (168 MB); the new
total has not been measured.

| Part | Size |
|---|---:|
| Kernel modules (amdgpu chain 15, xe chain 16, i915 chain 9, plus nvidia) | 90 MB |
| Firmware, kept zstd-compressed (amdgpu 28, i915 9.6, xe 3.3, NVIDIA GSP 85 MB) | 122 MB |
| Libraries (libcuda, ptxjit, Mesa RADV/ANV/lavapipe, Vulkan loader, libLLVM pulled in by RADV and lavapipe, glibc) | 340 MB |
| Both `llama-server` builds | 213 MB |
| Qwen3-0.6B Q8_0 | 610 MB |
| initramfs total | about 1.37 GB, 867 MB zstd |

## Measured (QEMU/KVM, no GPU)

- No GPU: QEMU start → `/health` 2.6 s, 51.5 tok/s on 4 vCPU, correct Korean reply.
- `aiforce=lvp`: `/health` 10.3 s, 7.1 tok/s. The slow speed and start point to the Vulkan path running on
  lavapipe; the device line itself was not seen in the console log.

## Not verified yet

- Any real NVIDIA, AMD or Intel GPU (the modules, firmware and Mesa drivers are only packaged and loaded in QEMU).
- The NVIDIA Vulkan path on Linux: the ICD has never run on Linux here (WSL2 has none; the speed numbers are from
  the Windows driver), and its file list is read from the package, not observed at run time.
- The image after the Vulkan-default change: not rebuilt or booted yet.
- The AMD-only Buildroot image in [`../amd-buildroot`](../amd-buildroot/README.md) is far smaller (about 40 MB plus
  the model). A final image probably combines that approach with the NVIDIA parts (about 260 MB).
- RADV here is the Ubuntu build that links libLLVM (about 130 MB); a Mesa build without LLVM would shrink the image.
