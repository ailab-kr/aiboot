# macOS host

Apple silicon Macs do not boot a custom Linux image here (Asahi support for
the M3 was not checked). The same API is served by llama.cpp's
`llama-server` with Metal, started as a launchd user agent.

## Use

    ./aiboot-macos.sh install --server <llama-server> --model <model.gguf> [--port 8080] [--ctx 8192]
    python3 ../../tools/smoke.py --url http://127.0.0.1:8080 --wait 30
    ./aiboot-macos.sh status
    ./aiboot-macos.sh uninstall

- `install` writes `~/Library/LaunchAgents/kr.ailab.aiboot.llama-server.plist`
  and starts the agent. It starts again at every login until `uninstall`.
- The server listens on 127.0.0.1 only, with one slot (`-np 1`) and the
  context size given (`-c`). The model is listed under its file name without
  `.gguf`, not under its path.
- Logs: `~/Library/Logs/aiboot`. `uninstall` keeps them.
- No administrator rights are needed, and nothing outside the user's
  Library folder is written.

`measure_launchd.py` times registration to `/health` several times and
leaves nothing registered.

## Measured

MacBook Air M3 (16 GB, macOS 15.5), llama.cpp 0fb8f15, Qwen3-0.6B Q8_0:

- install to `/health` 200: 0.43–1.17 s with the file cache warm, 3.6 s the
  first time after the build. Logout and login was not timed.
- Memory with `-c 8192 -np 1`: physical footprint 1,011 MB, resident size
  1,642 MB. With the server defaults (4 slots, context 40,960 each): about
  5.3 GB resident.
- `llama-bench -p 512 -n 128`: Metal 2,526 / 111 tok/s (prompt / generation),
  CPU 787 / 94.

## Not verified

- A model larger than 0.6B on this path, and how much memory it takes.
- Start at login after a real logout or reboot.
- What happens when the port is already taken (the agent is not restarted:
  `KeepAlive` is off).

OpenCuda on macOS: llama.cpp builds and runs through OpenCuda's CPU path
(0.27 tok/s generation). There is no Metal target yet. A second route
(Metal code from LLVM IR) compiles 603 of llama.cpp's kernels but has not
run any; see `docs/results/2026-11-28.md`.
