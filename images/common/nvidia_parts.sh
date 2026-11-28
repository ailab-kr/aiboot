# Sourced by make_initramfs.sh (nvidia and unified). Copies the NVIDIA parts for the chosen engines into root $R.
#   nvidia_kernel_parts   modules + GSP firmware (needed by every engine)
#   nvidia_vulkan_parts   Vulkan ICD and helpers (default engine)
#   nvidia_cuda_parts     libcuda + PTX JIT (OpenCuda engine only)
# The Vulkan file list was read from the extracted packages; which of them the driver really loads at run time
# on Linux has not been checked on hardware yet (see the READMEs).
NV_LIB=usr/lib/x86_64-linux-gnu
nvidia_kernel_parts() {  # $1 = modules dir inside the root
  local NVM=nv/lib/modules/$UBUNTU_KERNEL/kernel/nvidia-$NVIDIA_BRANCH-open
  mkdir -p "$R/$1" "$R/lib/firmware/nvidia/$NVIDIA_VERSION"
  cp "$NVM/nvidia.ko" "$NVM/nvidia-uvm.ko" "$R/$1/"
  cp nv/lib/firmware/nvidia/"$NVIDIA_VERSION"/{gsp_ga10x.bin,ucodes_ga10x.bin} "$R/lib/firmware/nvidia/$NVIDIA_VERSION/"
}
nvidia_vulkan_parts() {
  mkdir -p "$R/$NV_LIB" "$R/usr/share/vulkan/icd.d"
  local f
  for f in libGLX_nvidia.so.0 libnvidia-glcore.so.$NVIDIA_VERSION libnvidia-glvkspirv.so.$NVIDIA_VERSION \
           libnvidia-gpucomp.so.$NVIDIA_VERSION libnvidia-glsi.so.$NVIDIA_VERSION libnvidia-tls.so.$NVIDIA_VERSION; do
    cp -L "nv/$NV_LIB/$f" "$R/$NV_LIB/"
  done
  sed 's|"library_path": ".*"|"library_path": "/usr/lib/x86_64-linux-gnu/libGLX_nvidia.so.0"|' \
    nv/usr/share/vulkan/icd.d/nvidia_icd.json > "$R/usr/share/vulkan/icd.d/nvidia_icd.json"
}
nvidia_cuda_parts() {
  mkdir -p "$R/$NV_LIB"
  cp -L nv/$NV_LIB/{libcuda.so.1,libnvidia-ptxjitcompiler.so.1} "$R/$NV_LIB/"
}
