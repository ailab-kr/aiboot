#!/bin/bash
# Download Buildroot and the test model, and check their SHA-256.
set -eu
. "$(dirname "$0")/common.sh"
cd "$AIBOOT_WORK"
T=buildroot-$BR_VERSION.tar.xz
[ -s "$T" ] || curl -fL -o "$T" "https://buildroot.org/downloads/$T"
echo "$BR_SHA256  $T" | sha256sum -c -
[ -f "$BR_SRC/Makefile" ] || { mkdir -p "$BR_SRC"; tar -xf "$T" -C "$BR_SRC" --strip-components=1; }
if [ -z "${AIBOOT_MODEL:-}" ]; then
  mkdir -p "$(dirname "$MODEL")"
  [ -s "$MODEL" ] || curl -fL --retry 5 -C - -o "$MODEL" "$MODEL_URL"
  echo "$MODEL_SHA256  $MODEL" | sha256sum -c -
fi
