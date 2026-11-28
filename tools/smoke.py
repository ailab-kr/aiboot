#!/usr/bin/env python3
"""smoke: one check for every aiboot target.

    smoke.py [--url http://127.0.0.1:8080] [--wait 60] [--api-key KEY] [--ko] [--strict] [--json]

Works the same against the macOS service, an image booted in QEMU (through
the forwarded port) and a machine on the network. Standard library only.

It checks the contract in docs/contract.md:
  1. GET /health answers 200 (with --wait: polls for that many seconds and
     reports how long it took from the start of this script);
  2. GET /v1/models lists at least one model;
  3. POST /v1/chat/completions returns a non-empty answer.
It also reports what the server says about itself (context size, generation
speed) when the server is llama.cpp's.

--ko asks one Korean question (the capital of Korea) and reports whether the
answer contains "서울". That line is a hint about the model, not part of the
result: a small model can fail it on a perfectly working target.

Other lines of the contract are reported as warnings (a model id that is a
path or ends in ".gguf"): the target works, but does not follow the contract
yet. --strict makes a warning a failure.

Exit status: 0 when the three checks pass (and, with --strict, there is no
warning), 1 otherwise. --json prints one JSON object instead of the lines.
"""
import argparse
import json
import sys
import time
import urllib.error
import urllib.request


def call(url, key, body=None, timeout=10.0):
    req = urllib.request.Request(url, data=None if body is None else json.dumps(body).encode())
    if body is not None:
        req.add_header("Content-Type", "application/json")
    if key:
        req.add_header("Authorization", f"Bearer {key}")
    with urllib.request.urlopen(req, timeout=timeout) as f:
        return f.status, json.loads(f.read().decode() or "null")


def chat(base, key, text, max_tokens, timeout):
    body = {"messages": [{"role": "user", "content": text}], "max_tokens": max_tokens, "temperature": 0,
            # llama.cpp: no reasoning block for models that have one; other servers ignore it
            "chat_template_kwargs": {"enable_thinking": False}}
    start = time.time()
    _, r = call(base + "/v1/chat/completions", key, body, timeout)
    msg = (r.get("choices") or [{}])[0].get("message", {})
    return (msg.get("content") or "").strip(), time.time() - start, r


def main(argv) -> int:
    ap = argparse.ArgumentParser(description="Check one aiboot target.")
    ap.add_argument("--url", default="http://127.0.0.1:8080")
    ap.add_argument("--wait", type=float, default=0.0, help="seconds to wait for /health")
    ap.add_argument("--api-key", default="")
    ap.add_argument("--ko", action="store_true", help="also ask one Korean question")
    ap.add_argument("--strict", action="store_true", help="contract warnings fail the check")
    ap.add_argument("--timeout", type=float, default=300.0, help="seconds for one chat request")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args(argv)
    base = a.url.rstrip("/")
    out = {"url": base, "health": False, "models": [], "chat": False, "warnings": []}
    start = time.time()

    while True:
        try:
            status, _ = call(base + "/health", a.api_key, timeout=2.0)
            if status == 200:
                out["health"] = True
                out["health_seconds"] = round(time.time() - start, 2)
                break
        except (OSError, ValueError):
            pass
        if time.time() - start >= a.wait:
            break
        time.sleep(0.1)

    if out["health"]:
        try:
            _, r = call(base + "/v1/models", a.api_key)
            out["models"] = [m.get("id", "") for m in (r or {}).get("data", [])]
            for mid in out["models"]:   # contract 1: a short name, never a path
                if "/" in mid or "\\" in mid or mid.lower().endswith(".gguf"):
                    out["warnings"].append(f"model id '{mid}' is not a short name (contract 1: use --alias)")
        except (OSError, ValueError) as e:
            out["models_error"] = str(e)
        try:   # llama.cpp only
            _, r = call(base + "/props", a.api_key)
            n_ctx = ((r or {}).get("default_generation_settings") or {}).get("n_ctx")
            if n_ctx:
                out["context"] = n_ctx
        except (OSError, ValueError):
            pass
        try:
            text, took, r = chat(base, a.api_key, "Say hello in one short sentence.", 32, a.timeout)
            out["chat"] = bool(text)
            out["chat_seconds"] = round(took, 2)
            out["reply"] = text[:200]
            t = r.get("timings") or {}
            if "predicted_per_second" in t:
                out["generation_tok_s"] = round(t["predicted_per_second"], 1)
            if "prompt_per_second" in t:
                out["prompt_tok_s"] = round(t["prompt_per_second"], 1)
        except (OSError, ValueError, KeyError) as e:
            out["chat_error"] = str(e)
        if a.ko and out["chat"]:
            try:
                text, _, _ = chat(base, a.api_key, "대한민국의 수도는 어디인가요? 한 단어로 답하세요.", 32, a.timeout)
                out["ko_reply"] = text[:200]
                out["ko_hint"] = "서울" in text
            except (OSError, ValueError, KeyError) as e:
                out["ko_error"] = str(e)

    out["pass"] = bool(out["health"] and out["models"] and out["chat"] and not (a.strict and out["warnings"]))
    if a.json:
        print(json.dumps(out, ensure_ascii=False))
    else:
        for k, v in out.items():
            if k != "pass":
                print(f"{k}: {v}")
        print("PASS" if out["pass"] else "FAIL")
    return 0 if out["pass"] else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
