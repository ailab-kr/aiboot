#!/bin/bash
# Boot the image in QEMU/KVM three times and check it with tools/smoke.py.
#   boot-qemu.sh split   bzImage + rootfs.cpio.zst, model on a virtio disk
#   boot-qemu.sh inram   bzImage + model-cpio.zst, no disk
#   boot-qemu.sh efi     OVMF firmware + efi-disk.img (needs `build.sh --efi`)
# smoke.py starts right after QEMU, so its health_seconds is QEMU start ->
# /health. Extra kernel arguments for split/inram: APPEND="aictx=2048 ...".
# API key for smoke.py, when the image requires one: KEY=...
# QEMU has no GPU here, so llama-server runs on the CPU.
set -u
. "$(dirname "$0")/common.sh"
SMOKE=$HERE/../../tools/smoke.py
I=$BR_OUT/images; D=$AIBOOT_WORK/disks; L=$AIBOOT_WORK/logs; mkdir -p "$L"
MODE=${1:-split}; PORT=${PORT:-18081}; SMP=${SMP:-8}; RUNS=${RUNS:-3}
CMD="console=ttyS0 quiet ${APPEND:-}"
case $MODE in
  split) ARGS=(-m 3G -kernel "$I/bzImage" -initrd "$I/rootfs.cpio.zst" -append "$CMD"
               -drive "file=$D/model.img,if=virtio,format=raw,readonly=on") ;;
  inram) ARGS=(-m 4G -kernel "$I/bzImage" -initrd "$D/model-cpio.zst" -append "$CMD") ;;
  efi)   OV=$(ls /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/ovmf/OVMF.fd 2>/dev/null | head -1)
         cp /usr/share/OVMF/OVMF_VARS_4M.fd "$D/vars.fd"
         ARGS=(-m 3G -machine q35 -drive "if=pflash,format=raw,readonly=on,file=$OV"
               -drive "if=pflash,format=raw,file=$D/vars.fd"
               -drive "file=$D/efi-disk.img,if=virtio,format=raw,readonly=on") ;;
  *) echo "usage: $0 split|inram|efi" >&2; exit 1 ;;
esac
for R in $(seq 1 "$RUNS"); do
  qemu-system-x86_64 -enable-kvm -cpu host -smp "$SMP" "${ARGS[@]}" \
    -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:$PORT-:8080" -device virtio-net-pci,netdev=n0 \
    -nographic -no-reboot > "$L/boot-$MODE-$R.log" 2>&1 &
  QP=$!
  echo "$MODE run $R: $(python3 -I "$SMOKE" --url "http://127.0.0.1:$PORT" --wait 300 ${KEY:+--api-key "$KEY"} --json)"
  # let init print its "ready" line (and the collect report with aicollect=1) before QEMU is stopped
  want='\[aiboot\] [0-9.]+s ready'; case " $CMD " in *" aicollect=1 "*) want='\[aiboot\] [0-9.]+s collect end' ;; esac
  for _ in $(seq 1 30); do grep -aqE "$want" "$L/boot-$MODE-$R.log" && break; sleep 1; done
  kill $QP 2>/dev/null; wait $QP 2>/dev/null
done
grep -a '\[aiboot\]' "$L/boot-$MODE-1.log" | head -20
