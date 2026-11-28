# AMD image (Buildroot)

A Buildroot external tree that builds a Linux image whose only program is
`llama-server` (llama.cpp, Vulkan back end) on port 8080. The GPU path is the
in-kernel `amdgpu` driver plus Mesa RADV, targeting AMD Phoenix APUs
(Radeon 740M/760M/780M, gfx1103).

Built and measured on the mini PC (Ryzen 7 H 255, Radeon 780M) on
2026-11-28, inside WSL2 Ubuntu 26.04, booted in QEMU/KVM (nested). **Not
booted on the physical machine yet, and never run on a GPU** — see
"Not verified yet".

## What goes in

| Part | Version (resolved by Buildroot 2026.08.2) |
|---|---|
| Toolchain | Bootlin x86-64-v3 glibc stable (downloaded by Buildroot) |
| Kernel | 7.1.13 (`BR2_LINUX_KERNEL_LATEST_VERSION`), x86_64 defconfig + `kernel.fragment` (amdgpu built in, KFD off, virtio/NVMe/USB storage, r8169/igc) |
| GPU user space | Mesa 26.1.8, RADV only, no LLVM |
| Server | llama.cpp b8117 with Vulkan (Buildroot's `llama-cpp` package) |
| Firmware | linux-firmware 20260810, reduced by `post-build.sh` to the 13 Phoenix amdgpu files (2.9 MB) |
| Init | BusyBox; DHCP on eth0; `S99llama` mounts the model read-only and starts the server with `-ngl 99 -c 4096` |

Rootfs before compression is 141 MB; most of it is `libggml-vulkan` (54 MB)
and RADV (17 MB). Nothing from this list is stored in the repository: the
scripts download it.

## Layout

| Path | Content |
|---|---|
| `br2-external/` | external tree: `configs/aiboot_amd_defconfig`, `kernel.fragment`, `post-build.sh`, `overlay/etc/init.d/S99llama` |
| `br2-external/configs/single-efi.fragment` | turns the build into one EFI file (rootfs inside the kernel) |
| `scripts/fetch.sh` | Buildroot 2026.08.2 tarball and the test model (Qwen3-0.6B Q8_0), both SHA-256 checked |
| `scripts/build.sh [--efi]` | configure and build |
| `scripts/make-disks.sh [all\|split\|inram\|efi]` | model disk, model-in-initramfs file, GPT disk with ESP + model partition |
| `scripts/boot-qemu.sh split\|inram\|efi` | boot three times in QEMU/KVM, time QEMU start to `/health`, ask one question |

All output goes to `build/` (git-ignored), or to `$AIBOOT_WORK` if set.

## Build and boot

Host: x86-64 Linux with KVM. Packages used on Ubuntu 26.04: `build-essential
rsync bc unzip file cpio wget perl python3 libelf-dev libssl-dev flex bison
libncurses-dev` for Buildroot; `qemu-system-x86 ovmf gdisk mtools dosfstools
e2fsprogs zstd curl` for the disks and boot tests.

```sh
scripts/fetch.sh
scripts/build.sh            # kernel and initramfs apart (first build ~40 min)
scripts/make-disks.sh all
scripts/boot-qemu.sh split  # model on a separate disk
scripts/boot-qemu.sh inram  # model packed into the initramfs

scripts/build.sh --efi      # rebuild as one EFI file
scripts/make-disks.sh efi
scripts/boot-qemu.sh efi    # UEFI (OVMF) + GPT disk
```

Notes from the first build:

- On WSL2 the Windows `PATH` (with spaces, e.g. `/mnt/c/Program Files/...`) is appended to the Linux one, and
  Buildroot stops at once ("Your PATH contains spaces"). `build.sh` drops such entries for the build only (found
  on the workstation, 2026-11-28).
- On WSL2 the build (about 8 GB) grows `ext4.vhdx` on the Windows drive. Check that drive's free space, not `df`
  inside WSL: on 2026-11-28 a build filled the Windows drive and every WSL session failed until `wsl --shutdown`.
- `post-build.sh` now refuses an empty or non-Buildroot target directory (it deletes firmware and docs under
  `$1`; run by hand without an argument it would have acted on the host).
- Ubuntu 26.04 ships uutils coreutils; Buildroot rejects its `install`.
  `build.sh` puts GNU `install` (`/usr/bin/gnuinstall`) first in `PATH` for
  the build only.
- Running as root needs `FORCE_UNSAFE_CONFIGURE=1`; `build.sh` sets it.
- The first build took 37 minutes on 8 cores, mostly the toolchain download.
- `inram` appends an uncompressed cpio after `rootfs.cpio.zst`. The kernel
  reads it only if it starts on a 4-byte boundary, so `make-disks.sh` pads
  with zeros. Without the padding the model is silently missing ("Initramfs
  unpacking failed: invalid magic").

## Measured (QEMU/KVM nested in WSL2, 8 vCPUs, no GPU)

QEMU start to the first `GET /health` that returns ok, Qwen3-0.6B Q8_0.

| Form | Size without model | Time (3 runs) |
|---|---|---|
| `split`: bzImage + `rootfs.cpio.zst`, model on a read-only virtio disk | 18.3 MB + 22.5 MB | 1.6–2.3 s |
| `inram`: the same with the model inside the initramfs | one 662 MB file | 1.9–3.1 s |
| `efi`: one EFI file (`BOOTX64.EFI`) on an ESP, model on partition 2, OVMF firmware | 64 MB | 4.4–5.4 s (includes UEFI firmware) |

With no GPU, llama-server ran on the CPU: about 71 tok/s generation
(Qwen3-0.6B Q8_0, 8 vCPUs). For reference, the same model on the real
Radeon 780M under Windows (llama.cpp b12815, Vulkan) generated 112.3 tok/s
(tg64), pp512 3,681 tok/s.

When these scripts were written (2026-11-28, from the earlier one-off
scripts), they were run once against the existing build, without
rebuilding: `split` 2.07 s, `inram` 2.07–2.66 s, `efi` 3.28–4.29 s; all
three answered "Paris". The `split` and `inram` runs used the bzImage from the
`--efi` build, so they are a check that the scripts work, not new
measurements.

Keep the model on its own partition. Packed into the initramfs, a 4B or
larger model uses twice the RAM and the boot loader reads it all before the
kernel starts.

## Not verified yet

- The RADV/amdgpu path: QEMU had no GPU, so `/dev/dri` was empty and
  inference ran on the CPU. Whether the 13 firmware files are enough, and
  whether RADV without LLVM runs llama.cpp's shaders on gfx1103, is unknown.
- Booting from USB on the physical machine (Secure Boot must be off: the EFI
  file is unsigned).
- Network drivers on real hardware: only virtio-net was used.
- `build.sh` was not re-run end to end after it was rewritten from the
  one-off scripts. The configuration files are the ones that were built.
- The partition list in `S99llama` (`vda2 vda sda2 nvme0n1p2 sdb2`) was only
  exercised with `vda` and `vda2`.
