# aiboot

**Turn a PC on, get a local LLM server.**

**English** · [한국어](README.ko.md) · [Project page](https://ailab-kr.github.io/aiboot/)

[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
![Status: research](https://img.shields.io/badge/status-research-orange.svg)
![Targets: AMD · NVIDIA · Intel · CPU](https://img.shields.io/badge/targets-AMD%20%C2%B7%20NVIDIA%20%C2%B7%20Intel%20%C2%B7%20CPU-informational.svg)

aiboot builds small boot images that turn an ordinary x86-64 PC into a dedicated, local LLM appliance. Plug in
a USB stick and power on. A few seconds later the machine answers on an
**OpenAI-compatible HTTP API** (`llama-server` from [llama.cpp](https://github.com/ggml-org/llama.cpp)) on port
8080. The image holds a Linux kernel, the GPU driver and one inference server, and nothing else: no desktop, no
package manager, no installation on the PC's own disk.

```
  power on ──▶ UEFI ──▶ kernel + initramfs ──▶ GPU driver ──▶ network (DHCP) ──▶ model ──▶ llama-server :8080
                  (from the USB stick)        (amdgpu / nvidia / i915·xe)            (from the stick)
```

> **Status: research.** All images are built, booted and tested in virtual machines (QEMU/KVM, including
> booting a stick image through UEFI firmware), and the GPU speeds were measured on ordinary desktop OSes. **No
> image has been booted on physical hardware yet, and no image has yet run inference on a GPU.** See
> [Not verified yet](#not-verified-yet) before relying on any of it.

---

## Contents

- [Why](#why)
- [Features](#features)
- [Images](#images)
- [Quick start](#quick-start)
- [Using the server](#using-the-server)
- [Configuration](#configuration)
- [Reading the boot log](#reading-the-boot-log)
- [Testing without hardware](#testing-without-hardware)
- [Measurements](#measurements)
- [Security](#security)
- [Not verified yet](#not-verified-yet)
- [Repository layout](#repository-layout)
- [Roadmap](#roadmap)
- [Contributing](#contributing)
- [Licence and third-party software](#licence-and-third-party-software)

## Why

Running a local model today usually means installing an operating system, a GPU driver, a runtime and a
server, and keeping them working. aiboot takes the opposite approach and treats the model server as an
appliance:

- **Nothing to install.** The PC's own disk is never written. Remove the stick and the PC is what it was.
- **The data stays in the room.** Prompts and answers never leave the machine.
- **The same state at every boot.** The system runs from RAM and is rebuilt from the image at every boot.
  Updating means replacing the image.
- **One client configuration.** Every target speaks the same API on the same port, with the same model naming
  ([docs/contract.md](docs/contract.md)).

## Features

- **Four images from one tree.**
  - Small Buildroot images: AMD alone, or AMD + NVIDIA.
  - Ubuntu-kernel RAM-boot images: NVIDIA, or a unified one that picks NVIDIA / AMD / Intel / CPU at boot from
    the PCI vendor ID.
- **One engine for every vendor.** The images use llama.cpp's Vulkan back end, on RADV (AMD), ANV (Intel) or
  NVIDIA's Vulkan driver. On an RTX 5070 Ti, llama.cpp's Vulkan back end ran at the speed of its CUDA back end
  (measured under Windows).
- **Built for real PCs.**
  - Wired NIC drivers (Realtek r8169 / r8152, Intel igc / e1000e / igb) and the Realtek firmware.
  - The image waits for a link, then asks for an address by DHCP on any wired port.
  - It loads the model from a USB stick or NVMe partition. Disks without a model (such as the PC's Windows
    disk) are left alone.
- **Evidence by design.** Every boot stage prints an `[aiboot] … key=value` line on the console, and the server
  log is kept. With `aicollect=1` a full diagnostic report is printed, so a photo of the screen is enough to tell
  whether the GPU was really used.
- **A settings file you can edit anywhere.** `aiboot.txt` sits on the stick's FAT partition: open it in Notepad
  to set an API key, the context size or diagnostics.
- **API keys from a file.** A key is never printed on the console and never appears in the server's process
  arguments.
- **One command.** `./aiboot` checks the host, builds, tests every scenario in QEMU, and packs a stick image
  file. It never writes to a device.
- **Reproducible.** From a clean checkout and an empty work directory, `./aiboot` rebuilt and re-tested
  everything in 54 minutes on a 16-thread, 6 GB build VM.

## Images

| Target | Base | GPU path | Image size (without model) | QEMU start → `/health` | Minimum RAM |
|---|---|---|---|---|---|
| `amd` | Buildroot 2026.08.2, Linux 7.1.13 | amdgpu (built in) + Mesa RADV | 18 MB kernel + 22.5 MB rootfs, or one 64 MB EFI file | 2.1–3.4 s | **768 MB** |
| `all` | same as `amd` | + Intel (i915/xe + Mesa ANV) + NVIDIA open modules 615.71.09 **built for this kernel**; NVIDIA's Vulkan ICD is read from NVIDIA's driver package on the stick | 18 MB kernel + 139 MB rootfs (before Intel was added) | 2.1–8.7 s | **1.5 GB** |
| `nvidia` | Ubuntu 26.04 kernel 7.0 (signed), RAM boot | NVIDIA open modules + Vulkan ICD (OpenCuda engine optional) | ≈160 MB zstd + packed model | 4.0–6.4 s | 3 GB |
| `unified` | Ubuntu 26.04 kernel 7.0, RAM boot | NVIDIA, AMD (RADV) or Intel (ANV), chosen at boot; CPU fallback | ≈260 MB zstd + packed model | 4.2–13.7 s | 4 GB |

The RAM figures were measured with Qwen3-0.6B Q8_0. The Buildroot images read the model from a partition; the
RAM-boot images pack it into the initramfs unless a partition provides one.

- **macOS:** Apple-silicon Macs are not booted. Instead, [`hosts/macos`](hosts/macos/README.md) runs the same
  API with `llama-server` (Metal) as a launchd user agent.
- **Which image for which PC?**
  - AMD Radeon (including APUs such as the Radeon 780M): `amd`.
  - AMD, Intel or NVIDIA, or a PC whose GPU is not known in advance: `all` (for NVIDIA, copy NVIDIA's driver
    package onto the stick; see [the Buildroot README](images/amd-buildroot/README.md)).
  - The same with NVIDIA's files inside the image, for private use: `unified`, or `AIBOOT_NV_BAKE=1` with `all`.

## Quick start

### 1. Build host

You need an x86-64 Linux host with KVM. Ubuntu 26.04 and WSL2 on Windows 11 were used.

```sh
sudo apt install build-essential git curl wget rsync bc unzip file cpio perl python3 flex bison \
  libelf-dev libssl-dev libncurses-dev cmake zstd libvulkan-dev glslc spirv-headers \
  qemu-system-x86 ovmf gdisk mtools dosfstools e2fsprogs grub-efi-amd64-bin
git clone https://github.com/ailab-kr/aiboot && cd aiboot
./aiboot doctor        # lists anything missing: tools, KVM, RAM, free disk space, WSL specifics
```

- **Disk:** about 17 GB for the Buildroot work directory and 8 GB for the RAM-boot images.
- **Memory:** the build caps its parallel jobs at one per 1.5 GB of RAM. `AIBOOT_JOBS` overrides the cap.
- **WSL2:** the virtual disk grows on the Windows drive and does not shrink by itself. Check that drive's free
  space, not `df` inside WSL.

### 2. Build and test

```sh
./aiboot build amd     # or: all, nvidia, unified   (first Buildroot build: ~35 min)
./aiboot test  amd     # boots the image in QEMU through every scenario and prints a table
```

### 3. Make a stick image and check it

```sh
./aiboot usb amd aiboot-amd.img Qwen3-4B-Q4_K_M.gguf   # a FILE: GPT, FAT32 ESP + ext4 model partition
./aiboot boot-usb aiboot-amd.img                        # UEFI firmware (OVMF) boots the file as a USB stick
```

`./aiboot usb` only ever writes a file, and it refuses device paths. `./aiboot usb amd|all OUT.img none` makes the
published form: no model, and a FAT32 `AIBOOT` partition that the user copies a model onto from any OS.
`./aiboot legal amd|all` makes the source bundle to publish with such an image (Buildroot's legal-info, plus the
sources of the external toolchain's glibc and GCC runtime, Buildroot itself and the aiboot commit).

### 4. Write it to a stick and boot

1. **Write the file to a stick.** This erases the stick. Use a tool such as Rufus, balenaEtcher or `dd`, and
   check the target device twice.
2. **Turn Secure Boot off.** The boot loader and the EFI file are not signed.
3. **Plug in a network cable.** Only wired networking is supported.
4. **Boot from the stick once**, with the firmware's boot menu. Do not change the boot order: the next boot goes
   back to the installed OS.
5. **Watch the screen** for the `[aiboot]` lines (see [Reading the boot log](#reading-the-boot-log)), then
   connect to the address printed on the `net` line.

The first-boot procedure, including what to photograph, is in
[docs/hardware-boot-checklist.ko.md](docs/hardware-boot-checklist.ko.md) (Korean).

**Model choice:** Qwen3-4B Q4_K_M is the smallest model that answered the Korean test questions correctly.
Qwen3-0.6B is used for the tests only.

## Using the server

Any OpenAI-compatible client works. The model id is the model's file name without `.gguf`.

```sh
curl http://<pc-address>:8080/v1/chat/completions -H 'Content-Type: application/json' -d '{
  "model": "Qwen3-4B-Q4_K_M",
  "messages": [{"role": "user", "content": "What is the capital of Korea?"}]
}'
```

```python
from openai import OpenAI
client = OpenAI(base_url="http://<pc-address>:8080/v1", api_key="<key, or anything if none is set>")
print(client.chat.completions.create(model="Qwen3-4B-Q4_K_M",
      messages=[{"role": "user", "content": "Hello"}]).choices[0].message.content)
```

[`tools/smoke.py`](tools/smoke.py) checks any target in one command: it reports `/health`, the model list, one
chat, the context size and the speed.

```sh
python3 tools/smoke.py --url http://<pc-address>:8080 --wait 120 --ko --json
```

## Configuration

Settings are words of the form `name=value`. They come from the kernel command line, or from **`aiboot.txt`** on
the stick's FAT partition, which can be edited on Windows, macOS or Linux. When both set the same word, the
kernel argument wins. The AMD EFI file receives no kernel arguments, so `aiboot.txt` is the way to configure it.

| Setting | Effect |
|---|---|
| `aikey=<key>` | require this API key. A file named `aikey` next to the model takes precedence. |
| `aictx=<tokens>` | context size (default 4096) |
| `aiforce=cpu` | run on the CPU even when a GPU is present |
| `aiforce=lvp` | use Mesa's software Vulkan driver (`unified` only, for testing) |
| `aiengine=opencuda` | on NVIDIA, use the [OpenCuda](https://github.com/ailab-kr/opencuda) build of the server, if the image has one |
| `aicollect=1` | once the server is up, print a diagnostic report on the console |
| `aishell=1` | open a root shell on the screen, for diagnosis. **Whoever is at the screen becomes root.** |
| `aigpu=nvidia\|amd\|intel\|none` | take a vendor's path whatever the PCI bus shows (a test hook) |

**Model.** The first `*.gguf` file found is used.
- A partition holding a `.gguf` wins over a model packed into the image.
- USB sticks are waited for, up to 15 s, while they are still being detected.

## Reading the boot log

Each stage prints one line on the screen and the serial port:

```
[aiboot] 1.15s userspace
[aiboot] 1.15s gpu vendor=amd id=1002:15bf
[aiboot] 1.16s driver ok=1 loaded=none render=renderD128 builtin=amdgpu
[aiboot] 1.29s net ip=192.168.0.23 dhcp=ok if=eth0 ifaces=eth0,eth1 link=eth0
[aiboot] 2.43s settings file=aiboot.txt dev=/dev/sda1 words=1
[aiboot] 2.43s model file=Qwen3-4B-Q4_K_M.gguf from=disk dev=/dev/sda2
[aiboot] 2.64s server engine=vulkan port=8080 auth=file pid=266 log=/var/log/llama-server.log
[aiboot] 11.7s llama ... using device Vulkan0 (<GPU name>) ...
[aiboot] 11.7s llama ... offloaded 37/37 layers to GPU
[aiboot] 11.7s ready ok=1 after=9s
```

This example is illustrative: the device ID, the GPU name and the layer count depend on the PC and the model.

In the Buildroot images (`amd`, `all`):
- the `userspace` line names the aiboot version the image was built from (`version=`);
- once the server answers, a box gives the address to connect to, the model and whether an API key is required;
- a `hint` line says what to do when something is missing: no `.gguf` on the stick, no cable or no DHCP answer,
  NVIDIA's driver package missing or of another version, a GPU that is present but not used;
- if `llama-server` exits, it is started once more (`server exited ... restart=1`); a second exit is reported
  and left alone, because a crash that repeats would repeat forever.

Count a run as **"runs on the GPU"** only when all three of these hold:
1. the `using device Vulkan0` line names the real GPU, not `llvmpipe`;
2. `offloaded N/N layers` shows the same number on both sides;
3. generation is clearly faster than the same PC's CPU figure.

## Testing without hardware

`./aiboot test <target>` runs [`images/common/test_matrix.sh`](images/common/README.md). It boots the image in
QEMU/KVM once per scenario and checks two things: that `smoke.py` gives the expected result, and that the
expected `[aiboot]` lines are on the console. In every scenario that sets a key, it also checks that the key
appears nowhere on the console.

| Scenario | What it exercises |
|---|---|
| `none`, `vga` | no display device / an unknown vendor: CPU fallback |
| `amd-ati` | QEMU's `ati-vga` carries AMD's real PCI vendor ID: AMD detection and driver load |
| `intel`, `nvidia` | the Intel and NVIDIA paths through the `aigpu=` hook (`nvidia.ko` loads, finds no GPU, refuses with ENODEV) |
| `lavapipe` | the whole Vulkan path on a software GPU: `offloaded 29/29 layers to GPU` |
| `cpu-ctx`, `key`, `nokey`, `collect` | CPU mode, context size, API key accepted / refused, diagnostic report |
| `usb-disk`, `nvme-disk`, `foreign-disk` | the model on a USB stick or an NVMe disk; a disk without a model is ignored |
| `nic-e1000e`, `nic-igb` | real Intel NIC drivers, waiting for the link, DHCP |
| `settings-file` | `aiboot.txt` on a FAT partition |

Latest results (2026-11-28):

| Target | Scenarios as expected |
|---|---|
| `amd` | 15 / 15 |
| `all` | 15 / 15 |
| `nvidia` | 15 / 15 |
| `unified` | 16 / 16 |

Scenarios an image cannot run (for example `lavapipe` without Mesa's software driver) are reported as skipped.

## Measurements

These are selected figures; the conditions for each are in [docs/results/](docs/results/2026-11-28.md).

| Hardware | Engine | Model | Generation |
|---|---|---|---|
| Radeon 780M (Ryzen 7 H 255), Windows | llama.cpp Vulkan | Qwen3-4B Q4_K_M | 29.0 tok/s (CPU: 21.8) |
| Radeon 780M, Windows | llama.cpp Vulkan | Qwen3-8B Q4_K_M | 16.6 tok/s (CPU: 11.6) |
| RTX 5070 Ti, Windows | llama.cpp Vulkan | Qwen3-4B Q4_K_M | ≈179 tok/s |
| Apple M3, macOS | llama.cpp Metal | Qwen3-0.6B Q8_0 | 111.0 tok/s |

Boot times, measured in QEMU/KVM without a GPU:

- **Stick image booted through UEFI firmware (OVMF) as a USB device, with Qwen3-4B on its partition:**
  - `amd`: 15.1–20.6 s to `/health`.
  - `nvidia`: 27.6–37.3 s.
  - A real stick's read speed was not measured.
- **Kernel and initramfs loaded directly by QEMU:** 2.1 s for the `amd` image.

## Security

aiboot is meant for a trusted network. Read this before you boot it anywhere else.

- **Network.** The server listens on all interfaces. Without a key, anyone on the network can use it. Outside a
  lab, set a key (an `aikey` file on the model partition, or `aikey=` in `aiboot.txt`).
- **Keys.**
  - Keys are never printed: `collect.sh` shows `aikey=<hidden>`.
  - A key given on the kernel command line goes to a 0600 file in RAM and is passed with `--api-key-file`, so it
    is not in the server's process arguments.
  - Anyone holding the stick can read a key stored on it.
- **Shells.**
  - There is no shell on the screen unless `aishell=1` is set.
  - The Buildroot images keep Buildroot's password-less root login on the **serial** console. This is still an
    open item.
- **Signing.** The images are unsigned and need Secure Boot turned off.
- **Software.** No vendor driver, firmware or model is stored in this repository; the build scripts download them.

## Not verified yet

- Booting from a USB stick on a physical machine.
- Inference on a real GPU (AMD, NVIDIA or Intel). In QEMU every server fell back to the CPU; only Mesa's
  software Vulkan driver exercised the Vulkan path.
- The NVIDIA Vulkan driver on Linux. It was measured only under Windows, and the set of NVIDIA user-space files
  was read from the packages, not observed at run time.
- Real NICs and USB sticks. Only QEMU's virtio, e1000e, igb, xhci + usb-storage and NVMe models were used.
- Intel graphics in the Buildroot images. Buildroot's Intel Vulkan driver (ANV) needs a host LLVM build; Intel
  is covered only by `unified`.
- The redistribution terms of the NVIDIA user space, the firmware and each model. Do not publish built images.

## Repository layout

| Path | Content |
|---|---|
| [`aiboot`](aiboot) | entry point: `doctor`, `build`, `test`, `usb`, `boot-usb` |
| [`images/amd-buildroot/`](images/amd-buildroot/README.md) | Buildroot external tree (`amd` and `all`), NVIDIA open-module package, build and disk scripts |
| [`images/common/`](images/common/README.md) | shared init, hardware parts, QEMU scenario matrix, USB image and boot scripts |
| [`images/nvidia/`](images/nvidia/README.md) | NVIDIA RAM-boot image: driver fetch, Vulkan or OpenCuda server |
| [`images/unified/`](images/unified/README.md) | unified RAM-boot image: AMD and Intel parts, Vulkan server |
| [`hosts/macos/`](hosts/macos/README.md) | the same API on macOS as a launchd user agent |
| [`tools/`](tools) | `smoke.py`: one check for every target; `collect.sh`: the evidence of one boot |
| [`docs/contract.md`](docs/contract.md) | what every target provides: API, port, boot log, settings |
| [`docs/results/`](docs/results/) | dated measurements and their conditions |
| [`docs/hardware-boot-checklist.ko.md`](docs/hardware-boot-checklist.ko.md) | first boot on a machine, step by step (Korean) |
| [`site/`](site/index.html) | the project page (Korean), published to GitHub Pages by `.github/workflows/pages.yml` |
| [`experiments/llm-asm/`](experiments/llm-asm/README.md) | notes on booting an LLM with no operating system at all |

## Roadmap

1. **First boots on physical hardware.** Radeon 780M first, then an RTX 5070 Ti. The proof required is the
   device line, full offload, and a speed above the CPU's.
2. **Intel in the Buildroot image** (Mesa ANV), so that one small image covers all three vendors.
3. **Decide the shape of the final image.** Buildroot with the NVIDIA parts (`all`) looks smaller and lighter on
   memory than the Ubuntu-kernel RAM-boot images.
4. **Practical operation.** Model updates, several users at once (`-np`, context size versus memory), and image
   updates with rollback.
5. **Secure Boot** through a signed boot chain.
6. **Review the redistribution terms**, so that ready-made images can be published.

## Contributing

Issues and pull requests are welcome. The project keeps a few rules:

- **Measure, then write.** Every number needs its conditions. What was not checked goes under "Not verified yet".
- **No binaries in the repository.** That covers model weights, vendor drivers, firmware and built images;
  scripts fetch them.
- **No machine paths, account names or customer names** in committed files.
- **Run the scenario matrix** for the images your change touches (`./aiboot test <target>`), and include the
  table in the pull request.
- **Write code and comments in English.**

## Licence and third-party software

aiboot's own scripts and documents are licensed under the [Apache License 2.0](LICENSE) (see also
[NOTICE](NOTICE)). The images it builds combine software under other licences, downloaded at build time:

- Linux and Buildroot (GPL-2.0)
- Mesa (MIT)
- llama.cpp (MIT)
- NVIDIA open GPU kernel modules (MIT / GPL-2.0)
- BusyBox (GPL-2.0)
- NVIDIA's proprietary user-space driver and firmware
- the model you choose, under its own licence

Check those terms before you distribute a built image.

**Related projects:**
- [llama.cpp](https://github.com/ggml-org/llama.cpp): the inference server.
- [Buildroot](https://buildroot.org): the small images.
- [OpenCuda](https://github.com/ailab-kr/opencuda): the optional NVIDIA engine.
- [llm.asm](https://github.com/alesha-pro/llm.asm): the bare-metal experiment that started this project.
