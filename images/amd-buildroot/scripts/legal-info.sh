#!/bin/bash
# The source bundle to publish next to an image: Buildroot's legal-info, completed with what it leaves out.
#   - the sources of the external toolchain's parts that end up in the image (glibc, the GCC runtime libraries,
#     the kernel headers), which Buildroot does not collect for an external toolchain: read from the toolchain's
#     own summary.csv, fetched from Bootlin's source mirror or the upstream URL listed there;
#   - Buildroot itself, and a note naming the aiboot commit and configuration it was built from.
# Output: $BR_OUT/legal-info. Run after build.sh, with the same AIBOOT_CONFIG.
set -eu
. "$(dirname "$0")/common.sh"
[ -d "$BR_OUT/target" ] || { echo "no build in $BR_OUT: run build.sh first" >&2; exit 1; }
# the same PATH clean-up as build.sh: Buildroot refuses entries with spaces (WSL adds the Windows PATH)
PATH=$(printf '%s' "$PATH" | tr ':' '\n' | grep -v ' ' | paste -sd: -)
[ -x "$AIBOOT_WORK/shim/install" ] && PATH=$AIBOOT_WORK/shim:$PATH
export PATH; [ "$(id -u)" = 0 ] && export FORCE_UNSAFE_CONFIGURE=1
make -C "$BR_SRC" O="$BR_OUT" legal-info >/dev/null
L=$BR_OUT/legal-info

TC=$(ls "$L"/sources/toolchain-external-bootlin-*/*.tar.* 2>/dev/null | head -1)
[ -n "$TC" ] || { echo "legal-info.sh: no toolchain archive in $L/sources" >&2; exit 1; }
D=$(dirname "$TC")/component-sources; mkdir -p "$D"
tar -xOf "$TC" --wildcards '*/summary.csv' > "$D/summary.csv"
BL=https://toolchains.bootlin.com/downloads/releases/sources
for pkg in glibc gcc-final linux-headers; do
  read -r ver file url < <(python3 -I -c 'import csv, sys
for r in csv.reader(open(sys.argv[1])):
    if r and r[0] == sys.argv[2]:
        print(r[1], r[4], r[5]); break' "$D/summary.csv" "$pkg")
  [ -n "${file:-}" ] || { echo "legal-info.sh: $pkg not in the toolchain's summary.csv" >&2; exit 1; }
  if [ ! -s "$D/$file" ]; then
    for u in "$BL/$pkg-$ver/$file" "$BL/${file%.tar.*}/$file" "$url/$file"; do
      curl -sfL -o "$D/$file.part" "$u" && mv "$D/$file.part" "$D/$file" && break
    done
  fi
  [ -s "$D/$file" ] || { echo "legal-info.sh: could not fetch $file" >&2; exit 1; }
  echo "legal-info.sh: $pkg $ver -> $file"
done
rm -f "$D"/*.part
cp "$AIBOOT_WORK/buildroot-$BR_VERSION.tar.xz" "$L/sources/" 2>/dev/null || echo "legal-info.sh: Buildroot tarball not found" >&2

ROOT=$(cd "$HERE/../.." && pwd)
{ echo "aiboot commit: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)$(git -C "$ROOT" diff --quiet 2>/dev/null || echo ' (with local changes)')"
  echo "configuration: $AIBOOT_CONFIG (Buildroot $BR_VERSION, see buildroot.config)"
  echo "toolchain: $(basename "$TC"); its component sources are in $(realpath --relative-to="$L" "$D")"
  echo "made: $(date -u +%F)"; } > "$L/aiboot-build.txt"
(cd "$L" && sha256sum aiboot-build.txt "$(realpath --relative-to="$L" "$D")"/* "sources/buildroot-$BR_VERSION.tar.xz" 2>/dev/null >> legal-info.sha256 || true)
du -sh "$L"
