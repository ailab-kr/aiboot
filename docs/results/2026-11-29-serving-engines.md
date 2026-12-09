# Serving engines on one RTX 5070 Ti: llama-server and vLLM, 2026-11-29/30

Measured by the workstation session on one RTX 5070 Ti 16 GB: part 1 on 2026-11-29, 18:45–19:19 KST, part 2 on
2026-11-30, 02:46–03:23 KST. 76 runs, no failed request, no run overlapping other GPU work (checked before and
after each). The values are what it reported, not checked on a second machine.

Why: aiboot serves one model over the OpenAI-compatible API. `llama-server` is the engine of every image; the
question was from how many users at once vLLM is worth its costs on an NVIDIA GPU.

## Conditions

- Models: Qwen3-4B and Qwen3-8B, Qwen's own releases. llama-server: GGUF Q4_K_M, and Q8_0 (4B only). vLLM: AWQ
  4-bit, and BF16 (4B only).
- **The formats differ:** Q4_K_M and AWQ are both about 4 bits a weight but quantized differently; output quality
  was not compared.
- Context 4096 per sequence.
  - llama-server: `-ngl 99 -np <concurrency> -c 4096×<concurrency> --cache-ram 0 --fit off`. Where the KV cache
    does not fit 16 GB (4B Q4_K_M at 32, 8B Q4_K_M at 16 and 32, 4B Q8_0 at 16 and 32), a shared KV pool:
    `-kvu -c 32768`.
  - vLLM: `--max-model-len 4096 --gpu-memory-utilization 0.8` (0.85 for part 1's start times only).
- One client for every engine: `vllm bench serve` (random dataset, OpenAI `/v1/completions`), input 512, output 256
  tokens (`ignore_eos`), requests = concurrency × 4 (at least 8), 2 warm-up requests. Two runs per setting (seeds
  1 and 2); values are the mean ± half the range.
- Output throughput = completed requests × 256 / elapsed time. Per request = median of 255 / (latency − TTFT).
- llama.cpp 3c809f4 (b12004): CUDA built locally, Vulkan the official Windows release zip; vLLM 0.34.0, torch
  2.14.0 (CUDA 13.0), triton 3.8.0, flashinfer 0.7.3, transformers 5.22.2; NVIDIA driver 610.88 (CUDA UMD 13.3);
  Windows 11 with WSL2 (Ubuntu 24.04, kernel 6.18.58.1).

## 1. llama-server (CUDA) Q4_K_M and vLLM AWQ

| Model | Concurrent | Engine | Output tok/s | Per request tok/s | TTFT median ms | TTFT p99 ms | ITL median ms |
|---|---:|---|---:|---:|---:|---:|---:|
| 4B | 1 | llama Q4_K_M | 192 ± 2 | 201 | 53 | 64 | 5.0 |
| 4B | 1 | vLLM AWQ | 216 ± 3 | 224 | 48 | 51 | 4.5 |
| 4B | 4 | llama Q4_K_M | 518 ± 0 | 140 | 173 ± 36 | 209 ± 4 | 6.9 |
| 4B | 4 | vLLM AWQ | 727 ± 1 | 205 | 159 ± 9 | 172 ± 2 | 4.9 |
| 4B | 8 | llama Q4_K_M | 746 ± 6 | 105 | 291 ± 13 | 454 ± 7 | 8.9 |
| 4B | 8 | vLLM AWQ | 1,255 ± 12 | 181 | 172 | 344 | 5.3 |
| 4B | 16 | llama Q4_K_M | 996 ± 6 | 69 | 424 ± 30 | 865 ± 4 | 12.6 |
| 4B | 16 | vLLM AWQ | 1,952 ± 1 | 146 | 294 | 667 | 6.2 |
| 4B | 32 | llama Q4_K_M (shared KV) | 776 ± 8 | 26 | 734 ± 24 | 2,997 ± 498 | 26.3 |
| 4B | 32 | vLLM AWQ | 2,488 ± 22 | 85 | 494 ± 10 | 1,349 ± 6 | 8.7 |
| 8B | 1 | llama Q4_K_M | 131 ± 1 | 136 | 89 | 95 ± 5 | 7.3 |
| 8B | 1 | vLLM AWQ | 136 ± 0 | 141 | 82 | 83 | 7.1 |
| 8B | 4 | llama Q4_K_M | 371 ± 2 | 104 | 304 ± 39 | 349 | 9.5 |
| 8B | 4 | vLLM AWQ | 476 ± 0 | 132 | 234 | 308 | 7.3 |
| 8B | 8 | llama Q4_K_M | 558 ± 2 | 80 | 477 ± 12 | 717 ± 34 | 11.5 |
| 8B | 8 | vLLM AWQ | 815 ± 1 | 122 | 355 ± 36 | 628 ± 4 | 7.9 |
| 8B | 16 | llama Q4_K_M (shared KV) | 711 ± 3 | 51 | 792 ± 35 | 1,536 ± 122 | 15.7 |
| 8B | 16 | vLLM AWQ | 1,261 ± 46 | 100 | 624 ± 93 | 1,175 ± 30 | 8.6 |
| 8B | 32 | llama Q4_K_M (shared KV) | 671 ± 10 | 23 | 881 ± 44 | 3,891 ± 471 | 29.9 |
| 8B | 32 | vLLM AWQ | 1,672 ± 0 | 58 | 868 | 2,502 ± 2 | 11.6 |

vLLM / llama-server output throughput at 1 / 4 / 8 / 16 / 32 concurrent requests: 4B 1.12 / 1.40 / 1.68 / 1.96 /
3.2×, 8B 1.04 / 1.28 / 1.46 / 1.77 / 2.5×.

The shared KV pool costs llama-server something: 4B Q4_K_M at 16 concurrent gave 996 tok/s with a KV cache per
slot and 886 ± 3 tok/s (−11 %, TTFT 641 ms, ITL 12.9 ms) with the shared pool. The llama-server numbers at 32
include part of that loss; a cache per slot (4096 × 32, 18 GB in F16) does not fit the card.

## 2. Other formats and back ends

| Engine and format | Concurrent | Output tok/s | Per request tok/s | TTFT median ms | TTFT p99 ms | ITL median ms |
|---|---:|---:|---:|---:|---:|---:|
| llama CUDA 4B Q8_0 | 1 | 150 ± 1 | 154 | 48 | 56 ± 8 | 6.5 |
| llama CUDA 4B Q8_0 | 4 | 468 ± 0 | 126 | 163 ± 31 | 192 ± 5 | 7.8 |
| llama CUDA 4B Q8_0 | 8 | 689 ± 3 | 95 | 257 | 403 ± 13 | 10.0 |
| llama CUDA 4B Q8_0 (shared KV) | 16 | 827 ± 5 | 58 | 584 ± 2 | 1,051 ± 116 | 14.4 |
| llama CUDA 4B Q8_0 (shared KV) | 32 | 796 ± 9 | 27 | 660 ± 5 | 2,861 ± 556 | 26.2 |
| vLLM 4B BF16 | 1 | 96 ± 0 | 99 | 48 | 51 | 10.2 |
| vLLM 4B BF16 | 4 | 361 ± 6 | 92 | 49 | 176 | 10.7 |
| vLLM 4B BF16 | 8 | 668 ± 12 | 90 | 156 ± 89 | 338 | 11.0 |
| vLLM 4B BF16 | 16 | 1,091 ± 36 | 76 | 392 ± 5 | 669 ± 28 | 12.2 |
| vLLM 4B BF16 | 32 | 1,681 ± 16 | 59 | 497 ± 2 | 1,329 ± 7 | 14.0 |
| llama Vulkan (Windows) 4B Q4_K_M | 1 | 204 ± 2 | 215 | 66 | 70 | 4.7 |
| llama Vulkan (Windows) 4B Q4_K_M | 4 | 380 ± 44 | 117 | 252 | 803 ± 547 | 8.5 |
| llama Vulkan (Windows) 4B Q4_K_M | 8 | 433 ± 43 | 61 | 319 | 1,315 ± 803 | 14.8 |
| llama Vulkan (Windows) 4B Q4_K_M | 16 | 597 ± 0 | 40 | 473 | 1,000 ± 11 | 22.8 |
| llama Vulkan (Windows) 4B Q4_K_M (shared KV) | 32 | 620 ± 2 | 20 | 520 | 2,064 ± 87 | 42.7 |
| llama Vulkan (Windows) 8B Q4_K_M | 1 | 133 ± 0 | 140 | 98 | 105 | 7.2 |
| llama Vulkan (Windows) 8B Q4_K_M | 8 | 328 ± 1 | 45 | 526 ± 41 | 758 ± 21 | 21.6 |
| llama Vulkan (Windows) 8B Q4_K_M (shared KV) | 32 | 503 ± 0 | 17 | 805 ± 30 | 3,080 ± 16 | 51.1 |

- **Vulkan, aiboot's engine:** at one user as fast as CUDA or a little faster (4B 204 against 192, 8B 133 against
  131); from 4 users on it is slower (at 32: 4B 620 against 776, 8B 503 against 671). The spread at 4 and 8 comes
  from a slow first run after the server started (336 and 390, then 419 and 477 tok/s). Vulkan 8B at 4 and 16
  was not measured. This was the Windows build and driver, not aiboot's Linux image.
- vLLM BF16 gives less than half of AWQ at one user (96 against 216; memory bandwidth) and 68 % of it at 32.

## 3. Start, GPU memory, size

Start = server start to the first `/health` answer. Cold = after dropping the OS page cache (and, for vLLM, with an
empty compile cache).

| | llama-server CUDA | vLLM 0.34.0 | llama-server Vulkan (Windows) |
|---|---|---|---|
| Start, cold | 4B Q4 1.6 s, 8B Q4 2.1 s, 4B Q8 2.1 s | 4B AWQ 51.8 s, 8B AWQ 55.4 s, 4B BF16 115.9 s; 131.7 s for the machine's very first vLLM run | 4B 13.1 s, 8B 25.2 s |
| Start, warm | 1.0–2.6 s (once 5.1 s) | 4B AWQ 23.7–26.6 s, 8B AWQ 26.1–31.2 s, 4B BF16 28.9 s | 4B 11–14 s, 8B 27–28 s |
| GPU memory (with ~0.75 GB for the display), at 1 / 4 / 8 / 16 / 32 | 4B Q4 4.0 / 5.8 / 8.0 / 12.7 / 8.1 GB; 8B Q4 6.1 / 7.9 / 10.1 / 10.2 / 10.2 GB; 4B Q8 5.8 / 7.5 / 9.8 / 9.8 / 9.8 GB | reserved whatever the load: 13.4–13.5 GB at 0.8 (peak 13.7–13.8), 14.3 GB at 0.85 (peak 14.6) | 4B 3.8 / 5.6 / 7.9 / 12.5 / 7.9 GB; 8B 5.9 / – / 10.0 / – / 10.0 GB |
| GPU busy under load | 86–91 % at 1, 58–63 % at 32 | 96–99 % | 92–95 % at 1, 76–80 % at 32 |
| Installed | binary and libraries 97 MB + CUDA runtime ≈ 0.64 GB | Python environment 9.2 GB, Linux only | release zip 37.5 MB (105 MB unpacked) + the driver's Vulkan |

The Vulkan start times include reading the model from the WSL file share, so they do not compare with CUDA.

## 4. Corrections made during the runs

1. **llama-server's default host prompt cache stalled every slot.** With the default `--cache-ram` (8192 MiB), all
   slots stopped while a finished request's KV was saved to host RAM (`making room for prompt cache entry`,
   `tg_3s = 0.30 t/s`): 4B at 32 fell to 295 tok/s with the GPU 9 % busy, and 4B at 1 gave 162 tok/s (TTFT
   116 ms). Random prompts gain nothing from it, so every llama-server number above is with `--cache-ram 0`.
2. llama-server closed keep-alive connections after a few requests (`ServerDisconnectedError`, 3/32 at 8, 15/128
   at 32). The client was wrapped to open a new connection per request, and every engine was measured with it;
   no failure afterwards.
3. The client undercounted llama-server's tokens (usage arrives with the last text chunk); the server log shows
   256 tokens per request, so throughput is completed requests × 256 / time for every engine.
4. A tokenizer-mismatch warning from llama-server's `/tokenize` format did not change the prompts (512 tokens in
   the server log).
5. vLLM's second run with the same seed hit its prefix cache (TTFT 14 ms); it was rerun with seed 2. The warm-up
   requests share the first request's prompt, so one request per run gets a cache hit with every engine.
6. `--gpu-memory-utilization 0.9` was not used (that machine keeps a 16 GB card under 14 GB); 0.85 went about
   250 MiB over that, so the performance numbers are at 0.8, which left enough KV space here. No OOM.
7. The Windows Vulkan build ran unsigned under Smart App Control; its device list showed the RTX 5070 Ti and the
   Intel integrated GPU, and memory and utilisation show the model on the RTX. The WSL client reached it through
   a local relay (127.0.0.1 to 127.0.0.1, about 1.5 ms per connection).
8. Two resident model servers of that machine were stopped with SIGTERM before part 1 (12,202 → 722 MiB); they
   were not running at part 2.

## Not checked

Output quality per format; `--gpu-memory-utilization 0.9`; 8B Q8_0; Vulkan 8B at 4 and 16; Vulkan start from a
local Windows disk; vLLM FP8; 2 concurrent requests.

## Reading

- One user: the two are close (vLLM +4 to +12 %, slightly shorter TTFT).
- vLLM leads clearly from 4 users (1.3–1.4×) and by far from 8 (1.5–1.7×; 1.8–2.0× at 16, 2.5–3.2× at 32). At 32
  it keeps 58–85 tok/s per request, llama-server falls to 23–26 with more than twice the p99 TTFT.
- vLLM's costs: 24–31 s to start warm, 52–116 s cold (llama-server 1–3 s); 13.5 GB or more of GPU memory
  reserved whatever the load (no second model on the card; llama-server takes 4–10 GB as needed); 9.2 GB installed
  (llama-server 0.64 GB with CUDA, about 0.1 GB with Vulkan); Linux only.

So `llama-server` stays aiboot's engine for one PC and a few users; vLLM is a candidate for an optional NVIDIA image
for many users at once. For aiboot's own server, the `--cache-ram` finding is worth checking on the llama.cpp
version in the images.
