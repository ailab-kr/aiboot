# The aiboot contract

What every aiboot target provides, so that one check (`tools/smoke.py`) and
one client configuration work everywhere: a boot image in QEMU, the same
image on a machine, the macOS service.

Sections 1 to 5 are the target. "Must" lines are checked by
`tools/smoke.py` (the model id as a warning, a failure with `--strict`). The boot log format and the kernel arguments are not all
implemented yet: section 6 lists where today's targets differ.

## 1. API

- The server is llama.cpp's `llama-server` and speaks the OpenAI-compatible
  HTTP API.
- **Port 8080** inside an image. A host that forwards it (QEMU user
  networking) or shares the machine with other services (macOS) may use
  another port; the tools take `--url`.
- Must answer `GET /health` with 200 once the model is loaded.
- Must list one model at `GET /v1/models`. Its id is a short name (the model
  file's name without `.gguf`), never a path.
- Must answer `POST /v1/chat/completions`.

## 2. Network and access

- A boot image listens on all interfaces: it has no other way to be used.
  Anyone on the same network can then use it. Until an API key is part of
  the image (kernel argument `aikey=`, passed to `llama-server --api-key`),
  an image belongs on a trusted network only. On a machine outside the lab
  a key is the expected setting, not an extra.
- The key comes from the file `/models/aikey` when it exists, else from the
  kernel argument `aikey=` (decided 2026-11-28). The file is the way to use
  on a machine: a key given as a kernel argument stays readable in
  `/proc/cmdline` and in the server's own arguments by anyone with a shell.
- The key never appears in the boot log, and `tools/collect.sh` hides it in
  the kernel arguments and in the server's arguments it reports.
- No shell by default. Today the AMD image logs `root` in on the serial
  console without a password (Buildroot's default) and has no shell on the
  screen; the unified and NVIDIA images have none at all. Evidence of a boot
  is gathered without a shell (`aicollect=1`, section 4). A shell on the
  screen opens only with the kernel argument `aishell=1` (decided
  2026-11-28); it is a root shell for whoever stands at the console, so it
  is for diagnosis, not for a machine in use. The password-less serial login
  of the AMD image is still to be closed.
- The macOS service listens on 127.0.0.1 only.
- An image gets its address by DHCP on the first wired interface.

## 3. Boot log

One line per stage on the console, so that a photo of the screen or a serial
log is enough to see how far a boot got:

    [aiboot] <seconds since kernel start>s <stage> [key=value ...]

| Stage | Meaning | Keys |
|---|---|---|
| `userspace` | the init script started | |
| `gpu` | display devices found on the PCI bus | `vendor=nvidia\|amd\|intel\|none`, `id=<vendor:device>` |
| `driver` | kernel modules loaded | `ok=1\|0` |
| `net` | address of the wired interface | `ip=<address>`, `dhcp=ok\|fail` |
| `model` | model file chosen | `file=<name>`, `from=initramfs\|disk` |
| `server` | llama-server started | `engine=vulkan\|opencuda\|cpu`, `port=8080` |

Whether the GPU is really used is read from llama-server's own lines
("offloaded N/N layers to GPU", the device list), which `tools/collect.sh`
gathers.

## 4. Kernel arguments

| Argument | Effect |
|---|---|
| `aiforce=lvp` | use the software Vulkan driver (test hook) |
| `aiforce=cpu` | CPU inference (no layers on the GPU); a driver built into the kernel may still load |
| `aiengine=opencuda` | on NVIDIA, the server built with OpenCuda instead of Vulkan |
| `aikey=<key>` | require this API key; used only when `/models/aikey` does not exist |
| `aictx=<tokens>` | context size (default 4096) |
| `aicollect=1` | after `/health` answers (or 60 s), run `collect.sh` once and print its report on the console between `[aiboot] collect begin` and `[aiboot] collect end` |
| `aishell=1` | a root shell on the first console, for diagnosis (section 2) |
| `aigpu=nvidia\|amd\|intel\|none` | test hook (RAM-boot images): take that vendor's path whatever the PCI bus shows, so that QEMU can exercise the NVIDIA and Intel paths |

Settings file: the same words can be written in `aiboot.txt` on a FAT partition of the boot disk (the ESP of
a stick, editable on any OS). They are read after the disks are found; a kernel argument wins over the file. The
AMD image's EFI file takes no arguments, so this file is its only way to set them on a machine.

## 5. Model

- One `.gguf` file. In the initramfs at `/models/`, or on a partition
  mounted read-only at `/models`; a partition wins.
- No model is part of this repository or of anything it publishes.

## 6. Where today's targets differ (2026-11-28, after pull request 10)

| Item | AMD Buildroot | NVIDIA / unified | macOS |
|---|---|---|---|
| Port 8080 | yes | yes | chosen at install (default 8080) |
| Model id is a short name | yes (`--alias`) | yes (`--alias`) | yes (`--alias`) |
| Log prefix `[aiboot]` | yes, all six stages in `key=value`, plus `llama` and `ready` lines | yes, all six stages, plus `llama` and `ready` lines (`images/common/init`) | not applicable |
| DHCP | yes in QEMU (udhcpc on eth0; r8169 and igc drivers only), not checked on a machine | yes in QEMU (busybox udhcpc on eth0), not checked on a machine | not applicable |
| Server output kept | `/var/log/llama-server.log`; device and offload lines copied to the console | `/var/log/llama-server.log`; device and offload lines copied to the console | `~/Library/Logs/aiboot` |
| Shell | `root` without a password on the serial console; on the screen only with `aishell=1` | none; on the screen only with `aishell=1` | not applicable |
| `aiforce=lvp` | no | unified only | not applicable |
| `aiengine=opencuda` | not applicable | yes, in a build made with the OpenCuda option | not applicable |
| `aiforce=cpu`, `aikey=`, `aictx=`, `aicollect=`, `aishell=` | yes, in QEMU; key from `/models/aikey` first | yes, in QEMU; key from `/models/aikey` first | not applicable |
| `aigpu=` test hook | no | yes | not applicable |
| Tools for `collect.sh` | BusyBox with all applets | all BusyBox applets (`busybox --install` at boot) | not applicable |
| Context size | 4096 | 4096 | chosen at install (default 8192) |
| Model location | `/models/*.gguf`, partition wins | `/models/*.gguf` in the initramfs, partition wins | a path given at install |

"Not checked" means nobody looked, not that it fails.
