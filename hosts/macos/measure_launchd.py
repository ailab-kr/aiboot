#!/usr/bin/env python3
"""Time a llama-server launchd user agent from registration to /health.

    measure_launchd.py --server <llama-server> --model <model.gguf> [--runs 3]

Fills the plist template next to this script, registers it for the current
user, polls http://127.0.0.1:18080/health, unregisters, and deletes the
plist. Nothing stays registered when it exits, also on errors.
"""
import argparse
import os
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

LABEL = "kr.ailab.aiboot.llama-server"
URL = "http://127.0.0.1:18080/health"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--server", required=True)
    ap.add_argument("--model", required=True)
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--timeout", type=float, default=60.0)
    a = ap.parse_args()
    here = Path(__file__).resolve().parent
    logdir = tempfile.mkdtemp(prefix="aiboot-")
    text = (here / "aiboot.llama-server.plist.template").read_text()
    for key, value in (("@SERVER@", os.path.abspath(a.server)), ("@MODEL@", os.path.abspath(a.model)),
                       ("@LOGDIR@", logdir), ("@PORT@", "18080"), ("@CTX@", "8192"),
                       ("@ALIAS@", Path(a.model).stem)):
        text = text.replace(key, value)
    plist = Path.home() / "Library" / "LaunchAgents" / f"{LABEL}.plist"
    domain = f"gui/{os.getuid()}"
    times = []
    try:
        plist.write_text(text)
        for _ in range(a.runs):
            start = time.time()
            r = subprocess.run(["launchctl", "bootstrap", domain, str(plist)],
                               capture_output=True, text=True)
            if r.returncode:
                print(f"launchctl bootstrap failed: {r.stderr.strip()}", file=sys.stderr)
                return 1
            took = None
            while time.time() - start < a.timeout:
                try:
                    with urllib.request.urlopen(URL, timeout=0.5) as f:
                        if f.status == 200:
                            took = time.time() - start
                            break
                except OSError:
                    pass
                time.sleep(0.02)
            times.append(took)
            subprocess.run(["launchctl", "bootout", f"{domain}/{LABEL}"], capture_output=True)
            time.sleep(2)
    finally:
        subprocess.run(["launchctl", "bootout", f"{domain}/{LABEL}"], capture_output=True)
        if plist.exists():
            plist.unlink()
    print("seconds to /health:", ", ".join("timeout" if t is None else f"{t:.2f}" for t in times))
    print("logs:", logdir)
    return 0 if all(t is not None for t in times) else 1


if __name__ == "__main__":
    sys.exit(main())
