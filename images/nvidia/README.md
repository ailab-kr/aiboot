# NVIDIA image

To be imported from the workstation experiment.

Reported contents of v2 (741 MB zstd, about 1.02 GB unpacked, 2026-11-28):
Ubuntu kernel 7.0.0-44 (17 MB, separate), nvidia.ko + uvm (25 MB, open
modules, distribution-signed), GSP firmware (82 MB), driver user-space
libcuda + ptxjit (149 MB), llama-server built with OpenCuda (154 MB,
stripped), a 0.6B model (610 MB), busybox and glibc.

Measured in QEMU without a GPU: 2.6 s from QEMU start to `/health`
(kernel and initrd loaded directly), minimum RAM 3 GB. A CPU-only variant
(624 MB) took 1.4–1.6 s with 2 GB.

Not verified: USB boot on the physical machine, GSP load and CUDA
initialisation on a real RTX 5070 Ti, module loading with Secure Boot on.
In QEMU the module reported "No NVIDIA GPU found" and the server fell back
to the CPU.

None of the vendor files above belong in this repository; the scripts must
fetch them, and their redistribution terms are still to be reviewed.
