# Unified image

To be imported from the workstation experiment.

Reported design of v3 (initrd 867 MB, 2026-11-28): at boot the PCI vendor ID
selects the path.

| Vendor ID | Path |
|---|---|
| 10de | NVIDIA modules + llama-server built with OpenCuda |
| 1002 | amdgpu modules and firmware + Mesa RADV + llama-server (Vulkan) |
| 8086 | xe / i915 + Mesa ANV + llama-server (Vulkan) |
| none | CPU |

Measured in QEMU: no GPU, `/health` after 2.6 s, 51.5 tok/s on the CPU.
Forcing lavapipe: 10.3 s, 7.1 tok/s (the Vulkan path appears to work; the
device log was not checked).

Not verified: any real NVIDIA, AMD or Intel GPU.
