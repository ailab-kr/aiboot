#!/bin/bash
# Wrap a kernel + initramfs in a BIOS+UEFI hybrid ISO with grub-mkrescue (for QEMU CD boot or, later, a USB stick).
# usage: make_iso.sh <initrd.zst> <out.iso>
# Note: this GRUB EFI binary is not signed, so a physical machine needs Secure Boot off. For Secure Boot use the
# distribution's signed shim + GRUB instead (not done yet). This script never writes to a device.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/versions.sh"
I=$WORK/iso_root; rm -rf "$I"; mkdir -p "$I/boot/grub"
cp "$WORK/vmlinuz" "$I/boot/vmlinuz"; cp "$1" "$I/boot/initrd.zst"
cat > "$I/boot/grub/grub.cfg" <<'EOF'
serial --unit=0 --speed=115200
terminal_input console serial
terminal_output console serial
set timeout=1
menuentry "aiboot (llama-server, RAM boot)" {
  linux /boot/vmlinuz console=tty0 console=ttyS0 quiet rdinit=/init
  initrd /boot/initrd.zst
}
EOF
grub-mkrescue -o "$2" "$I"
ls -l "$2"
