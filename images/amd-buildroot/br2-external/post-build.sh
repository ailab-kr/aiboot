#!/bin/sh
# Keep only the amdgpu firmware for Phoenix (Radeon 740M/760M/780M, gfx1103)
# and drop development leftovers. $1 is the Buildroot target directory.
T="$1"
# Without a target directory the commands below would act on the build host's own /lib/firmware and /usr.
case "$T" in ""|/) echo "post-build.sh: no target directory given" >&2; exit 1 ;; esac
[ -d "$T/etc" ] || { echo "post-build.sh: '$T' is not a Buildroot target directory" >&2; exit 1; }
FW="$T/lib/firmware/amdgpu"
if [ -d "$FW" ]; then
  find "$FW" -type f ! \( -name 'gc_11_0_1*' -o -name 'psp_13_0_4*' -o -name 'dcn_3_1_4*' \
      -o -name 'sdma_6_0_1*' -o -name 'vcn_4_0_2*' \) -delete
fi
# keep rtl_nic too: the mini PC's wired ports are Realtek 2.5GbE (r8169 driver)
find "$T/lib/firmware" -mindepth 1 -maxdepth 1 ! -name amdgpu ! -name rtl_nic -exec rm -rf {} + 2>/dev/null
rm -rf "$T/usr/include" "$T/usr/share/man" "$T/usr/share/doc"
mkdir -p "$T/models"

# Evidence collector for hardware boots (docs/hardware-boot-checklist.ko.md).
install -m 0755 "$(dirname "$0")/../../../tools/collect.sh" "$T/usr/bin/collect.sh"
chmod 0755 "$T/usr/libexec/aishell" "$T/etc/init.d/S99llama"
# tty1: a root shell only with the kernel argument aishell=1 (/usr/libexec/aishell).
grep -q '^tty1::' "$T/etc/inittab" || echo 'tty1::respawn:/usr/libexec/aishell' >> "$T/etc/inittab"
