# Shared parts of the images

| File | What it is |
|---|---|
| `versions.sh` | pinned versions (Ubuntu kernel, NVIDIA driver, llama.cpp, OpenCuda, model) and `$WORK` |
| `fetch_base.sh` | Ubuntu kernel + modules, busybox, Realtek NIC firmware (extracted, not installed), the model, llama.cpp |
| `nvidia_parts.sh` | NVIDIA kernel modules, GSP firmware, Vulkan ICD, optional libcuda (for the NVIDIA and unified images) |
| `hw_parts.sh` | what a physical PC needs beyond the GPU: NVMe and USB-storage drivers, wired NIC drivers (r8169, r8152, igc, e1000e, igb), Realtek NIC firmware |
| `init` | PID 1 of the NVIDIA and unified images, following [`docs/contract.md`](../../docs/contract.md) |
| `boot_qemu.sh` | boot one image in QEMU/KVM and check it with [`tools/smoke.py`](../../tools/smoke.py) |
| `test_matrix.sh` | boot one image through every path QEMU can reach without a GPU and check each one |
| `make_usb.sh` | UEFI USB disk image **file**: GPT, FAT32 ESP with a standalone GRUB + kernel + initramfs, optional ext4 model partition (never writes to a device) |
| `boot_usb_qemu.sh` | boot a disk image file the way a PC boots a stick: OVMF firmware, the image as a USB mass-storage device |
| `make_iso.sh` | BIOS + UEFI ISO around a kernel and an initramfs (never writes to a device) |

The AMD Buildroot image has its own init (`../amd-buildroot/br2-external/overlay/etc/init.d/S99llama`) that
follows the same contract; `test_matrix.sh` checks it too.

## What `init` does at boot

1. mounts `/proc`, `/sys`, `/dev`, installs every busybox applet;
2. `gpu`: picks NVIDIA / AMD / Intel / other from the PCI display-class vendor ID (`aigpu=` overrides, for tests);
3. `driver`: loads that vendor's modules; `ok=1` only when a render node (or `/dev/nvidia0`) appears;
4. loads the storage and NIC modules (`hw_parts.sh`);
5. `net`: waits up to 6 s for a link, then DHCP on the ports that have one; reports `if=`, `ifaces=`, `link=`;
6. `model`: a partition holding a `.gguf` wins over a packed model; USB sticks are waited for (up to 15 s, only
   while a USB mass-storage device has no disk yet); partitions without a `.gguf` are released untouched;
7. `server`: llama-server with `--alias`, `-lv 4`, the key from `/models/aikey` or `aikey=` (as a 0600 file),
   output in `/var/log/llama-server.log`;
8. `llama` lines (device list, offload, buffer placement) and `ready ok=1` on the console once `/health` answers;
   with `aicollect=1`, the `collect.sh` report.

## A stick for a physical PC

```sh
bash make_usb.sh "$WORK/initrd_uni.zst" "$WORK/aiboot-unified.img" [model.gguf]   # file only
bash boot_usb_qemu.sh "$WORK/aiboot-unified.img" 4G 4                             # firmware -> /health
```

The ESP holds `aiboot.txt`, a commented settings file (`aicollect=1`, `aictx=`, `aiforce=`, `aishell=`, `aikey=`)
that can be edited on any OS; kernel arguments win over it.

Writing the file to a stick erases the stick and is done by hand (dd, Rufus, balenaEtcher). GRUB and the AMD
EFI file are not signed: Secure Boot must be off. For the AMD image the same layout comes from
`../amd-buildroot/scripts/make-disks.sh efi`.

## Checking an image without a GPU

```sh
bash test_matrix.sh "$WORK/initrd_uni.zst" 4G 4                       # unified or NVIDIA image
KERNEL=<bzImage> bash test_matrix.sh <rootfs.cpio.zst> 4G 4           # AMD Buildroot image (model on a disk)
```

It prints one Markdown table. A scenario is `ok` when `smoke.py` gives the expected result and every expected
`[aiboot]` line is on the console (and, with a key, the key is nowhere on it).

| Scenario | QEMU set-up | What it exercises |
|---|---|---|
| none / vga | no display device / QEMU VGA | vendor detection, CPU fallback |
| amd-ati | `ati-vga` (AMD vendor ID 1002) | AMD path: amdgpu modules load (no render node: the chip is too old for amdgpu) |
| intel, nvidia | `aigpu=` test hook | Intel and NVIDIA paths (`nvidia.ko` refuses without a GPU: `insmod=nodev`) |
| lavapipe | `aiforce=lvp` | Vulkan end to end on Mesa's software driver: `offloaded N/N layers to GPU` |
| cpu-ctx | `aiforce=cpu aictx=2048` | `-ngl 0`, context size |
| key / nokey | `aikey=`, with and without the key | API key; key never on the console (with `aicollect=1`) |
| collect | `aicollect=1` | evidence report without a shell |
| usb-disk | xhci + `usb-storage` with an ext4 model disk | USB storage driver, waiting for the stick, partition wins |
| nvme-disk | `nvme` with the same disk | NVMe driver |
| foreign-disk | an ext4 disk without a `.gguf` | other disks of the PC are ignored |
| nic-e1000e, nic-igb | Intel NIC models instead of virtio-net | NIC drivers, waiting for the link, DHCP |
| settings-file | a FAT disk with `aiboot.txt` | settings without kernel arguments (needs `nls_iso8859-1` in the Ubuntu kernel) |

Scenarios an image cannot run (no lavapipe, no `aigpu=` hook) are listed as skipped. What none of this shows:
that a real GPU, a real Realtek NIC or a real USB stick works. That needs the hardware day
([`docs/hardware-boot-checklist.ko.md`](../../docs/hardware-boot-checklist.ko.md)).

## Memory needed (QEMU, Qwen3-0.6B Q8_0, 2026-11-28)

| Image | Boots with | Fails with |
|---|---|---|
| AMD Buildroot (model on a disk) | 768 MB | 512 MB |
| NVIDIA (model packed) | 3 GB | 2 GB |
| unified (model packed) | 4 GB | 3 GB |

A RAM-boot image holds the compressed and the unpacked initramfs at once while unpacking; a model on a partition
instead of packed lowers this by about the model's size twice.