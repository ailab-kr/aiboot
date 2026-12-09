#!/bin/bash
# Boot one RAM-boot image through every path QEMU can reach without a real GPU and check each against
# docs/contract.md: tools/smoke.py must pass (or fail, where that is the point) and the console must show the
# expected [aiboot] stage lines.
#
#   test_matrix.sh <initrd.zst> [mem=4G] [smp=4]      -> a Markdown table on stdout, logs under $WORK/matrix/
#   KERNEL=<bzImage> test_matrix.sh <rootfs.cpio.zst> -> the AMD Buildroot image (model on a disk, no aigpu hook)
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
#   usb-disk    the model on an ext4 USB stick (QEMU xhci + usb-storage): usb-storage module, wait for the disk,
#               the partition wins over the packed model
#   nvme-disk   the same on an NVMe disk: nvme module chain
#   foreign-disk  an ext4 disk without a .gguf (like the Windows disk of the same PC): ignored
#   nic-e1000e, nic-igb  Intel NICs instead of virtio-net: driver modules and DHCP on a real driver
#   settings-file  a FAT disk with aiboot.txt ("aicollect=1 aictx=2048"): settings without kernel arguments
#   restart     aitest=exit-once (Buildroot images): the first server start fails, S99llama starts it once more
#   nvidia-run  (an image with nvidia.ko but without NVIDIA's user space) aigpu=nvidia and a FAT disk holding a
#               stand-in for NVIDIA's driver package (same makeself + tar.zst layout, dummy files): the package is
#               found and unpacked, then nvidia.ko refuses as above. Real NVIDIA files are never used here.
# None of this shows that a real GPU works; that needs hardware (docs/hardware-boot-checklist.ko.md).
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); source "$HERE/versions.sh"
INITRD=$1; MEM=${2:-4G}; SMP=${3:-4}
OUT=$WORK/matrix/${MATRIX_NAME:-$(basename "$INITRD" .zst)}; mkdir -p "$OUT"   # MATRIX_NAME: ./aiboot sets the target
zstd -dc "$INITRD" | cpio -t --quiet > "$OUT/files.txt" 2>/dev/null
grep -qx 'usr/share/vulkan/icd.d/lvp_icd.json' "$OUT/files.txt" && LVP=1 || LVP=0
grep -qx 'etc/amdgpu.order' "$OUT/files.txt" && AMDPARTS=1 || AMDPARTS=0
grep -qE '^models/.*\.gguf$' "$OUT/files.txt" && PACKED=1 || PACKED=0
# (read into a variable first: with pipefail, grep -q closing the pipe early would count as a failure)
INITS=$(zstd -dc "$INITRD" | (cd "$OUT" && cpio -i --quiet --to-stdout init etc/init.d/S99llama 2>/dev/null) || true)
case "$INITS" in *aigpu*) HOOK=1 ;; *) HOOK=0 ;; esac
grep -qx 'lib/modules/nv/nvidia.ko' "$OUT/files.txt" && ! grep -qx 'usr/share/vulkan/icd.d/nvidia_icd.json' "$OUT/files.txt" &&
  case "$INITS" in *nvuser_stage*) true ;; *) false ;; esac && NVRUN=1 || NVRUN=0

# name | QEMU arguments | kernel arguments | smoke key | expected result (pass/fail) | console patterns (;-separated)
SCEN=$(cat <<'EOF'
none|-vga none||-|pass|gpu vendor=none;driver ok=0;net ip=10.0.2.15 dhcp=ok;model file=.*from=initramfs;server engine=vulkan;llama .*model buffer size;ready ok=1
vga|||-|pass|gpu vendor=other id=1234;ready ok=1
amd-ati|-vga none -device ati-vga||-|pass|gpu vendor=amd id=1002;driver ok=0;ready ok=1
intel||aigpu=intel|-|pass|gpu vendor=intel.*forced=1;driver ok=0 loaded=@INTELLOADED@;ready ok=1
nvidia||aigpu=nvidia|-|pass|gpu vendor=nvidia.*forced=1;driver ok=0 loaded=none@NVNOTE@;server engine=vulkan;ready ok=1
lavapipe||aiforce=lvp|-|pass|server engine=lavapipe;llama .*(llvmpipe|Vulkan0);ready ok=1
cpu-ctx||aiforce=cpu aictx=2048|-|pass|server engine=cpu;ready ok=1
key||aikey=matrix-key-123 aicollect=1|matrix-key-123|pass|auth=cmdline;ready ok=1;collect end
nokey||aikey=matrix-key-123|-|fail|auth=cmdline
collect||aicollect=1|-|pass|collect begin;collect end
usb-disk|-device qemu-xhci -drive if=none,id=ud,file=@DISK@,format=raw,readonly=on -device usb-storage,drive=ud||-|pass|model file=disk-.*from=disk dev=/dev/sd;ready ok=1
nvme-disk|-drive if=none,id=nd,file=@DISK@,format=raw,readonly=on -device nvme,serial=aiboot1,drive=nd||-|pass|model file=disk-.*from=disk dev=/dev/nvme;ready ok=1
foreign-disk|-drive file=@EMPTY@,if=virtio,format=raw,readonly=on||-|pass|model file=[^ ]* from=initramfs;ready ok=1
nic-e1000e|@NIC=e1000e@||-|pass|net ip=10.0.2.15 dhcp=ok if=eth0;ready ok=1
nic-igb|@NIC=igb@||-|pass|net ip=10.0.2.15 dhcp=ok if=eth0;ready ok=1
settings-file|-drive file=@FATCFG@,if=virtio,format=raw,readonly=on||-|pass|settings file=aiboot.txt;collect end;ready ok=1
restart||aitest=exit-once|-|pass|server exited before ready restart=1;ready ok=1
nvidia-run|-drive file=@NVRUNDISK@,if=virtio,format=raw,readonly=on|aigpu=nvidia|-|pass|nvuser from=disk want=NVIDIA-Linux-x86_64-@NVV@\.run;driver ok=0 loaded=none insmod=nodev;ready ok=1
EOF
)
# model disks for the storage scenarios: one holding the model under another name, one without any .gguf
DISK=$WORK/matrix/disk-model.img EMPTY=$WORK/matrix/disk-empty.img
if [ ! -s "$DISK" ]; then
  S=$(mktemp -d "$WORK/.matrix.XXXXXX"); M0=$(ls "$WORK"/models/*.gguf | head -1)   # not /tmp: often a small tmpfs
  ln "$M0" "$S/disk-$(basename "$M0")" 2>/dev/null || cp "$M0" "$S/disk-$(basename "$M0")"
  truncate -s $(( $(stat -c %s "$M0") / 1048576 * 103 / 100 + 128 ))M "$DISK"; mkfs.ext4 -q -m 0 -N 128 -d "$S" "$DISK"; rm -rf "$S"
fi
if [ ! -s "$EMPTY" ]; then
  S=$(mktemp -d "$WORK/.matrix.XXXXXX"); echo "not a model" > "$S/readme.txt"; truncate -s 16M "$EMPTY"; mkfs.ext4 -q -d "$S" "$EMPTY"; rm -rf "$S"
fi
FATCFG=$WORK/matrix/disk-settings.img
if [ ! -s "$FATCFG" ]; then
  mkfs.vfat -C -n AIBOOTCFG "$FATCFG" 8192 >/dev/null
  printf '# matrix\naicollect=1 aictx=2048\n' > "$WORK/matrix/aiboot.txt"; mcopy -i "$FATCFG" "$WORK/matrix/aiboot.txt" ::/aiboot.txt
fi
# a stand-in for NVIDIA's driver package: a shell header with skip=, then a tar.zst payload holding the file
# names S99llama unpacks (dummy contents)
NVRUNDISK=$WORK/matrix/disk-nvrun-$NVIDIA_VERSION.img
if [ $NVRUN = 1 ] && [ ! -s "$NVRUNDISK" ]; then
  S=$(mktemp -d "$WORK/.matrix.XXXXXX"); mkdir -p "$S/p/firmware"
  for f in gsp_ga10x gsp_tu10x ucodes_ga10x ucodes_tu10x; do echo stand-in > "$S/p/firmware/$f.bin"; done
  for f in libGLX_nvidia.so libnvidia-glcore.so libnvidia-glvkspirv.so libnvidia-gpucomp.so libnvidia-glsi.so libnvidia-tls.so; do
    echo stand-in > "$S/p/$f.$NVIDIA_VERSION"
  done
  printf '{\n    "file_format_version" : "1.0.1",\n    "ICD": {\n        "library_path": "libGLX_nvidia.so.0",\n        "api_version" : "1.4.0"\n    }\n}\n' > "$S/p/nvidia_icd.json"
  R=$S/NVIDIA-Linux-x86_64-$NVIDIA_VERSION.run
  { printf '#!/bin/sh\n# test_matrix.sh stand-in for an NVIDIA driver package: dummy files only\nexit 0\nskip=5\n'
    (cd "$S/p" && tar -c firmware nvidia_icd.json lib*) | zstd -q; } > "$R"
  mkfs.vfat -C -n NVRUN "$NVRUNDISK" 8192 >/dev/null; mcopy -i "$NVRUNDISK" "$R" ::/; rm -rf "$S"
fi
[ $AMDPARTS = 1 ] && AL=amdgpu IL=xe,i915 || AL=none IL=none
grep -qx 'lib/modules/nv/nvidia.ko' "$OUT/files.txt" && NN=" insmod=nodev" || NN=""
echo "| Scenario | Expected | smoke | /health s | gen tok/s | model id | Console lines | Verdict |"
echo "|---|---|---|---:|---:|---|---|---|"
pass=0; total=0
while IFS='|' read -r name qx kargs key want pats; do
  [ -z "$name" ] && continue
  [ "$name" = lavapipe ] && [ $LVP = 0 ] && { echo "| $name | - | - | | | | no lvp_icd in this image | skipped |"; continue; }
  case $name in intel|nvidia) [ $HOOK = 0 ] && { echo "| $name | - | - | | | | no aigpu= hook in this image | skipped |"; continue; } ;; esac
  [ "$name" = restart ] && case "$INITS" in *exit-once*) false ;; *) true ;; esac &&
    { echo "| $name | - | - | | | | no aitest= hook in this image | skipped |"; continue; }
  [ "$name" = nvidia-run ] && [ $NVRUN = 0 ] && { echo "| $name | - | - | | | | NVIDIA user space in the image, or no nvidia.ko | skipped |"; continue; }
  # an image without a packed model gets the model disk in every scenario that does not bring its own disk
  if [ $PACKED = 0 ]; then
    case $name in usb-disk|nvme-disk) ;; foreign-disk) qx="$qx -drive file=@DISK@,if=virtio,format=raw,readonly=on" ;;
      *) qx="$qx -drive file=@DISK@,if=virtio,format=raw,readonly=on" ;; esac
    pats=${pats//from=initramfs/from=disk}
    [ $name = foreign-disk ] && pats="model file=disk-[^ ]* from=disk dev=/dev/vdb;ready ok=1"
  fi
  pats=${pats//@AMDLOADED@/$AL}; pats=${pats//@INTELLOADED@/$IL}; pats=${pats//@NVNOTE@/$NN}
  pats=${pats//@NVV@/${NVIDIA_VERSION//./\\.}}
  total=$((total + 1))
  K=""; [ "$key" != "-" ] && K=$key
  qx=${qx//@DISK@/$DISK}; qx=${qx//@EMPTY@/$EMPTY}; qx=${qx//@FATCFG@/$FATCFG}; qx=${qx//@NVRUNDISK@/$NVRUNDISK}
  nic=virtio-net-pci; case "$qx" in *@NIC=*@*) nic=${qx#*@NIC=}; nic=${nic%%@*}; qx=${qx/@NIC=$nic@/} ;; esac
  J=$(LOG=$OUT/$name.log QEMU_EXTRA="$qx" NIC="$nic" KEY="$K" PORT=$((18100 + total)) WAIT=240 \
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
echo "$pass of $total scenarios as expected ($(basename "$INITRD"), $MEM, $SMP vCPU). Logs: $OUT/"
