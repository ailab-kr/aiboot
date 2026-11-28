# NVIDIA image

One kernel + one zstd initramfs that boots straight into `llama-server` on an NVIDIA GPU (RTX 50 / Blackwell tested
only in QEMU so far). The server is llama.cpp built with [OpenCuda](https://github.com/ailab-kr/opencuda), so the
image needs the driver (kernel modules, GSP firmware, `libcuda`) but no CUDA toolkit libraries (no cudart, no cuBLAS).

## Build

Build host: Ubuntu 26.04 x86-64 (WSL2 works). Packages: `git curl zstd cpio cmake clang lld llvm python3 binutils`,
plus `qemu-system-x86 bc` for the boot test and `grub-pc-bin grub-efi-amd64-bin mtools xorriso` for the ISO.
Versions are pinned in [`../common/versions.sh`](../common/versions.sh); everything is written under `$WORK`
(default `./work`, git-ignored).

```sh
bash ../common/fetch_base.sh          # Ubuntu kernel + modules, busybox (extracted, not installed), model, llama.cpp
bash fetch_nvidia.sh                  # nvidia-open modules (Canonical-signed), GSP firmware, libcuda + ptxjit
bash build_llama_opencuda.sh          # OpenCuda toolkit, then llama-server for OCU_TARGET=nvidia
bash make_initramfs.sh                # -> $WORK/initrd_nv.zst
bash ../common/boot_qemu.sh "$WORK/initrd_nv.zst" 4G 4     # QEMU/KVM boot test (no GPU)
bash ../common/make_iso.sh "$WORK/initrd_nv.zst" "$WORK/aiboot-nvidia.iso"   # optional; never writes to a device
```

## Contents of v2 (measured 2026-11-28)

| Part | Size |
|---|---:|
| Ubuntu kernel 7.0.0-44-generic (separate file) | 17 MB |
| `nvidia.ko` + `nvidia-uvm.ko` (615.71.09 open, signed by Canonical, no module dependencies) | 21.4 + 4.0 MB |
| GSP firmware `gsp_ga10x.bin` + `ucodes_ga10x.bin` (the Turing `tu10x` files are not needed) | 27 + 58 MB |
| `libcuda.so` + `libnvidia-ptxjitcompiler.so` (the PTX JIT is needed: OpenCuda ships sm_50 PTX) | 112 + 37 MB |
| `llama-server` built with OpenCuda (stripped) | 154 MB |
| Qwen3-0.6B Q8_0 | 610 MB |
| initramfs total | about 1.02 GB, 741 MB zstd |

## Measured (QEMU/KVM on a WSL2 host, no GPU)

- QEMU start → `/health`: 2.6 s at 3 GB and 4 GB RAM (kernel and initrd loaded directly by QEMU, so no
  firmware, GRUB or USB read time). 2 GB fails: unpacking the initramfs needs the compressed and the unpacked copy
  in memory at once.
- `nvidia.ko` passes the signature check and loads; with no GPU it reports `NVRM: No NVIDIA GPU found` and
  `llama-server` falls back to the CPU (48.9 tok/s on 4 vCPU).
- ISO (grub-mkrescue, 772 MB) booted as a CD (BIOS): `/health` after 51 s, almost all of it GRUB reading the
  initramfs through BIOS calls.
- A CPU-only variant (no NVIDIA parts, 624 MB): 1.4–1.6 s, works with 2 GB.
- OpenCuda llama.cpp on a real RTX 5070 Ti (outside this image, shared GPU): correct (`test-backend-ops`
  15,920/15,920 with 76 documented exclusions) but tg128 45.5 tok/s on Qwen3-0.6B Q8_0 against 364 tok/s for the
  official CUDA build of the same commit. Use the official build when speed matters (about 0.9 GB of cudart/cuBLAS
  more).

## Not verified yet

- USB boot on a physical machine; GSP load and CUDA initialisation on a real GPU inside this image.
- Module loading with Secure Boot on (the modules are Canonical-signed, but the ISO's GRUB EFI is not signed).
- Networking on real hardware (`init` sets the QEMU user-network address; replace with DHCP).
- Redistribution terms of the NVIDIA files: none of them may be committed or published from this repository.
