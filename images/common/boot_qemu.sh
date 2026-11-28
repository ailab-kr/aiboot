#!/bin/bash
# Boot a RAM-boot image in QEMU/KVM (no GPU) and check it with tools/smoke.py.
# usage: boot_qemu.sh <initrd.zst> [mem=4G] [smp=4] [extra kernel args]
# smoke.py starts right after QEMU, so its health_seconds is QEMU start -> /health.
# Environment: PORT (default 18080), KEY (API key for smoke.py), WAIT (seconds, default 180),
# QEMU_EXTRA (more QEMU arguments, e.g. "-vga none -device ati-vga"), LOG (console log path),
# NIC (QEMU network device model, default virtio-net-pci; e1000e and igb exercise real drivers),
# KERNEL (default $WORK/vmlinuz; the AMD Buildroot image passes its bzImage).
# Needs: qemu-system-x86_64 with KVM (also works under WSL2 nested virtualisation), python3.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/versions.sh"
INITRD=$1; MEM=${2:-4G}; SMP=${3:-4}; EXTRA=${4:-}; PORT=${PORT:-18080}
LOG=${LOG:-$WORK/console_$(basename "$INITRD" .zst)_${MEM}_${SMP}.txt}
# shellcheck disable=SC2086
qemu-system-x86_64 -enable-kvm -cpu host -m "$MEM" -smp "$SMP" ${QEMU_EXTRA:-} -kernel "${KERNEL:-$WORK/vmlinuz}" -initrd "$INITRD" \
  -append "console=ttyS0 quiet rdinit=/init $EXTRA" -nographic -no-reboot \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:$PORT-:8080 -device "${NIC:-virtio-net-pci}",netdev=n0 > "$LOG" 2>&1 &
QP=$!
python3 -I "$HERE/../../tools/smoke.py" --url "http://127.0.0.1:$PORT" --wait "${WAIT:-180}" \
  ${KEY:+--api-key "$KEY"} --json
rc=$?
# give init time to print its "ready" line (and the collect report with aicollect=1) before QEMU is stopped
# (aicollect=1 can also come from aiboot.txt, so wait for "collect end" whenever "collect begin" appeared)
for _ in $(seq 1 30); do
  grep -aqE '\[aiboot\] [0-9.]+s ready' "$LOG" && { ! grep -aq 'collect begin' "$LOG" || grep -aq 'collect end' "$LOG"; } && break
  sleep 1
done
grep -a '\[aiboot\]' "$LOG" | sed 's/^.*\(\[aiboot\]\)/\1/' | head -20
kill $QP 2>/dev/null; sleep 1; kill -9 $QP 2>/dev/null || true
exit $rc
