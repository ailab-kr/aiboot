#!/bin/bash
# Make the disk images used by boot-qemu.sh:
#   model.img        raw ext4 holding the model (for the "split" boot)
#   model-cpio.zst   rootfs.cpio.zst with the model appended as an uncompressed cpio ("inram")
#   efi-disk.img     GPT: p1 ESP with EFI/BOOT/BOOTX64.EFI, p2 ext4 with the model ("efi";
#                    needs a bzImage from `build.sh --efi`)
# Needs: e2fsprogs (mkfs.ext4 -d), cpio, gdisk, mtools, dosfstools.
set -eu
. "$(dirname "$0")/common.sh"
[ -s "$MODEL" ] || { echo "run scripts/fetch.sh first" >&2; exit 1; }
I=$BR_OUT/images; D=$AIBOOT_WORK/disks$SFX; mkdir -p "$D"; cd "$D"
# scratch space under $AIBOOT_WORK, not /tmp: /tmp is often a small tmpfs, too small for a large model
S=$(mktemp -d "$AIBOOT_WORK/.make-disks.XXXXXX"); trap 'rm -rf "$S"' EXIT
mkdir -p "$S/m"; ln -f "$MODEL" "$S/m/" 2>/dev/null || cp "$MODEL" "$S/m/"
# ext4 needs room for its journal and metadata: about 3 % plus 128 MB with -m 0 -N 128 (no reserved blocks,
# few inodes); the default reserve and inode tables did not fit a 2.4 GB model
MB=$(( $(stat -c %s "$MODEL") / 1048576 * 103 / 100 + 128 ))

case "${1:-all}" in all|split)
  rm -f model.img; truncate -s ${MB}M model.img; mkfs.ext4 -q -m 0 -N 128 -d "$S/m" model.img
  ls -l model.img ;;
esac

case "${1:-all}" in all|inram)
  if [ -s "$I/rootfs.cpio.zst" ]; then
    mkdir -p "$S/r/models"; ln "$S/m/"* "$S/r/models/"
    (cd "$S/r" && find . | cpio -o -H newc --quiet) > "$S/model.cpio"
    # The kernel only accepts an uncompressed cpio that starts on a 4-byte
    # boundary after a compressed one; it skips zero padding between them.
    Z=$(stat -c %s "$I/rootfs.cpio.zst")
    { cat "$I/rootfs.cpio.zst"; head -c $(( (512 - Z % 512) % 512 )) /dev/zero; cat "$S/model.cpio"; } > model-cpio.zst
    ls -l model-cpio.zst
  fi ;;
esac

case "${1:-}" in efi)
  rm -f efi-disk.img; truncate -s $(( MB + 80 ))M efi-disk.img
  sgdisk -o -n 1:2048:+64M -t 1:ef00 -c 1:ESP -n 2:0:0 -t 2:8300 -c 2:models efi-disk.img >/dev/null
  mkfs.vfat -F 32 -n AIBOOT -C "$S/esp.img" 65536 >/dev/null
  mmd -i "$S/esp.img" ::/EFI ::/EFI/BOOT
  mcopy -i "$S/esp.img" "$I/bzImage" ::/EFI/BOOT/BOOTX64.EFI
  cat > "$S/aiboot.txt" <<'EOF'
# aiboot settings. Words on lines that are not comments are read at boot; kernel arguments win.
# Edit this file on any computer (this partition is FAT). Examples:
#   aicollect=1      print the evidence report on the screen once the server is up
#   aictx=8192       context size in tokens (default 4096)
#   aiforce=cpu      do not use the GPU
#   aishell=1        a root shell on the screen (whoever is at the screen becomes root)
#   aikey=<key>      require this API key (anyone holding the stick can read it)
EOF
  mcopy -i "$S/esp.img" "$S/aiboot.txt" ::/aiboot.txt   # settings read by S99llama (the EFI file takes no arguments)
  dd if="$S/esp.img" of=efi-disk.img bs=512 seek=2048 conv=notrunc status=none
  P=$(sgdisk -i 2 efi-disk.img | awk '/First sector/{print $3}')
  L=$(sgdisk -i 2 efi-disk.img | awk '/Last sector/{print $3}')
  truncate -s $(( (L - P + 1) * 512 )) "$S/p2.img"; mkfs.ext4 -q -m 0 -N 128 -d "$S/m" "$S/p2.img"
  dd if="$S/p2.img" of=efi-disk.img bs=512 seek="$P" conv=notrunc status=none
  ls -l efi-disk.img; sgdisk -p efi-disk.img | tail -3 ;;
esac
