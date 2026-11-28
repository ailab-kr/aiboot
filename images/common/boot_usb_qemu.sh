#!/bin/bash
# Boot a USB disk image FILE the way a PC boots a stick: OVMF (UEFI) firmware, the image attached as a USB
# mass-storage device (xhci), no kernel passed by QEMU. Checks the result with tools/smoke.py; its
# health_seconds is QEMU start -> /health, firmware and boot loader included.
#   usage: boot_usb_qemu.sh <disk.img> [mem=4G] [smp=4]
# Works for make_usb.sh images (NVIDIA, unified) and for the AMD image's efi-disk.img.
# Environment: PORT (default 18090), KEY, WAIT (default 300), LOG.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/versions.sh"
IMG=$1; MEM=${2:-4G}; SMP=${3:-4}; PORT=${PORT:-18090}
LOG=${LOG:-$WORK/console_usb_$(basename "$IMG" .img).txt}
OV=$(ls /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/ovmf/OVMF.fd 2>/dev/null | head -1)
VARS=$(mktemp); cp /usr/share/OVMF/OVMF_VARS_4M.fd "$VARS"
qemu-system-x86_64 -enable-kvm -cpu host -m "$MEM" -smp "$SMP" -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file="$OV" -drive if=pflash,format=raw,file="$VARS" \
  -device qemu-xhci -drive if=none,id=stick,file="$IMG",format=raw,readonly=on -device usb-storage,drive=stick,bootindex=0 \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:$PORT-:8080 -device virtio-net-pci,netdev=n0 \
  -nographic -no-reboot > "$LOG" 2>&1 &
QP=$!
python3 -I "$HERE/../../tools/smoke.py" --url "http://127.0.0.1:$PORT" --wait "${WAIT:-300}" ${KEY:+--api-key "$KEY"} --json
rc=$?
# wait for the ready line, and for the end of a collect report when one has begun (aicollect=1 in aiboot.txt)
for _ in $(seq 1 30); do
  grep -aqE '\[aiboot\] [0-9.]+s ready' "$LOG" && { ! grep -aq 'collect begin' "$LOG" || grep -aq 'collect end' "$LOG"; } && break
  sleep 1
done
grep -a '\[aiboot\]' "$LOG" | sed 's/^.*\(\[aiboot\]\)/\1/' | head -20
kill $QP 2>/dev/null; sleep 1; kill -9 $QP 2>/dev/null; rm -f "$VARS"
exit $rc
