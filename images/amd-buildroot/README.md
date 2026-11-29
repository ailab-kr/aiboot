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
| Kernel | 7.1.13 (`BR2_LINUX_KERNEL_LATEST_VERSION`), x86_64 defconfig + `kernel.fragment` (amdgpu built in, KFD off, virtio/NVMe/USB storage + UAS, wired NICs r8169/igc/e1000e/igb and r8152 USB) |
| GPU user space | Mesa 26.1.8, RADV only, no LLVM |
| Server | llama.cpp b8117 with Vulkan (Buildroot's `llama-cpp` package) |
| Firmware | linux-firmware 20260810, reduced by `post-build.sh` to the 13 Phoenix amdgpu files (2.9 MB) and the Realtek NIC files (`rtl_nic`; the mini PC's ports are Realtek 2.5GbE) |
| Init | BusyBox; DHCP on eth0; `S99llama` mounts the model read-only and starts the server (see "What the image does at boot") |

Rootfs before compression is 141 MB; most of it is `libggml-vulkan` (54 MB)
and RADV (17 MB). Nothing from this list is stored in the repository: the
scripts download it.

## Layout

| Path | Content |
|---|---|
| `br2-external/` | external tree: `configs/aiboot_amd_defconfig`, `kernel.fragment`, `post-build.sh`, `overlay/etc/init.d/S99llama`, `overlay/usr/libexec/aishell` |
| `br2-external/configs/single-efi.fragment` | turns the build into one EFI file (rootfs inside the kernel) |
| `scripts/fetch.sh` | Buildroot 2026.08.2 tarball and the test model (Qwen3-0.6B Q8_0), both SHA-256 checked |
| `scripts/build.sh [--efi]` | configure and build |
| `scripts/make-disks.sh [all\|split\|inram\|efi]` | model disk, model-in-initramfs file, GPT disk with ESP + model partition |
| `scripts/boot-qemu.sh split\|inram\|efi` | boot three times in QEMU/KVM and check each boot with `tools/smoke.py` (QEMU start to `/health`, model id, one chat); `APPEND=` adds kernel arguments, `KEY=` gives smoke.py the API key |

All output goes to `build/` (git-ignored), or to `$AIBOOT_WORK` if set.
`post-build.sh` also copies `tools/collect.sh` into the image as
`/usr/bin/collect.sh`.

## What the image does at boot

`S99llama` follows `docs/contract.md`:

- **Boot log.** One line per stage on the console, for example (QEMU, no GPU):

  ```
  [aiboot] 0.78s userspace
  [aiboot] 0.79s gpu vendor=other id=1234:1111
  [aiboot] 0.79s driver ok=0 render= builtin=amdgpu
  [aiboot] 0.79s net ip=10.0.2.15 dhcp=ok
  [aiboot] 0.81s model file=Qwen3-0.6B-Q8_0.gguf from=disk
  [aiboot] 1.02s server engine=vulkan port=8080 auth=none pid=212 log=/var/log/llama-server.log
  [aiboot] 2.05s llama warning: no usable GPU found, --gpu-layers option will be ignored
  [aiboot] 2.06s ready ok=1
  ```

  `driver ok=1` means `/dev/dri/renderD128` exists, so a GPU was bound;
  `builtin=amdgpu` only says the driver is in the kernel. On an AMD GPU the
  script waits up to 5 s for the render node.
- **Server output** goes to `/var/log/llama-server.log` (RAM). When the server
  is listening (at most 300 s), the lines that show which device it uses
  (`ggml_vulkan: N = ...`, `offloaded N/N layers`, "no usable GPU", errors)
  are copied to the console as `[aiboot] llama ...`, then `[aiboot] ready`.
- **Model id** is the file name without `.gguf` (`--alias`).
- **Kernel arguments:**

  | Argument | Effect |
  |---|---|
  | `aiforce=cpu` | `-ngl 0`; amdgpu is built in, so it still binds the GPU |
  | `aictx=<tokens>` | `-c` (default 4096; a non-number is ignored) |
  | `aikey=<key>` | `--api-key`, used only when there is no `/models/aikey` |
  | `aicollect=1` | after `ready` (waiting at most 60 s), prints `collect.sh` between `[aiboot] collect begin` and `[aiboot] collect end` |
  | `aishell=1` | a root shell on tty1 (the screen); without it tty1 has none |

- **API key.** A non-empty file `aikey` next to the model (`/models/aikey`) is
  read with `--api-key-file`, and wins over `aikey=`. The key is never
  printed; the `server` line says `auth=file|cmdline|none`. A key given as
  `aikey=` stays readable in `/proc/cmdline`; it is written to `/run/aikey` (mode 0600, RAM) and passed with
  `--api-key-file`, so it is not in the server's process arguments.
- **Settings file.** The EFI file takes no arguments from the firmware, so the same words can be written in
  `aiboot.txt` on the stick's ESP (FAT; `make-disks.sh efi` writes a commented template). Kernel arguments win.
  Checked under OVMF with `aicollect=1 aictx=2048`. The image boots with 768 MB of RAM (0.6B model on a disk).
- **Shells.** The serial console (ttyS0) still logs `root` in without a
  password (Buildroot's default getty). The screen has a shell only with
  `aishell=1`.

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

After the boot changes above (2026-11-28, incremental rebuild of the
`--efi` build, `split` form, smoke.py, two rounds of 3): QEMU start to
`/health` 2.11–2.93 s; generation on the CPU 73.6–77.3 tok/s;
model id `Qwen3-0.6B-Q8_0` with no smoke.py warnings; `aiforce=cpu aictx=2048
aikey=...` gave context 2048, `engine=cpu`, `auth=cmdline`, and without the
key the chat request got 401; a key file on the model disk gave
`auth=file` and was used instead of `aikey=`; the key did not appear in the
console log; tty1 ran a shell with `aishell=1` and only `sleep` without it;
`aicollect=1` printed the collect.sh report at about 2.0 s.

Keep the model on its own partition. Packed into the initramfs, a 4B or
larger model uses twice the RAM and the boot loader reads it all before the
kernel starts.

## Checked with `images/common/test_matrix.sh` (2026-11-28, QEMU/KVM nested in WSL2, 4 GB, 4 vCPU, no GPU)

`KERNEL=<output>/images/bzImage bash ../common/test_matrix.sh <output>/images/rootfs.cpio.zst 4G 4` attaches the
model disk to every scenario. 13 of 13 as expected (final round, with the settings-file scenario) (intel, nvidia, lavapipe skipped: no `aigpu=` hook, no
lavapipe): no display device, VGA, `ati-vga` (AMD vendor ID, render-node wait), `aiforce=cpu aictx=2048`, key with
and without (key never on the console), `aicollect=1`, the model on a USB stick and on an NVMe disk, a foreign
disk without a model (skipped, model taken from the second disk), and Intel e1000e / igb NICs. `/health` after
2.1–9.8 s (the NIC scenarios wait for the link), CPU generation 76–79 tok/s.

The boot now also:
- tries every wired port: S40network asks for a lease on eth0, `S99llama` starts a client on the other ports and
  waits up to 8 s for an address (a link takes 1–4 s; the first try of S40network often has no lease yet);
- takes a partition only when it holds a `.gguf`, and waits for USB sticks (up to 15 s while a USB
  mass-storage device has no disk yet).
- `build.sh` reconfigures the kernel when `kernel.fragment` changed since the last build.
- The kernel has a built-in command line `console=tty0 console=ttyS0,115200`: the EFI file gets no arguments
  from the firmware, and the `[aiboot]` lines now reach both the screen and a serial port.
- `make-disks.sh` sizes model partitions for large models (ext4 `-m 0 -N 128`, 3 % + 128 MB) and uses scratch
  space under `$AIBOOT_WORK` (a 2.4 GB model did not fit the old size, nor `/tmp` as a 3.4 GB tmpfs).

`efi-disk.img` with Qwen3-4B Q4_K_M (2.8 GB), booted as a USB stick under OVMF (`../common/boot_usb_qemu.sh`):
`/health` 15.1 s after QEMU start, firmware included; the model came from `/dev/sda2`; 28.5 tok/s on 8 vCPU.

## The all-vendor build (`AIBOOT_CONFIG=all`, `./aiboot build all`)

The same image plus Intel and NVIDIA (`configs/all.fragment`). Everything in it is redistributable:
- **Intel:** Mesa's ANV Vulkan driver, the i915 and xe kernel drivers built in (`kernel-intel.fragment`) and the
  i915 and xe firmware (about 32 MB). Building ANV needs host LLVM, libclc and the SPIR-V translator, so the first
  build of this target takes much longer than `amd`.
- **NVIDIA:** the open kernel modules 615.71.09, built from source for this kernel (7.1.13) by the external
  package `aiboot-nvidia-open`, plus libX11, libXext and zstd.
- **Not in it: NVIDIA's own user space** (the Vulkan ICD and its helpers) and the GSP firmware. Their
  redistribution terms are not reviewed. The user copies NVIDIA's driver package,
  `NVIDIA-Linux-x86_64-615.71.09.run` from nvidia.com, unrenamed, next to the model. On an NVIDIA GPU, after the
  disks are found, `S99llama` unpacks six libraries, the ICD file and four GSP firmware files from it into RAM
  (`nvuser from=disk ...`; 2.2 s for the 505 MB package on the mini PC, 216 MB in RAM), then loads `nvidia.ko`.
  Another version is named on the console (`found=`) and not used. Without the package an NVIDIA PC runs on the
  CPU.
- `AIBOOT_NV_BAKE=1 ./aiboot build all` copies NVIDIA's user space in from the Ubuntu packages instead
  (`images/nvidia/fetch_nvidia.sh`), in its own output directory (`output-all-nv`). Never publish that image.

`S99llama` picks the NVIDIA, RADV or ANV ICD by the GPU's PCI vendor. It also has the `aigpu=` test hook; the
`nvidia-run` scenario of `../common/test_matrix.sh` checks the unpacking with a stand-in package (the real
layout, dummy files). The EFI system partition of a stick image is sized to the EFI file.

Measured on 2026-11-28 (mini PC, QEMU, no GPU):
- rootfs 139 MB zstd (445 MB unpacked);
- built in 11 min with 2 jobs, reusing the AMD build's download cache;
- `./aiboot test all` 15 of 15. With `aigpu=nvidia` the module refuses with "No such device" after
  loading (`insmod=nodev`), so the build works on this kernel. The server then falls back to the CPU;
- boots with 1.5 GB of RAM (1 GB fails); the unified RAM-boot image needs 4 GB.

These numbers are from before Intel was added and NVIDIA's user space was moved to the stick. Not verified yet
for this form: the build, its size and RAM, ANV and the unpacked NVIDIA files on real GPUs.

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
- The `gpu vendor=amd` and `driver ok=1` lines, the 5 s wait for the render
  node, and the `ggml_vulkan` lines: only seen with QEMU's VGA (no GPU).
- Whether to keep the serial console's password-less `root` login (Buildroot's default getty on ttyS0) is
  still open; on a machine with a serial port it is the same question as the screen shell.
- DHCP on real hardware: QEMU's user network only. On a machine without a
  DHCP answer, S40network may delay the boot before `S99llama` runs.
