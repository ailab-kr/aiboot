#!/bin/bash
# Build a UEFI USB disk image FILE for a RAM-boot image (NVIDIA or unified): GPT, partition 1 = FAT32 ESP with a
# standalone GRUB (EFI/BOOT/BOOTX64.EFI) + the Ubuntu kernel + the initramfs, optional partition 2 = ext4 with a
# model (a partition holding a .gguf wins over the packed model, docs/contract.md section 5).
#   usage: make_usb.sh <initrd.zst> <out.img> [model.gguf] [extra kernel args]
# The result is written to a file only. Copying it to a stick (dd, Rufus, balenaEtcher) is a separate, manual step
# that erases the stick; this script never touches a device. GRUB here is not signed: Secure Boot must be off.
# Needs: grub-mkstandalone (grub-efi-amd64-bin), mtools, dosfstools, gdisk, e2fsprogs.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/versions.sh"
INITRD=$1; OUT=$2; MODEL=${3:-}; EXTRA=${4:-}
# scratch space under $WORK, not /tmp: /tmp is often a small tmpfs (3.4 GB on the mini PC's WSL), too small for a
# model plus its partition image
S=$(mktemp -d "$WORK/.make_usb.XXXXXX"); trap 'rm -rf "$S"' EXIT
cat > "$S/grub.cfg" <<EOF
search --no-floppy --label AIBOOT --set=root
set timeout=1
menuentry "aiboot (llama-server)" {
  linux /aiboot/vmlinuz console=tty0 console=ttyS0,115200 quiet rdinit=/init $EXTRA
  initrd /aiboot/initrd.zst
}
EOF
grub-mkstandalone -O x86_64-efi -o "$S/BOOTX64.EFI" \
  --modules="part_gpt fat search search_label linux normal configfile echo" "boot/grub/grub.cfg=$S/grub.cfg"
MB() { echo $(( ($(stat -c %s "$1") + 1048575) / 1048576 )); }
ESP=$(( $(MB "$WORK/vmlinuz") + $(MB "$INITRD") + $(MB "$S/BOOTX64.EFI") + 32 ))
# ext4 needs room for its journal and metadata (made with -m 0 -N 128 below): about 3 % plus 128 MB
MOD=0; [ -n "$MODEL" ] && MOD=$(( $(MB "$MODEL") * 103 / 100 + 128 ))
rm -f "$OUT"; truncate -s $(( ESP + MOD + 2 ))M "$OUT"
if [ -n "$MODEL" ]; then
  sgdisk -o -n 1:2048:+${ESP}M -t 1:ef00 -c 1:AIBOOT -n 2:0:0 -t 2:8300 -c 2:models "$OUT" >/dev/null
else
  sgdisk -o -n 1:2048:0 -t 1:ef00 -c 1:AIBOOT "$OUT" >/dev/null
fi
# partition 1: FAT32 ESP built as a separate file, then copied in place
P1S=$(sgdisk -i 1 "$OUT" | awk '/First sector/{print $3}'); P1E=$(sgdisk -i 1 "$OUT" | awk '/Last sector/{print $3}')
truncate -s $(( (P1E - P1S + 1) * 512 )) "$S/esp.img"; mkfs.vfat -F 32 -n AIBOOT "$S/esp.img" >/dev/null
mmd -i "$S/esp.img" ::/EFI ::/EFI/BOOT ::/aiboot
mcopy -i "$S/esp.img" "$S/BOOTX64.EFI" ::/EFI/BOOT/BOOTX64.EFI
mcopy -i "$S/esp.img" "$WORK/vmlinuz" ::/aiboot/vmlinuz
mcopy -i "$S/esp.img" "$INITRD" ::/aiboot/initrd.zst
cat > "$S/aiboot.txt" <<'EOF'
# aiboot settings. Words on lines that are not comments are read at boot; kernel arguments win.
# Edit this file on any computer (this partition is FAT). Examples:
#   aicollect=1      print the evidence report on the screen once the server is up
#   aictx=8192       context size in tokens (default 4096)
#   aiforce=cpu      do not use the GPU
#   aishell=1        a root shell on the screen (whoever is at the screen becomes root)
#   aikey=<key>      require this API key (anyone holding the stick can read it)
EOF
mcopy -i "$S/esp.img" "$S/aiboot.txt" ::/aiboot.txt   # settings read by init (docs/contract.md section 4)
dd if="$S/esp.img" of="$OUT" bs=1M seek=$(( P1S / 2048 )) conv=notrunc,sparse status=none 2>/dev/null ||
  dd if="$S/esp.img" of="$OUT" bs=512 seek="$P1S" conv=notrunc status=none
rm -f "$S/esp.img"
# partition 2: ext4 holding the model
if [ -n "$MODEL" ]; then
  P2S=$(sgdisk -i 2 "$OUT" | awk '/First sector/{print $3}'); P2E=$(sgdisk -i 2 "$OUT" | awk '/Last sector/{print $3}')
  mkdir "$S/m"; ln "$MODEL" "$S/m/" 2>/dev/null || cp "$MODEL" "$S/m/"
  truncate -s $(( (P2E - P2S + 1) * 512 )) "$S/p2.img"; mkfs.ext4 -q -m 0 -N 128 -L models -d "$S/m" "$S/p2.img"   # no reserved blocks, few inodes: a few files only
  dd if="$S/p2.img" of="$OUT" bs=512 seek="$P2S" conv=notrunc status=none
fi
ls -l "$OUT"; sgdisk -p "$OUT" | tail -n +10
