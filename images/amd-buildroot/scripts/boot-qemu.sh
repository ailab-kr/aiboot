#!/bin/bash
# Boot the image in QEMU/KVM three times and time QEMU start -> GET /health == ok.
#   boot-qemu.sh split   bzImage + rootfs.cpio.zst, model on a virtio disk
#   boot-qemu.sh inram   bzImage + model-cpio.zst, no disk
#   boot-qemu.sh efi     OVMF firmware + efi-disk.img (needs `build.sh --efi`)
# After the first run it asks one question and prints the server's own timings.
# QEMU has no GPU here, so llama-server runs on the CPU.
set -u
. "$(dirname "$0")/common.sh"
I=$BR_OUT/images; D=$AIBOOT_WORK/disks; L=$AIBOOT_WORK/logs; mkdir -p "$L"
MODE=${1:-split}; PORT=${PORT:-18081}; SMP=${SMP:-8}
case $MODE in
  split) ARGS=(-m 3G -kernel "$I/bzImage" -initrd "$I/rootfs.cpio.zst" -append "console=ttyS0 quiet"
               -drive "file=$D/model.img,if=virtio,format=raw,readonly=on") ;;
  inram) ARGS=(-m 4G -kernel "$I/bzImage" -initrd "$D/model-cpio.zst" -append "console=ttyS0 quiet") ;;
  efi)   OV=$(ls /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/ovmf/OVMF.fd 2>/dev/null | head -1)
         cp /usr/share/OVMF/OVMF_VARS_4M.fd "$D/vars.fd"
         ARGS=(-m 3G -machine q35 -drive "if=pflash,format=raw,readonly=on,file=$OV"
               -drive "if=pflash,format=raw,file=$D/vars.fd"
               -drive "file=$D/efi-disk.img,if=virtio,format=raw,readonly=on") ;;
  *) echo "usage: $0 split|inram|efi" >&2; exit 1 ;;
esac
for R in 1 2 3; do
  t0=$(date +%s.%N)
  qemu-system-x86_64 -enable-kvm -cpu host -smp "$SMP" "${ARGS[@]}" \
    -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:$PORT-:8080" -device virtio-net-pci,netdev=n0 \
    -nographic -no-reboot > "$L/boot-$MODE-$R.log" 2>&1 &
  QP=$!
  ok=0
  for _ in $(seq 1 1500); do
    curl -s -m 1 "http://127.0.0.1:$PORT/health" 2>/dev/null | grep -q ok && { ok=1; break; }
    sleep 0.2
  done
  echo "$MODE run $R: QEMU start -> /health ok=$ok in $(echo "$(date +%s.%N) - $t0" | bc) s"
  if [ "$R" = 1 ] && [ "$ok" = 1 ]; then
    curl -s -m 120 "http://127.0.0.1:$PORT/v1/chat/completions" -H 'Content-Type: application/json' \
      -d '{"messages":[{"role":"user","content":"What is the capital of France? /no_think"}],"max_tokens":64,"temperature":0}' \
      | python3 -c 'import json,sys; d=json.load(sys.stdin); print("answer:", d["choices"][0]["message"]["content"].strip()[:200]); print("timings:", {k: round(v, 1) for k, v in d.get("timings", {}).items() if "per_second" in k})'
  fi
  kill $QP 2>/dev/null; wait $QP 2>/dev/null
done
grep -a '\[aiboot\]' "$L/boot-$MODE-1.log" | head -3
