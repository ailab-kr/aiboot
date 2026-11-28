#!/bin/bash
# Boot an image in QEMU/KVM (no GPU) and time QEMU start -> llama-server /health, then one chat completion.
# usage: boot_qemu.sh <initrd.zst> [mem=4G] [smp=4] [extra kernel args]
# Needs: qemu-system-x86_64 with KVM (also works under WSL2 nested virtualisation), curl, bc, python3.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/versions.sh"
INITRD=$1; MEM=${2:-4G}; SMP=${3:-4}; EXTRA=${4:-}; PORT=${PORT:-18080}; LOG=$WORK/console_$(basename "$INITRD" .zst)_${MEM}_${SMP}.txt
T0=$(date +%s.%N)
qemu-system-x86_64 -enable-kvm -cpu host -m "$MEM" -smp "$SMP" -kernel "$WORK/vmlinuz" -initrd "$INITRD" \
  -append "console=ttyS0 quiet rdinit=/init $EXTRA" -nographic -no-reboot \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:$PORT-:8080 -device virtio-net-pci,netdev=n0 > "$LOG" 2>&1 &
QP=$!; ok=""
for _ in $(seq 1 900); do sleep 0.2; kill -0 $QP 2>/dev/null || break
  curl -s -m 1 127.0.0.1:$PORT/health | grep -q ok && { ok=1; break; }; done
T1=$(date +%s.%N)
if [ -n "$ok" ]; then
  echo "health after $(echo "$T1-$T0" | bc) s (mem $MEM, smp $SMP)"
  curl -s -m 300 127.0.0.1:$PORT/v1/chat/completions -H 'Content-Type: application/json' \
    -d '{"messages":[{"role":"user","content":"Say hello in one short sentence."}],"max_tokens":32,"temperature":0,"chat_template_kwargs":{"enable_thinking":false}}' \
    | python3 -c "import json,sys; r=json.load(sys.stdin); print('reply:', r['choices'][0]['message']['content']); print('gen tok/s:', round(r['timings']['predicted_per_second'], 1))"
else
  echo "no /health within 180 s (mem $MEM, smp $SMP); console: $LOG"
fi
grep -aE '^\[init\]' "$LOG" | head -6
kill $QP 2>/dev/null; sleep 1; kill -9 $QP 2>/dev/null || true
