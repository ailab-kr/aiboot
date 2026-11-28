# NVIDIA image

One kernel + one zstd initramfs that boots straight into `llama-server` on an NVIDIA GPU (RTX 50 / Blackwell tested
only in QEMU so far).

**Engine (since 2026-11-28): Vulkan by default.** `llama-server` is llama.cpp's Vulkan build running on the NVIDIA
Vulkan driver (the same server as the AMD and Intel paths of the [unified image](../unified/README.md)). The
[OpenCuda](https://github.com/ailab-kr/opencuda) build is kept as an option: build with
`AIBOOT_ENGINES="vulkan opencuda"` and boot with the kernel argument `aiengine=opencuda`.

Why: on the same RTX 5070 Ti, Vulkan ran at the official CUDA build's speed and OpenCuda at 1/4 to 1/10 of it,
while the extra NVIDIA user space is about the same size (Vulkan about 176 MB, OpenCuda's libcuda + PTX JIT
149 MB). Numbers and conditions: [`docs/results/2026-11-28.md`](../../docs/results/2026-11-28.md) §6.

## Build

Build host: Ubuntu 26.04 x86-64 (WSL2 works). Packages: `git curl zstd cpio cmake python3 binutils` and, for the
Vulkan build, `libvulkan-dev glslc spirv-headers`; for the OpenCuda option also `clang lld llvm`. Plus
`qemu-system-x86 bc` for the boot test and `grub-pc-bin grub-efi-amd64-bin mtools xorriso` for the ISO.
Versions are pinned in [`../common/versions.sh`](../common/versions.sh); everything is written under `$WORK`
(default `./work`, git-ignored). On WSL2, check the free space of the Windows drive that holds `ext4.vhdx`, not
`df` inside WSL: the virtual disk grows on the Windows side and does not shrink by itself.

```sh
bash ../common/fetch_base.sh          # Ubuntu kernel + modules, busybox (extracted, not installed), model, llama.cpp
bash fetch_nvidia.sh                  # nvidia-open modules (Canonical-signed), GSP firmware, Vulkan ICD, libcuda + ptxjit
bash ../unified/build_llama_vulkan.sh # llama-server with GGML_VULKAN=ON (default engine)
bash build_llama_opencuda.sh          # only for the OpenCuda option
bash make_initramfs.sh                # -> $WORK/initrd_nv.zst  (AIBOOT_ENGINES="vulkan" by default)
bash ../common/boot_qemu.sh "$WORK/initrd_nv.zst" 4G 4     # QEMU/KVM boot test (no GPU)
bash ../common/make_iso.sh "$WORK/initrd_nv.zst" "$WORK/aiboot-nvidia.iso"   # optional; never writes to a device
```

## NVIDIA parts (615.71.09, from the Ubuntu packages)

| Part | Size | Used by |
|---|---:|---|
| `nvidia.ko` + `nvidia-uvm.ko` (open, signed by Canonical, no module dependencies) | 21.4 + 4.0 MB | every engine |
| GSP firmware `gsp_ga10x.bin` + `ucodes_ga10x.bin` (the Turing `tu10x` files are not needed) | 27 + 58 MB | every engine |
| Vulkan ICD `libGLX_nvidia.so.0` + `libnvidia-glcore` + `-glvkspirv` + `-gpucomp` + `-glsi` + `-tls`, `nvidia_icd.json` | 1.2 + 41.9 + 10.5 + 121.6 + 0.6 + 0.02 MB (168 MB copied) | Vulkan (default) |
| `libcuda.so` + `libnvidia-ptxjitcompiler.so` (the PTX JIT is needed: OpenCuda ships sm_50 PTX) | 112 + 37 MB | OpenCuda option |

The Vulkan list is what the packages contain and what `libGLX_nvidia` links against; it is an estimate of what the
driver loads at run time (see "Not verified yet").

## Measured

The v2 layout (OpenCuda only, measured 2026-11-28 in QEMU/KVM on a WSL2 host, no GPU):

| Part | Size |
|---|---:|
| `llama-server` built with OpenCuda (stripped) | 154 MB |
| Qwen3-0.6B Q8_0 | 610 MB |
| initramfs total with the kernel parts and libcuda | about 1.02 GB, 741 MB zstd |

- QEMU start → `/health`: 2.6 s at 3 GB and 4 GB RAM (kernel and initrd loaded directly by QEMU, so no
  firmware, GRUB or USB read time). 2 GB fails: unpacking the initramfs needs the compressed and the unpacked copy
  in memory at once.
- `nvidia.ko` passes the signature check and loads; with no GPU it reports `NVRM: No NVIDIA GPU found` and
  `llama-server` falls back to the CPU (48.9 tok/s on 4 vCPU).
- ISO (grub-mkrescue, 772 MB) booted as a CD (BIOS): `/health` after 51 s, almost all of it GRUB reading the
  initramfs through BIOS calls.
- A CPU-only variant (no NVIDIA parts, 624 MB): 1.4–1.6 s, works with 2 GB.

The Vulkan-default image has **not been rebuilt and booted yet** (the scripts were changed and syntax-checked; the
NVIDIA Vulkan part list was checked against the extracted package).

## Not verified yet

- **Whether the NVIDIA Vulkan ICD finds the GPU on Linux at all.** The Vulkan speed numbers come from the Windows
  driver (official llama.cpp Windows build); WSL2 has no NVIDIA Vulkan ICD, so nothing was run on Linux.
- **The exact NVIDIA Vulkan file list.** It was read from the extracted `libnvidia-gl` package and `ldd`; libraries
  the driver opens with `dlopen` may be missing, and `libnvidia-eglcore` (39 MB) was left out on the guess that
  Vulkan compute does not need it.
- The Vulkan-default image itself: rebuild, QEMU boot, size.
- USB boot on a physical machine; GSP load and GPU initialisation on a real GPU inside this image.
- Module loading with Secure Boot on (the modules are Canonical-signed, but the ISO's GRUB EFI is not signed).
- Networking on real hardware (`init` sets the QEMU user-network address; replace with DHCP).
- Redistribution terms of the NVIDIA files: none of them may be committed or published from this repository.
