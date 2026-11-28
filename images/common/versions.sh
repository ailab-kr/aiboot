# Pinned versions used for the 2026-11-28 measurements. Source this file.
# Override any value from the environment before sourcing.
: "${WORK:=$PWD/work}"                       # all downloads and outputs go here (git-ignored)
: "${UBUNTU_KERNEL:=7.0.0-44-generic}"       # Ubuntu 26.04 generic kernel (signed by Canonical)
: "${NVIDIA_BRANCH:=615}"                    # NVIDIA open kernel module branch (Blackwell needs the open modules)
: "${NVIDIA_VERSION:=615.71.09}"
: "${LLAMA_REPO:=https://github.com/ggml-org/llama.cpp}"
: "${LLAMA_COMMIT:=0fb8f15}"
: "${OPENCUDA_REPO:=https://github.com/ailab-kr/opencuda}"
: "${OPENCUDA_COMMIT:=cc9fc0b}"
: "${MODEL_URL:=https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/resolve/main/Qwen3-0.6B-Q8_0.gguf}"
: "${JOBS:=$(nproc)}"
export WORK UBUNTU_KERNEL NVIDIA_BRANCH NVIDIA_VERSION LLAMA_REPO LLAMA_COMMIT OPENCUDA_REPO OPENCUDA_COMMIT MODEL_URL JOBS
mkdir -p "$WORK"
