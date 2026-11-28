#!/bin/sh
# collect: evidence of one boot, for docs/hardware-boot-checklist.ko.md.
#
#   collect.sh [console-or-server-log ...] > report.txt
#
# Runs inside a booted image (busybox sh is enough) or on any Linux host.
# It only reads: /proc, /sys, the files named on the command line. Give it
# the file llama-server writes to, when its output does not go to the
# console. Run once inside the AMD Buildroot image in QEMU (BusyBox sh, no
# GPU); not yet on a machine, and not in the NVIDIA or unified image.
sec() { printf '\n== %s\n' "$1"; }
# The report goes to the console and into photos: never show the API key.
# It can be in the kernel arguments (aikey=...) and in llama-server's own
# arguments (--api-key <key>); a key file's path is not a secret.
redact() { sed -e 's/aikey=[^ ]*/aikey=<hidden>/g' -e 's/--api-key  *[^ ]*/--api-key <hidden>/g'; }

sec "time"
date 2>/dev/null
printf 'uptime_seconds: %s\n' "$(cut -d' ' -f1 /proc/uptime 2>/dev/null)"

sec "kernel"
uname -a
printf 'cmdline: %s\n' "$(redact < /proc/cmdline 2>/dev/null)"

sec "cpu and memory"
grep -m1 'model name' /proc/cpuinfo 2>/dev/null
grep -c '^processor' /proc/cpuinfo 2>/dev/null | sed 's/^/logical_cpus: /'
grep -E '^(MemTotal|MemAvailable):' /proc/meminfo 2>/dev/null

sec "display devices (PCI class 03xx)"
for d in /sys/bus/pci/devices/*; do
  [ -r "$d/class" ] || continue
  case "$(cat "$d/class")" in
    0x03*) printf '%s vendor=%s device=%s driver=%s\n' "$(basename "$d")" "$(cat "$d/vendor")" "$(cat "$d/device")" \
             "$( [ -e "$d/driver" ] && basename "$(readlink "$d/driver")" || echo none)" ;;
  esac
done

sec "gpu kernel modules"
grep -E '^(nvidia|nvidia_uvm|amdgpu|xe|i915|drm|ttm|gpu_sched) ' /proc/modules 2>/dev/null || echo "no gpu module in /proc/modules"
# a driver built into the kernel is not in /proc/modules but has a /sys/module entry
for m in nvidia nvidia_uvm amdgpu xe i915; do
  [ -d "/sys/module/$m" ] && echo "present: $m (loaded or built in)"
done
ls /dev/dri 2>/dev/null | sed 's/^/dri: /'
ls /dev/nvidia* 2>/dev/null | sed 's/^/dev: /'

sec "vulkan drivers present"
ls /usr/share/vulkan/icd.d /etc/vulkan/icd.d 2>/dev/null
printf 'VK_ICD_FILENAMES=%s\n' "${VK_ICD_FILENAMES:-}"

sec "kernel log: gpu lines"
dmesg 2>/dev/null | grep -iE 'nvrm|nvidia|amdgpu|\[drm\]|i915|xe [0-9a-f]{4}:|direct firmware load|firmware.*(amdgpu|nvidia|i915|xe)|gsp' | tail -60

sec "server process"
for p in /proc/[0-9]*; do
  [ -r "$p/cmdline" ] || continue
  c=$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null | redact)
  case "$c" in *llama-server*) printf 'pid=%s %s\n' "$(basename "$p")" "$c"
    grep -E '^(VmRSS|VmHWM):' "$p/status" 2>/dev/null ;; esac
done

sec "boot stages and server lines from the given logs"
for f in "$@"; do
  [ -r "$f" ] || { echo "cannot read $f"; continue; }
  echo "-- $f"
  grep -aE '^\[(aiboot|init)\]' "$f" | head -20
  grep -aiE 'offloaded [0-9]+/[0-9]+ layers|ggml_vulkan|vulkan[0-9]|CUDA[0-9]|found [0-9]+ .*devices|no devices found|no usable GPU|using device|load_backend|error|failed' "$f" | redact | head -40
done
exit 0
