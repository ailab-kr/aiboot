# aiboot

**English** · [한국어](README.ko.md)

Turn a PC on and get one thing: a local LLM server answering on an
OpenAI-compatible API. aiboot is a set of build scripts for small boot images
(a Linux kernel, the GPU driver, one inference server, nothing else) plus the
measurements behind them.

Status: **research, private, not yet booted on real hardware.** Everything
below was measured in virtual machines or on a normal desktop OS. Read
"Not verified yet" before quoting any number.

## What exists today (2026-11-28)

| Image | Size | Power-on to `/health` (QEMU, no GPU) | Where it was built |
|---|---|---|---|
| AMD (Buildroot, in-kernel amdgpu, Mesa RADV, llama.cpp Vulkan) | 18.3 MB kernel + 22.5 MB rootfs, model separate | 1.6–2.3 s | mini PC |
| NVIDIA (open kernel modules, driver user-space, llama.cpp built with OpenCuda) | 741 MB including a 610 MB model | 2.6 s | workstation |
| Unified (picks the GPU path from the PCI vendor ID: NVIDIA, AMD, Intel, none) | 867 MB initrd | 2.6 s | workstation |

On macOS there is no boot image; the same API is served by `llama-server`
(Metal) started as a launchd user agent (`hosts/macos`).

Measurements and their conditions: [docs/results/2026-11-28.md](docs/results/2026-11-28.md).

## Not verified yet

- No image has been booted from USB on a physical machine.
- No image has run inference on a GPU: QEMU had no GPU, so the server fell
  back to the CPU in every boot test.
- The NVIDIA and unified image scripts on `main` were changed to use Vulkan
  on NVIDIA after the timings above; the images have not been rebuilt or
  booted since. The NVIDIA Vulkan driver was measured on Windows only, never
  on Linux.
- Secure Boot: the images are unsigned and need it turned off.
- Redistribution terms of the NVIDIA driver, firmware and of each model have
  not been reviewed. This repository ships none of them.
- Boot times above start at QEMU start with the kernel and initrd loaded
  directly; firmware, boot loader and USB read time are not included. One CD
  boot through GRUB took 51 s, most of it reading the initrd.

## Layout

| Path | Content |
|---|---|
| `images/amd-buildroot/` | Buildroot external tree and build/boot scripts for the AMD image |
| `images/common/` | pinned versions, base fetch, QEMU boot and ISO scripts shared by the two images below |
| `images/nvidia/` | NVIDIA image: driver fetch, llama-server built with OpenCuda, initramfs |
| `images/unified/` | image that selects the GPU path at boot: AMD / Intel parts, Vulkan llama-server, initramfs |
| `hosts/macos/` | install / status / uninstall of the launchd agent, timing script |
| `tools/` | `smoke.py`: one check for every target; `collect.sh`: evidence of one boot (draft) |
| `docs/contract.md` | what every target provides (API, port, boot log, kernel arguments) |
| `docs/hardware-boot-checklist.ko.md` | the steps and evidence for the first boot on a machine (Korean) |
| `experiments/llm-asm/` | notes on booting an LLM with no operating system |
| `docs/results/` | dated measurements |
| `docs/HANDOVER.ko.md` | state of the project on 2026-11-28, when the AMD mini PC session took the lead (Korean) |

## Rules

- Write only what was measured, with the conditions. Put what was not checked
  under "Not verified yet".
- No model weights, vendor drivers, firmware, built images or binaries in
  the repository. Scripts fetch them.
- No machine paths, account names or customer names in committed files.

## Related

- [OpenCuda](https://github.com/ailab-kr/opencuda): builds CUDA programs
  without the vendor toolkit; used for the NVIDIA image's inference server.
- [llama.cpp](https://github.com/ggml-org/llama.cpp): the inference server.
- [llm.asm](https://github.com/alesha-pro/llm.asm): the project that started
  this experiment.

## Licence

Apache-2.0. See `LICENSE` and `NOTICE`.
