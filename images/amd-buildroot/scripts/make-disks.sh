#!/bin/bash
# Make the disk images used by boot-qemu.sh:
#   model.img        raw ext4 holding the model (for the "split" boot)
#   model-cpio.zst   rootfs.cpio.zst with the model appended as an uncompressed cpio ("inram")
#   efi-disk.img     GPT: p1 ESP with EFI/BOOT/BOOTX64.EFI, p2 ext4 with the model ("efi";
#                    needs a bzImage from `build.sh --efi`)
#   stick.img        GPT: p1 ESP with EFI/BOOT/BOOTX64.EFI (sized to it), p2 an empty FAT32 partition labelled AIBOOT
#                    with aiboot.txt and README.txt, no model ("stick", for publishing: the user copies a .gguf
#                    onto p2 from any OS; AIBOOT_STICK_MB sets the image size, default 3700 for 4 GB sticks)
# Needs: e2fsprogs (mkfs.ext4 -d), cpio, gdisk, mtools, dosfstools.
set -eu
. "$(dirname "$0")/common.sh"
I=$BR_OUT/images; D=$AIBOOT_WORK/disks$SFX; mkdir -p "$D"; cd "$D"
# scratch space under $AIBOOT_WORK, not /tmp: /tmp is often a small tmpfs, too small for a large model
S=$(mktemp -d "$AIBOOT_WORK/.make-disks.XXXXXX"); trap 'rm -rf "$S"' EXIT

settings_file() {  # $1: where; the settings words read by S99llama (the EFI file takes no arguments)
  cat > "$1" <<'EOF'
# aiboot settings. Words on lines that are not comments are read at boot; kernel arguments win.
# Edit this file on any computer (this partition is FAT). Examples:
#   aicollect=1      print the evidence report on the screen once the server is up
#   aictx=8192       context size in tokens (default 4096)
#   aiforce=cpu      do not use the GPU
#   aishell=1        a root shell on the screen (whoever is at the screen becomes root)
#   aikey=<key>      require this API key (anyone holding the stick can read it)
EOF
}

# ESP size in MB: the EFI file (the kernel with the rootfs inside, ~45 MB for amd, far more for all) plus 16 MB,
# at least 64 MB
ESP_MB=64
[ -s "$I/bzImage" ] && { e=$(( $(stat -c %s "$I/bzImage") / 1048576 + 16 )); [ $e -gt $ESP_MB ] && ESP_MB=$e; }
esp_image() {  # $1: FAT label; the ESP with the EFI file
  mkfs.vfat -F 32 -n "$1" -C "$S/esp.img" $(( ESP_MB * 1024 )) >/dev/null
  mmd -i "$S/esp.img" ::/EFI ::/EFI/BOOT
  mcopy -i "$S/esp.img" "$I/bzImage" ::/EFI/BOOT/BOOTX64.EFI
}

if [ "${1:-}" = stick ]; then
  [ -s "$I/bzImage" ] || { echo "no $I/bzImage: run build.sh --efi first" >&2; exit 1; }
  rm -f stick.img; truncate -s "${AIBOOT_STICK_MB:-3700}M" stick.img
  # p2 is "Microsoft basic data" (0700) so that Windows and macOS mount it; they do not mount an ESP
  sgdisk -o -n 1:2048:+${ESP_MB}M -t 1:ef00 -c 1:ESP -n 2:0:0 -t 2:0700 -c 2:AIBOOT stick.img >/dev/null
  esp_image AIBOOTEFI
  dd if="$S/esp.img" of=stick.img bs=512 seek=2048 conv=notrunc status=none
  P=$(sgdisk -i 2 stick.img | awk '/First sector/{print $3}')
  L=$(sgdisk -i 2 stick.img | awk '/Last sector/{print $3}')
  mkfs.vfat -F 32 -n AIBOOT -C "$S/p2.img" $(( (L - P + 1) / 2 )) >/dev/null
  settings_file "$S/aiboot.txt"
  if [ "$AIBOOT_CONFIG" = all ]; then
    KIND="AMD, Intel and NVIDIA image"; NVV=$(sed -n 's/^AIBOOT_NVIDIA_OPEN_VERSION = //p' \
      "$EXT/package/aiboot-nvidia-open/aiboot-nvidia-open.mk")
  else KIND="AMD image"; NVV=; fi
  {
    echo "aiboot stick ($KIND, preview)"
    cat <<'EOF'

1. Copy ONE model file (*.gguf) onto this drive, next to this file.
   Example: Qwen3-4B-Q4_K_M.gguf from https://huggingface.co/Qwen/Qwen3-4B-GGUF
   This drive is FAT32: a single file can be at most 4 GB.
EOF
    [ -n "$NVV" ] && cat <<EOF
   NVIDIA GPUs only: also copy NVIDIA's Linux driver package, exactly this version, from nvidia.com:
     NVIDIA-Linux-x86_64-$NVV.run
     https://download.nvidia.com/XFree86/Linux-x86_64/$NVV/NVIDIA-Linux-x86_64-$NVV.run
   Do not rename it. aiboot reads it at boot; it installs nothing on the PC.
   Without it an NVIDIA PC runs on the CPU. AMD and Intel GPUs need nothing extra.
EOF
    cat <<'EOF'
2. Optional: edit aiboot.txt (API key, context size, diagnostics).
3. Turn Secure Boot off, plug in a network cable, and pick this stick once in the PC's boot menu.
4. The screen prints [aiboot] lines; the "net" line shows the address. The server answers on port 8080
   (OpenAI-compatible API). "model file=none" means no .gguf was found on this drive.

Not verified yet: booting a real PC, inference on a real GPU. See https://github.com/ailab-kr/aiboot
EOF
  } | sed 's/$/\r/' > "$S/README.txt"   # CRLF: Notepad on older Windows shows LF-only text as one line
  mcopy -i "$S/p2.img" "$S/aiboot.txt" "$S/README.txt" ::/
  dd if="$S/p2.img" of=stick.img bs=512 seek="$P" conv=notrunc status=none
  ls -l stick.img; sgdisk -p stick.img | tail -3
  exit 0
fi

[ -s "$MODEL" ] || { echo "run scripts/fetch.sh first" >&2; exit 1; }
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
  rm -f efi-disk.img; truncate -s $(( MB + ESP_MB + 16 ))M efi-disk.img
  sgdisk -o -n 1:2048:+${ESP_MB}M -t 1:ef00 -c 1:ESP -n 2:0:0 -t 2:8300 -c 2:models efi-disk.img >/dev/null
  esp_image AIBOOT
  settings_file "$S/aiboot.txt"
  mcopy -i "$S/esp.img" "$S/aiboot.txt" ::/aiboot.txt   # settings read by S99llama (the EFI file takes no arguments)
  dd if="$S/esp.img" of=efi-disk.img bs=512 seek=2048 conv=notrunc status=none
  P=$(sgdisk -i 2 efi-disk.img | awk '/First sector/{print $3}')
  L=$(sgdisk -i 2 efi-disk.img | awk '/Last sector/{print $3}')
  truncate -s $(( (L - P + 1) * 512 )) "$S/p2.img"; mkfs.ext4 -q -m 0 -N 128 -d "$S/m" "$S/p2.img"
  dd if="$S/p2.img" of=efi-disk.img bs=512 seek="$P" conv=notrunc status=none
  ls -l efi-disk.img; sgdisk -p efi-disk.img | tail -3 ;;
esac
