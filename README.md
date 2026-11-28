# aiboot

**English** · [한국어](README.ko.md)

Turn a PC on and get one thing: a local LLM server answering on an
OpenAI-compatible API. aiboot is a set of build scripts for small boot images
(a Linux kernel, the GPU driver, one inference server, nothing else) plus the
measurements behind them.

Status: **research, private, not yet booted on real hardware.** Everything
below was measured in virtual machines or on a normal desktop OS. Read
"Not verified yet" before quoting any number.

## Quick start

On an x86-64 Linux host with KVM (Ubuntu 26.04 and WSL2 were used):

```sh
./aiboot doctor                       # what is missing on this host
./aiboot build amd                    # or nvidia, unified (downloads Buildroot / Ubuntu parts, builds)
./aiboot test amd                     # boots it in QEMU through every scenario, prints a table
./aiboot usb amd stick.img model.gguf # a UEFI stick image FILE with the model on its own partition
./aiboot boot-usb stick.img           # boots that file as a USB stick under OVMF and checks it
```

`./aiboot usb` only writes a file. Copying it to a stick erases the stick and is done by hand. The stick's FAT
partition holds `aiboot.txt`, a settings file (`aicollect=1`, `aictx=`, `aikey=` ...) that can be edited on
any OS.

## What exists today (2026-11-28)

| Image | For | Size without model | QEMU start to `/health` (no GPU) | Minimum RAM |
|---|---|---|---|---|
| `amd` (Buildroot, in-kernel amdgpu, Mesa RADV, llama.cpp b8117 Vulkan) | AMD Radeon | 18 MB kernel + 22.5 MB rootfs, or one 64 MB EFI file | 2.1–3.4 s; 15.1 s as a USB stick under UEFI with a 4B model | 768 MB |
| `nvidia` (Ubuntu kernel, NVIDIA open modules, Vulkan llama.cpp 0fb8f15; OpenCuda optional) | NVIDIA | about 160 MB zstd + packed model | 4.0–6.4 s; 27.6 s as a stick with a 4B model | 3 GB |
| `unified` (picks NVIDIA / AMD / Intel / CPU from the PCI vendor ID) | any x86-64 PC | about 260 MB zstd + packed model | 4.2–13.7 s; 19.4 s as a stick | 4 GB |

All three follow [docs/contract.md](docs/contract.md):
- the same API on port 8080, model id = file name;
- `[aiboot]` stage lines on the console and the server log kept;
- DHCP on any wired port;
- the model on a partition holding a `.gguf` (USB / NVMe waited for);
- the API key from a file;
- `aicollect=1` for evidence without a shell.

Scenario results (unified 16/16, NVIDIA 15/15, AMD 13/13): [images/common/README.md](images/common/README.md).

On macOS there is no boot image; the same API is served by `llama-server` (Metal) started as a launchd user
agent (`hosts/macos`).

Measurements and their conditions: [docs/results/2026-11-28.md](docs/results/2026-11-28.md).

## Not verified yet

- No image has been booted from USB on a physical machine. "As a USB stick" above means QEMU with OVMF.
- No image has run inference on a GPU: QEMU had no GPU, so the server fell back to the CPU in every boot test
  (lavapipe, Mesa's software Vulkan, showed the Vulkan path end to end).
- The NVIDIA Vulkan driver was measured on Windows only, never on Linux.
- Real NICs and sticks: only QEMU's e1000e, igb, virtio, xhci + usb-storage and NVMe models.
- Secure Boot: the images are unsigned and need it turned off.
- Redistribution terms of the NVIDIA driver, firmware and of each model have not been reviewed. This repository
  ships none of them.
## Layout

| Path | Content |
|---|---|
| `images/amd-buildroot/` | Buildroot external tree and build/boot scripts for the AMD image |
| `aiboot` | the entry point: doctor, build, test, usb, boot-usb |
| `images/common/` | the shared init, hardware parts, QEMU scenario matrix, USB image and boot scripts ([README](images/common/README.md)) |
| `images/nvidia/` | NVIDIA image: driver fetch, Vulkan (default) or OpenCuda llama-server, initramfs |
| `images/unified/` | image that selects the GPU path at boot: AMD / Intel parts, Vulkan llama-server, initramfs |
| `hosts/macos/` | install / status / uninstall of the launchd agent, timing script |
| `tools/` | `smoke.py`: one check for every target; `collect.sh`: evidence of one boot |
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
