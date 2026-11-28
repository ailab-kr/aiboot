#!/bin/bash
# Boot one RAM-boot image through every path QEMU can reach without a real GPU and check each against
# docs/contract.md: tools/smoke.py must pass (or fail, where that is the point) and the console must show the
# expected [aiboot] stage lines.
#
#   test_matrix.sh <initrd.zst> [mem=4G] [smp=4]      -> a Markdown table on stdout, logs under $WORK/matrix/
#
# What each scenario proves, and what it cannot:
#   none        no display device: Vulkan build on the CPU
#   vga         QEMU's VGA (vendor 1234): "other" vendor, CPU fallback
#   amd-ati     QEMU's ati-vga carries AMD's real vendor ID (1002): PCI detection, amdgpu chain loads
#               (amdgpu does not drive this old chip, so no render node: driver ok=0 is expected)
#   intel       aigpu=intel test hook: xe/i915 chains load, CPU fallback (QEMU has no Intel GPU)
#   nvidia      aigpu=nvidia test hook: nvidia.ko passes the signature check and refuses with ENODEV (no GPU),
#               then the CPU fallback
#   lavapipe    aiforce=lvp: the Vulkan code path end to end on Mesa's software driver (unified image only)
#   cpu-ctx     aiforce=cpu aictx=2048: -ngl 0 and the context size
#   key         aikey=... aicollect=1: chat needs the key (smoke.py with the key passes); the key must not appear
#               anywhere on the console, collect.sh report included
#   nokey       same image, smoke.py without the key: chat must be refused (401) -> expected FAIL
#   collect     aicollect=1: collect.sh's report between "collect begin" and "collect end" on the console
# None of this shows that a real GPU works; that needs hardware (docs/hardware-boot-checklist.ko.md).
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/versions.sh"
INITRD=$1; MEM=${2:-4G}; SMP=${3:-4}
OUT=$WORK/matrix/$(basename "$INITRD" .zst); mkdir -p "$OUT"
zstd -dc "$INITRD" | cpio -t --quiet > "$OUT/files.txt" 2>/dev/null
grep -qx 'usr/share/vulkan/icd.d/lvp_icd.json' "$OUT/files.txt" && LVP=1 || LVP=0
grep -qx 'etc/amdgpu.order' "$OUT/files.txt" && AMDPARTS=1 || AMDPARTS=0

# name | QEMU arguments | kernel arguments | smoke key | expected result (pass/fail) | console patterns (;-separated)
SCEN=$(cat <<'EOF'
none|-vga none||-|pass|gpu vendor=none;driver ok=0;net ip=10.0.2.15 dhcp=ok;model file=.*from=initramfs;server engine=vulkan;llama .*model buffer size;ready ok=1
vga|||-|pass|gpu vendor=other id=1234;ready ok=1
amd-ati|-vga none -device ati-vga||-|pass|gpu vendor=amd id=1002;driver ok=0 loaded=@AMDLOADED@;ready ok=1
intel||aigpu=intel|-|pass|gpu vendor=intel.*forced=1;driver ok=0 loaded=@INTELLOADED@;ready ok=1
nvidia||aigpu=nvidia|-|pass|gpu vendor=nvidia.*forced=1;driver ok=0 loaded=none@NVNOTE@;server engine=vulkan;ready ok=1
lavapipe||aiforce=lvp|-|pass|server engine=lavapipe;llama .*(llvmpipe|Vulkan0);ready ok=1
cpu-ctx||aiforce=cpu aictx=2048|-|pass|server engine=cpu;ready ok=1
key||aikey=matrix-key-123 aicollect=1|matrix-key-123|pass|auth=cmdline;ready ok=1;collect end
nokey||aikey=matrix-key-123|-|fail|auth=cmdline
collect||aicollect=1|-|pass|collect begin;collect end
EOF
)
[ $AMDPARTS = 1 ] && AL=amdgpu IL=xe,i915 || AL=none IL=none
grep -qx 'lib/modules/nv/nvidia.ko' "$OUT/files.txt" && NN=" insmod=nodev" || NN=""
echo "| Scenario | Expected | smoke | /health s | gen tok/s | model id | Console lines | Verdict |"
echo "|---|---|---|---:|---:|---|---|---|"
pass=0; total=0
while IFS='|' read -r name qx kargs key want pats; do
  [ -z "$name" ] && continue
  [ "$name" = lavapipe ] && [ $LVP = 0 ] && { echo "| $name | - | - | | | | no lvp_icd in this image | skipped |"; continue; }
  pats=${pats//@AMDLOADED@/$AL}; pats=${pats//@INTELLOADED@/$IL}; pats=${pats//@NVNOTE@/$NN}
  total=$((total + 1))
  K=""; [ "$key" != "-" ] && K=$key
  J=$(LOG=$OUT/$name.log QEMU_EXTRA="$qx" KEY="$K" PORT=$((18100 + total)) WAIT=240 \
      bash "$HERE/boot_qemu.sh" "$INITRD" "$MEM" "$SMP" "$kargs" 2>/dev/null | head -1)
  echo "$J" > "$OUT/$name.json"
  got=$(python3 -c 'import json,sys
try: d=json.loads(sys.argv[1])
except Exception: print("error|||"); sys.exit()
print("%s|%s|%s|%s" % ("pass" if d.get("pass") else "fail", d.get("health_seconds",""), d.get("generation_tok_s",""), ",".join(d.get("models",[]))))' "$J")
  IFS='|' read -r sm hs tg mid <<< "$got"
  miss=""
  IFS=';' read -ra P <<< "$pats"
  for p in "${P[@]}"; do grep -aqE "\[aiboot\] [0-9.]+s (.* )?$p" "$OUT/$name.log" || miss="$miss [$p]"; done
  case " $kargs " in *" aikey="*) k=${kargs#*aikey=}; k=${k%% *}; grep -aqF "$k" "$OUT/$name.log" && miss="$miss [key leaked to the console]" ;; esac
  v=FAIL; [ "$sm" = "$want" ] && [ -z "$miss" ] && { v=ok; pass=$((pass + 1)); }
  if [ -n "$miss" ]; then lines="missing$miss"; else lines="all found"; fi
  echo "| $name | $want | $sm | $hs | $tg | $mid | $lines | $v |"
done <<< "$SCEN"
echo
echo "$pass of $total scenarios as expected ($(basename "$INITRD"), $MEM, $SMP vCPU). Logs: matrix/$(basename "$INITRD" .zst)/"
