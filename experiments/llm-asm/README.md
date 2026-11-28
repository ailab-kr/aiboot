# llm.asm: an LLM with no operating system

[llm.asm](https://github.com/alesha-pro/llm.asm) (Alexey Fateev, MIT,
commit 48feccb) boots a 24 KB kernel straight into Qwen3-0.6B inference on
the CPU. It is where this project started. No llm.asm source is copied here.

## What we reproduced (2026-11-27 to 28)

- Sizes match the README: inference binary 14,712 B, OS kernel 24,252 B,
  model file 643,469,504 B.
- It boots and chats: 72.8 ms boot under KVM (nested in WSL2) on the mini PC; about 0.1 s
  under emulation on an Apple M3 (speed under emulation is not meaningful).
- Generation speed against llama.cpp on the CPU, same model:

| Machine | Threads | llm.asm (FAST_Q8=1) | llama.cpp | Ratio |
|---|---|---|---|---|
| workstation (24 cores) | 1 / 4 / 8 / 16 | 32.2 / 64.8 / 85.5 / 93.1 | 20.8 / 48.4 / 60.8 / 81.5 | 1.54 / 1.34 / 1.41 / 1.14 |
| mini PC (8 cores) | 1 / 4 / 8 / 16 | 48.4 / 78.3 / 76.3 / 57.5 | 38.2 / 72.6 / 74.6 / 56.0 | 1.27 / 1.08 / 1.02 / 1.03 |

The README's "+18–36%" held on the workstation and, on the mini PC, only
with one thread.

## What we found

- Prompts longer than 8,192 bytes are cut without a warning
  (`shared/tokenizer.asm`).
- The tokenizer differs from the reference on runs of spaces (4 of 12 test
  sentences on the workstation; 2 of 9 against llama.cpp on the mini PC,
  indented code and repeated spaces): BPE runs without the
  regular-expression pre-split. Korean, English, Russian, Japanese, numbers
  and contractions matched.
- Long prompts are slow: about 79–110 tok/s prefill against about 470–530
  for llama.cpp on the same machine (roughly 6×; lengths were 1,345 against
  1,500 tokens, so the factor is approximate).
- FAST_Q8=1 quantises activations to 8 bits. Against PyTorch FP32 the first
  31 of 53 tokens matched; the README's 64/64 was not reproduced.
  FAST_Q8=0 matched the Python reference 52/52.

## Why aiboot does not build on it

It is CPU-only and tied to one 0.6B model. In our Korean check that model
answered 3 of 4 questions wrong; 1.7B and larger were usable, and those need
a GPU, which needs a driver, which needs an operating system.

None of the findings above has been reported upstream yet.
