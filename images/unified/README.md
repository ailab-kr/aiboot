# Unified image (NVIDIA + AMD + Intel)

One initramfs for any x86-64 PC. At boot, [`../common/init`](../common/init) (shared with the NVIDIA image,
following [`docs/contract.md`](../../docs/contract.md)) reads the PCI display-class vendor ID and picks the path:

| Vendor ID | Path |
|---|---|
| 10de | `nvidia.ko` + `nvidia-uvm.ko` + NVIDIA Vulkan ICD + `llama-server` (Vulkan); with `aiengine=opencuda` the OpenCuda build instead, if the image was built with `AIBOOT_NV_OPENCUDA=1` |
| 1002 | amdgpu and its module chain + AMD firmware + Mesa RADV + `llama-server` (Vulkan) |
| 8086 | xe / i915 and their chains + Intel firmware + Mesa ANV + `llama-server` (Vulkan) |
| none | `llama-server` (Vulkan build) on the CPU |

Kernel arguments (contract section 4): `aiforce=lvp` (software Vulkan, to test the Vulkan path without a GPU),
`aiforce=cpu`, `aiengine=opencuda`, `aictx=`, `aikey=` (a file `/models/aikey` wins), `aicollect=1`, `aishell=1`,
and the test hook `aigpu=nvidia|amd|intel|none`, which takes that vendor's path whatever the PCI bus shows.
The model is the first `/models/*.gguf` (in the initramfs, or on a partition, which wins); the network is DHCP on
eth0; server output goes to `/var/log/llama-server.log` and its device lines are copied to the console.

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
bash ../common/test_matrix.sh "$WORK/initrd_uni.zst" 4G 4   # every path QEMU can reach, see below
```

## Basic functions, checked in QEMU (2026-11-28, `test_matrix.sh`, 4 GB, 4 vCPU, no GPU)

| Scenario | What it shows | Result |
|---|---|---|
| none / vga | no display device, or QEMU's VGA (vendor 1234): CPU fallback | pass |
| amd-ati | QEMU's `ati-vga` has AMD's real vendor ID 1002: detection, amdgpu chain (15 modules) loads; amdgpu does not drive this old chip, so no render node | pass |
| intel | `aigpu=intel`: xe and i915 chains load; no Intel GPU in QEMU | pass |
| nvidia | `aigpu=nvidia`: `nvidia.ko` passes the signature check and refuses with "No such device" (`insmod=nodev`); CPU fallback | pass |
| lavapipe | `aiforce=lvp`: Vulkan end to end on Mesa's software driver; console shows `using device Vulkan0 (llvmpipe ...)`, `offloaded 29/29 layers to GPU` | pass, 4.3 tok/s |
| cpu-ctx | `aiforce=cpu aictx=2048`: `-ngl 0`, context 2048 | pass |
| key / nokey | `aikey=`: chat works with the key, 401 without | pass |
| collect | `aicollect=1`: `collect.sh` report on the console | pass |
| usb-disk / nvme-disk | the model on an ext4 USB stick (xhci + usb-storage) / NVMe disk: drivers load, the stick is waited for, the partition wins | pass |
| foreign-disk | an ext4 disk without a `.gguf` (like a Windows disk): ignored, packed model used | pass |
| nic-e1000e / nic-igb | Intel NIC models instead of virtio-net: driver modules, link wait, DHCP | pass |

16 of 16 as expected (final round on 2026-11-28, with the settings-file scenario). QEMU start to `/health` 4.2–13.7 s (the AMD and
Intel paths spend 5–7 s loading module chains); CPU generation 69.1–74.0 tok/s. Scenario list and usage:
[`../common/README.md`](../common/README.md). The lavapipe run shows the console lines a real GPU must produce on
hardware day, with the GPU's name in place of llvmpipe.

## Physical-PC parts (`../common/hw_parts.sh`)

The Ubuntu kernel builds NVMe, USB storage and most wired NIC drivers as modules, so the image carries them:
nvme (5 modules with dependencies), usb-storage + uas, r8169 (Realtek 1G/2.5G), r8152 (Realtek USB), igc, e1000e,
igb, and the Realtek NIC firmware (`rtl_nic`, 180 KB). Wi-Fi is not supported: plug in a cable.

## Size after the Vulkan-default change (2026-11-28)

| Part | Size |
|---|---:|
| Kernel modules (amdgpu chain 15, xe chain 16, i915 chain 9, plus nvidia) | 90 MB |
| Firmware, kept zstd-compressed | 122 MB |
| Libraries (NVIDIA Vulkan ICD and helpers, Mesa RADV/ANV/lavapipe, Vulkan loader, libLLVM, glibc) | 366 MB |
| `llama-server` (Vulkan build, llama.cpp 0fb8f15) | 60 MB |
| Qwen3-0.6B Q8_0 | 610 MB |
| initramfs, zstd | 873 MB (with the physical-PC parts) |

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
- The AMD-only Buildroot image in [`../amd-buildroot`](../amd-buildroot/README.md) is far smaller (about 40 MB plus
  the model). A final image probably combines that approach with the NVIDIA parts (about 260 MB).
- RADV here is the Ubuntu build that links libLLVM (about 130 MB); a Mesa build without LLVM would shrink the image.
