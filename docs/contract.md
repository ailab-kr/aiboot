# The aiboot contract

What every aiboot target provides, so that one check (`tools/smoke.py`) and
one client configuration work everywhere: a boot image in QEMU, the same
image on a machine, the macOS service.

Sections 1 to 5 are the target. "Must" lines are checked by
`tools/smoke.py`. The boot log format and the kernel arguments are not all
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
  an image belongs on a trusted network only.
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
| `model` | model file chosen | `file=<name>`, `from=initramfs\|disk` |
| `server` | llama-server started | `engine=vulkan\|opencuda\|cpu`, `port=8080` |

Whether the GPU is really used is read from llama-server's own lines
("offloaded N/N layers to GPU", the device list), which `tools/collect.sh`
gathers.

## 4. Kernel arguments

| Argument | Effect |
|---|---|
| `aiforce=lvp` | use the software Vulkan driver (test hook) |
| `aiforce=cpu` | no GPU driver, CPU inference |
| `aiengine=opencuda` | on NVIDIA, the server built with OpenCuda instead of Vulkan |
| `aikey=<key>` | require this API key |
| `aictx=<tokens>` | context size (default 4096) |

## 5. Model

- One `.gguf` file. In the initramfs at `/models/`, or on a partition
  mounted read-only at `/models`; a partition wins.
- No model is part of this repository or of anything it publishes.

## 6. Where today's targets differ (2026-11-28)

| Item | AMD Buildroot | NVIDIA / unified | macOS |
|---|---|---|---|
| Port 8080 | yes | yes | chosen at install (default 8080) |
| Model id is a short name | not checked | not checked | yes (`--alias`) |
| Log prefix `[aiboot]` | yes, two stages | `[init]`, three stages | not applicable |
| DHCP | not checked | no: fixed QEMU address | not applicable |
| `aiforce=lvp` | no | yes (unified) | not applicable |
| `aiforce=cpu`, `aiengine=`, `aikey=`, `aictx=` | no | no | not applicable |
| Context size | 4096 | 2048 | chosen at install (default 8192) |
| Model location | `/models/*.gguf`, partition wins | `/model.gguf` in the initramfs | a path given at install |

"Not checked" means nobody looked, not that it fails.
