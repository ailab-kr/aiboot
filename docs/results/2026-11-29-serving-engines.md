# Serving engines on one RTX 5070 Ti: llama-server and vLLM, 2026-11-29

Part 1 (the fast set). Measured by the workstation session on 2026-11-29, 18:45–19:19 KST, on one RTX 5070 Ti
16 GB; the values are what it reported, not checked on a second machine. Part 2 (Q8_0, BF16, the Windows Vulkan
build, 4 and 16 concurrent requests) is planned for 2026-11-30 and is not here yet.

Why: aiboot serves one model over the OpenAI-compatible API. `llama-server` is the engine of every image; the
question was from how many users at once vLLM is worth its costs on an NVIDIA GPU.

## Conditions

- Input 512, output 256 tokens (`ignore_eos`), context 4096 per sequence.
- One client for both engines: `vllm bench serve` (random dataset, OpenAI `/v1/completions`), requests =
  concurrency × 4 (at least 8). Two runs per setting; values are the mean ± half the range.
- **The formats differ:** GGUF Q4_K_M for llama-server, AWQ 4-bit (Qwen's own) for vLLM. Both are about 4 bits a
  weight but quantized differently; output quality was not compared.
- llama.cpp 3c809f4 (b12004), CUDA build; vLLM 0.34.0, torch 2.14.0 (CUDA 13.0), triton 3.8.0, flashinfer 0.7.3,
  transformers 5.22.2; driver KMD 610.88 / CUDA UMD 13.3; WSL2 kernel 6.18.58.1, Ubuntu 24.04.
- No other GPU work during the runs (checked before and after each); two resident model servers of that machine
  were stopped first (GPU memory 12,202 → 722 MiB, the rest is the display).

## Throughput and latency

| Engine | Model | Concurrent | Output tok/s | Per request tok/s | TTFT median ms | TTFT p99 ms | ITL median ms |
|---|---|---:|---:|---:|---:|---:|---:|
| llama-server | Qwen3-4B Q4_K_M | 1 | 192 ± 2 | 201 | 53 | 64 | 5.0 |
| vLLM | Qwen3-4B AWQ | 1 | 216 ± 3 | 224 | 48 | 51 | 4.5 |
| llama-server | Qwen3-4B Q4_K_M | 8 | 746 ± 6 | 105 | 291 ± 13 | 454 | 8.9 |
| vLLM | Qwen3-4B AWQ | 8 | 1,255 ± 12 | 181 | 172 | 344 | 5.3 |
| llama-server | Qwen3-4B Q4_K_M | 32 | 776 ± 8 | 26 | 734 ± 24 | 2,997 ± 498 | 26.3 |
| vLLM | Qwen3-4B AWQ | 32 | 2,488 ± 22 | 85 | 494 ± 10 | 1,349 | 8.7 |
| llama-server | Qwen3-8B Q4_K_M | 1 | 131 ± 1 | 136 | 89 | 95 ± 5 | 7.3 |
| vLLM | Qwen3-8B AWQ | 1 | 136 ± 0 | 141 | 82 | 83 | 7.1 |
| llama-server | Qwen3-8B Q4_K_M | 8 | 558 ± 2 | 80 | 477 ± 12 | 717 ± 34 | 11.5 |
| vLLM | Qwen3-8B AWQ | 8 | 815 ± 1 | 122 | 355 ± 36 | 628 | 7.9 |
| llama-server | Qwen3-8B Q4_K_M | 32 | 671 ± 10 | 23 | 881 ± 44 | 3,891 ± 471 | 29.9 |
| vLLM | Qwen3-8B AWQ | 32 | 1,672 ± 0 | 58 | 868 | 2,502 | 11.6 |

vLLM / llama-server output throughput at 1 / 8 / 32 concurrent requests: 4B 1.12× / 1.68× / 3.2×,
8B 1.04× / 1.46× / 2.5×. No failed request after the client fix below.

## Start, memory, size

| | llama-server (CUDA) | vLLM 0.34.0 |
|---|---|---|
| Start to `/health`, first | 2.0 s (4B), 2.6 s (8B); the files may have been in the page cache | 131.7 s (4B; empty compile cache, the machine's first vLLM run), 49.0 s (8B) |
| Start to `/health`, later | 1.0–2.5 s | 25–29 s |
| GPU memory (with ~720 MiB display) | 4B 4.0 / 8.0 / 8.1 GB, 8B 6.1 / 10.1 / 10.2 GB at 1 / 8 / 32 | reserved whatever the load: 13.5 GB at `--gpu-memory-utilization 0.8` (peak 13.7), 14.3 GB at 0.85 (peak 14.6) |
| GPU busy under load | 4B 86 / 79 / 58 %, 8B 91 / 83 / 63 % | 97–99 % |
| Installed size | 97 MB binary + CUDA libraries ≈ 0.64 GB | 9.2 GB (Python environment; Linux only) |

## Corrections made during the runs

1. llama-server's default host prompt cache (`--cache-ram`, 8192 MiB) stalled every slot while saving KV at the end
   of a request (`making room for prompt cache entry`): 4B at 32 concurrent fell to 295 tok/s with the GPU 9 % busy.
   Random prompts gain nothing from it, so every llama-server number above is with `-cram 0` (4B at 1 concurrent
   also went from 162 to 192 tok/s, TTFT 116 → 53 ms).
2. llama-server at 32 concurrent used a shared KV pool (`-np 32 -kvu -c 32768`): `-c 4096×32` needs 18 GB of F16 KV
   cache. At 1 and 8, `-c 4096×np`.
3. llama-server closed keep-alive connections after a few requests (`ServerDisconnectedError`, 3/32 at 8, 15/128 at
   32). The client was wrapped to open a new connection per request and **both engines were measured again** with it.
4. The client undercounted llama-server's tokens (usage arrives with the last text chunk); the server log shows
   256 tokens per request, so throughput for both engines is completed requests × 256 / elapsed time.
5. A tokenizer-mismatch warning from llama-server's `/tokenize` format did not change the prompts (512 tokens in the
   server log).
6. vLLM's second run with the same seed hit its prefix cache (TTFT 14 ms); it was rerun with another seed. The two
   warm-up requests share the first request's prompt, so one request per run gets a cache hit with both engines.
7. `--gpu-memory-utilization 0.9` was not used (that machine keeps a 16 GB card under 14 GB); performance at 0.8,
   start time at 0.85.

## Reading

- With one user the two are close (vLLM +4 to +12 %).
- With 8 users vLLM gives 1.5–1.7×, with 32 users 2.5–3.2×, and a lower p99 TTFT.
- Its costs: 25–29 s to start (up to about 2 minutes with an empty compile cache), 13.5–14.3 GB of GPU memory
  reserved whatever the load (no second model on the card), 9.2 GB installed, Linux only.

So `llama-server` stays aiboot's engine for one PC and a few users; vLLM is a candidate for an optional NVIDIA image
for many users at once. Not done: concurrency 2–4 (where the gap starts), quality of the two formats, an idle
page cache for llama-server's first start.
