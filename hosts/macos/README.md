# macOS host

Apple silicon Macs do not boot a custom Linux image here (Asahi support for
the M3 was not checked). The same API is served by llama.cpp's
`llama-server` with Metal, started as a launchd user agent.

- `aiboot.llama-server.plist.template`: the agent. Replace `@SERVER@`,
  `@MODEL@` and `@LOGDIR@` with absolute paths. It listens on 127.0.0.1 only.
- `measure_launchd.py`: registers the agent, times `/health`, unregisters,
  and removes the plist.

Measured on a MacBook Air M3 (16 GB, macOS 15.5), llama.cpp 0fb8f15,
Qwen3-0.6B Q8_0:

- `launchctl bootstrap` to `/health` 200: 3.6 s the first time, about 1.0 s
  afterwards. Logout and login was not timed.
- First chat answer after `/health`: 0.25 s (48 tokens max).
- With the server defaults (4 slots, context 40,960 per slot) resident
  memory was about 5.3 GB. The template sets `-c 8192 -np 1`: with those
  values `measure_launchd.py` gave 0.67 s and 0.47 s (file cache warm);
  memory with them has not been measured.

OpenCuda on macOS: llama.cpp builds and runs through OpenCuda's CPU path
(0.27 tok/s generation). There is no Metal target yet. A second route
(Metal code from LLVM IR) compiles 603 of llama.cpp's kernels but has not
run any; see `docs/results/2026-11-28.md`.
