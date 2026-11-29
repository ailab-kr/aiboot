################################################################################
#
# aiboot-nvidia-open: NVIDIA open GPU kernel modules for the image's kernel
#
################################################################################

# Must match the NVIDIA user space copied in by post-build.sh (images/common/versions.sh: NVIDIA_VERSION).
AIBOOT_NVIDIA_OPEN_VERSION = 615.71.09
AIBOOT_NVIDIA_OPEN_SITE = $(call github,NVIDIA,open-gpu-kernel-modules,$(AIBOOT_NVIDIA_OPEN_VERSION))
AIBOOT_NVIDIA_OPEN_LICENSE = MIT, GPL-2.0
AIBOOT_NVIDIA_OPEN_LICENSE_FILES = COPYING
AIBOOT_NVIDIA_OPEN_DEPENDENCIES = linux

# The tree builds nv-kernel.o / nv-modeset-kernel.o with the target compiler, then the kbuild modules against
# the kernel that Buildroot built.
AIBOOT_NVIDIA_OPEN_MAKE_OPTS = \
	SYSSRC=$(LINUX_DIR) SYSOUT=$(LINUX_DIR) TARGET_ARCH=x86_64 \
	CC="$(TARGET_CC)" LD="$(TARGET_LD)" AR="$(TARGET_AR)" OBJCOPY="$(TARGET_OBJCOPY)" \
	CROSS_COMPILE="$(TARGET_CROSS)"

define AIBOOT_NVIDIA_OPEN_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D) modules $(AIBOOT_NVIDIA_OPEN_MAKE_OPTS)
endef

define AIBOOT_NVIDIA_OPEN_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/kernel-open/nvidia.ko $(TARGET_DIR)/lib/modules/nv/nvidia.ko
	$(INSTALL) -D -m 0644 $(@D)/kernel-open/nvidia-uvm.ko $(TARGET_DIR)/lib/modules/nv/nvidia-uvm.ko
	echo $(AIBOOT_NVIDIA_OPEN_VERSION) > $(TARGET_DIR)/lib/modules/nv/version
endef

$(eval $(generic-package))
