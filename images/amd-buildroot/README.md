# AMD image (Buildroot)

To be imported from the mini PC experiment.

Reported configuration (2026-11-28): Buildroot 2026.08.2, kernel 7.1.13 with
amdgpu built in, Mesa 26.1.8 RADV (no LLVM), llama.cpp b8117 with Vulkan,
13 firmware files for the Phoenix APU (2.9 MB, fetched at build time).

Measured in QEMU without a GPU, power-on to `/health`:

| Form | Time |
|---|---|
| kernel 18.3 MB + rootfs 22.5 MB (zstd) | 1.6–2.3 s |
| one file with a 0.6B model in the initramfs (662 MB) | 1.9–3.1 s |
| one EFI file (64 MB) + read-only model partition (UEFI/OVMF) | 4.4–5.4 s |

Not verified: the RADV/amdgpu path (QEMU had no GPU; inference ran on the
CPU at 71 tok/s) and boot on the physical machine.

Keep the model on its own partition: a 4B or larger model inside the
initramfs uses twice the RAM.
