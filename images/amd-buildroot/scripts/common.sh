# Sourced by the other scripts. Everything they create goes under $AIBOOT_WORK.
HERE=$(cd "$(dirname "$0")/.." && pwd)          # images/amd-buildroot
AIBOOT_WORK=${AIBOOT_WORK:-$HERE/build}          # git-ignored
BR_VERSION=2026.08.2
BR_SHA256=bc9497c8e3a734c277e541e2f7fcf9a6275dc92f75bd2f753b05981c54be8705
BR_SRC=$AIBOOT_WORK/buildroot-$BR_VERSION
# AIBOOT_CONFIG: amd (default) or all (amd + Intel + NVIDIA, configs/all.fragment); each has its own output
# directory. An all build with NVIDIA's user space copied in (AIBOOT_NV_PARTS set, never to be published) has
# another one, so that its files cannot end up in the publishable build.
AIBOOT_CONFIG=${AIBOOT_CONFIG:-amd}
case $AIBOOT_CONFIG in
  amd) SFX= ;;
  all) SFX=-all; [ -n "${AIBOOT_NV_PARTS:-}" ] && SFX=-all-nv ;;
  *) echo "AIBOOT_CONFIG must be amd or all" >&2; exit 1 ;;
esac
BR_OUT=$AIBOOT_WORK/output$SFX
EXT=$HERE/br2-external
MODEL_URL=${MODEL_URL:-https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/resolve/main/Qwen3-0.6B-Q8_0.gguf}
MODEL_SHA256=${MODEL_SHA256:-9465e63a22add5354d9bb4b99e90117043c7124007664907259bd16d043bb031}
# AIBOOT_MODEL: use this .gguf (any path) instead of downloading MODEL_URL
MODEL=${AIBOOT_MODEL:-$AIBOOT_WORK/models/$(basename "$MODEL_URL")}
mkdir -p "$AIBOOT_WORK"
