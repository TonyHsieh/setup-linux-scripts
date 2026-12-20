#!/usr/bin/env python3
"""
bench-llm.py — Apples-to-apples streaming benchmark for local OpenAI-compatible
LLM servers (llama.cpp, Strata, Ollama).

Uses Python stdlib only (no third-party packages).
Measures:
  - TTFT (Time to First Token, ms)
  - Prefill speed (prompt tokens/sec)
  - Decode speed (generation tokens/sec)
  - Peak GPU VRAM via nvidia-smi (flags WSL2 shared-VRAM spill risk)
"""

from __future__ import annotations

import argparse
import json
import os
import statistics
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any


SHORT_PROMPT = (
    "Explain in clear, concise technical prose how Mixture-of-Experts (MoE) "
    "routing works in modern transformer LLMs, why VRAM bandwidth dominates "
    "token generation latency on consumer GPUs, and how an LRU expert cache "
    "reduces PCIe transfer overhead. Use bullet points."
)


def build_long_prompt(target_chars: int = 16000) -> str:
    """Build a realistic ~4K-token coding context prompt from local repo files."""
    repo_root = Path(__file__).resolve().parent.parent
    candidates = [
        repo_root / "local-services" / "docker-compose.yml",
        repo_root / "bootstrap.sh",
    ]
    chunks: list[str] = []
    total = 0
    for path in candidates:
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        remaining = target_chars - total
        if remaining <= 0:
            break
        snippet = text[:remaining]
        chunks.append(f"### File: {path.name}\n```\n{snippet}\n```")
        total += len(snippet)

    if not chunks:
        # Fallback deterministic ~4K-token filler if run outside repo
        chunks.append(("def compute_expert_route(x, gate, k=8): return topk(x @ gate, k)\n") * 250)

    context_blob = "\n\n".join(chunks)
    return (
        "You are a senior systems engineer reviewing the following infrastructure "
        "configuration. List the 5 most important architectural invariants and any "
        "potential failure modes in concise bullet points.\n\n"
        f"{context_blob}"
    )


def query_nvidia_smi() -> tuple[str, int, int] | None:
    """Return (gpu_name, used_mib, total_mib) or None if nvidia-smi is unavailable."""
    try:
        out = subprocess.check_output(
            [
                "nvidia-smi",
                "--query-gpu=name,memory.used,memory.total",
                "--format=csv,noheader,nounits",
            ],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=5,
        ).strip()
        if not out:
            return None
        first_line = out.splitlines()[0]
        parts = [p.strip() for p in first_line.split(",")]
        return parts[0], int(parts[1]), int(parts[2])
    except Exception:
        return None


def http_headers(api_key: str | None) -> dict[str, str]:
    headers = {"Content-Type": "application/json", "Accept": "text/event-stream"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"
    return headers


def discover_model(base_url: str, api_key: str | None) -> str:
    url = f"{base_url.rstrip('/')}/models"
    req = urllib.request.Request(url, headers=http_headers(api_key))
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        raise SystemExit(
            f"❌ GET {url} failed with HTTP {exc.code}. "
            f"(If benchmarking Strata, pass --api-key or run via 'jl bench-llm'.)"
        )
    except Exception as exc:
        raise SystemExit(f"❌ Could not reach {url}: {exc}")

    models = data.get("data") or []
    if not models:
        raise SystemExit(f"❌ No models returned by {url}.")
    return str(models[0].get("id") or "default")


def run_streaming_request(
    base_url: str,
    model: str,
    prompt: str,
    max_tokens: int,
    api_key: str | None,
    timeout: int,
) -> dict[str, Any]:
    url = f"{base_url.rstrip('/')}/chat/completions"
    payload = {
        "model": model,
        "messages": [{"role": "user", "content": prompt}],
        "max_tokens": max_tokens,
        "temperature": 0.0,
        "stream": True,
        "stream_options": {"include_usage": True},
    }
    body = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(url, data=body, headers=http_headers(api_key), method="POST")

    t_start = time.perf_counter()
    t_first: float | None = None
    chunks_with_text = 0
    usage: dict[str, Any] = {}
    timings: dict[str, Any] = {}

    with urllib.request.urlopen(req, timeout=timeout) as resp:
        for raw_line in resp:
            line = raw_line.decode("utf-8", errors="replace").strip()
            if not line or not line.startswith("data:"):
                continue
            data_str = line[5:].strip()
            if data_str == "[DONE]":
                break
            try:
                event = json.loads(data_str)
            except json.JSONDecodeError:
                continue

            if "usage" in event and isinstance(event["usage"], dict):
                usage = event["usage"]
            if "timings" in event and isinstance(event["timings"], dict):
                timings = event["timings"]

            choices = event.get("choices") or []
            if choices:
                delta = choices[0].get("delta") or {}
                piece = delta.get("content") or delta.get("reasoning_content") or ""
                if piece:
                    if t_first is None:
                        t_first = time.perf_counter()
                    chunks_with_text += 1

    t_end = time.perf_counter()
    if t_first is None:
        t_first = t_end

    ttft_s = max(t_first - t_start, 1e-6)
    decode_s = max(t_end - t_first, 1e-6)
    total_s = max(t_end - t_start, 1e-6)

    prompt_tokens = int(
        usage.get("prompt_tokens")
        or timings.get("prompt_n")
        or max(len(prompt) // 4, 1)
    )
    completion_tokens = int(
        usage.get("completion_tokens")
        or timings.get("predicted_n")
        or max(chunks_with_text, 1)
    )

    # Prefer server-reported timings when present; fall back to client wall-clock
    pp_tps = float(timings.get("prompt_per_second") or (prompt_tokens / ttft_s))
    tg_tps = float(
        timings.get("predicted_per_second")
        or (max(completion_tokens - 1, 1) / decode_s if completion_tokens > 1 else completion_tokens / total_s)
    )

    gpu = query_nvidia_smi()
    return {
        "ttft_ms": ttft_s * 1000.0,
        "pp_tps": pp_tps,
        "tg_tps": tg_tps,
        "prompt_tokens": prompt_tokens,
        "completion_tokens": completion_tokens,
        "total_s": total_s,
        "vram_used_mib": gpu[1] if gpu else 0,
        "vram_total_mib": gpu[2] if gpu else 0,
    }


def benchmark_scenario(
    name: str,
    base_url: str,
    model: str,
    prompt: str,
    max_tokens: int,
    warmup: int,
    runs: int,
    api_key: str | None,
    timeout: int,
) -> dict[str, Any]:
    print(f"\n==> Scenario: {name} (warmup={warmup}, timed_runs={runs}, max_tokens={max_tokens})")
    for w in range(warmup):
        res = run_streaming_request(base_url, model, prompt, max_tokens, api_key, timeout)
        print(
            f"   [warmup {w + 1}/{warmup}] TTFT={res['ttft_ms']:.0f}ms | "
            f"pp={res['pp_tps']:.1f} tok/s ({res['prompt_tokens']} tok) | "
            f"tg={res['tg_tps']:.1f} tok/s ({res['completion_tokens']} tok)"
        )

    samples: list[dict[str, Any]] = []
    for r in range(runs):
        res = run_streaming_request(base_url, model, prompt, max_tokens, api_key, timeout)
        samples.append(res)
        print(
            f"   [run    {r + 1}/{runs}] TTFT={res['ttft_ms']:.0f}ms | "
            f"pp={res['pp_tps']:.1f} tok/s ({res['prompt_tokens']} tok) | "
            f"tg={res['tg_tps']:.1f} tok/s ({res['completion_tokens']} tok)"
        )

    return {
        "name": name,
        "prompt_tokens": int(statistics.mean(s["prompt_tokens"] for s in samples)),
        "completion_tokens": int(statistics.mean(s["completion_tokens"] for s in samples)),
        "ttft_ms": statistics.mean(s["ttft_ms"] for s in samples),
        "pp_tps": statistics.mean(s["pp_tps"] for s in samples),
        "tg_tps": statistics.mean(s["tg_tps"] for s in samples),
        "peak_vram_mib": max(s["vram_used_mib"] for s in samples),
        "total_vram_mib": max(s["vram_total_mib"] for s in samples),
    }


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Benchmark local OpenAI-compatible LLM server (llama.cpp / Strata)."
    )
    parser.add_argument("--url", default=os.environ.get("LLM_BASE_URL", "http://127.0.0.1:8080/v1"))
    parser.add_argument("--model", default=os.environ.get("LLM_MODEL", ""))
    parser.add_argument("--api-key", default=os.environ.get("OPENAI_API_KEY", ""))
    parser.add_argument("--max-tokens", type=int, default=256)
    parser.add_argument("--warmup", type=int, default=1)
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--long-chars", type=int, default=16000, help="Approx chars for ~4K-token prompt")
    parser.add_argument("--short-only", action="store_true", help="Skip long-context prompt scenario")
    parser.add_argument("--timeout", type=int, default=300)
    args = parser.parse_args()

    api_key = args.api_key.strip() or None
    model = args.model.strip() or discover_model(args.url, api_key)
    gpu = query_nvidia_smi()

    print("======================================================================")
    print("🏁 Local LLM MoE Benchmark")
    print("======================================================================")
    print(f"• Endpoint:   {args.url}")
    print(f"• Model:      {model}")
    if gpu:
        print(f"• GPU:        {gpu[0]} ({gpu[1]} / {gpu[2]} MiB VRAM used)")
    print("======================================================================")

    results = [
        benchmark_scenario(
            "Short (~100 tok)",
            args.url,
            model,
            SHORT_PROMPT,
            args.max_tokens,
            args.warmup,
            args.runs,
            api_key,
            args.timeout,
        )
    ]

    if not args.short_only:
        long_prompt = build_long_prompt(args.long_chars)
        results.append(
            benchmark_scenario(
                "Long (~4K tok)",
                args.url,
                model,
                long_prompt,
                args.max_tokens,
                args.warmup,
                args.runs,
                api_key,
                args.timeout,
            )
        )

    print("\n======================================================================")
    print("📊 Summary (Warm Steady-State Averages)")
    print("======================================================================")
    print(f"{'Scenario':<18} | {'Prompt':>7} | {'TTFT':>8} | {'Prefill':>11} | {'Decode':>11} | {'Peak VRAM':>14}")
    print("-" * 82)
    peak_ratio = 0.0
    for r in results:
        vram_str = (
            f"{r['peak_vram_mib']}/{r['total_vram_mib']} MiB"
            if r["total_vram_mib"] > 0
            else "N/A"
        )
        if r["total_vram_mib"] > 0:
            peak_ratio = max(peak_ratio, r["peak_vram_mib"] / r["total_vram_mib"])
        print(
            f"{r['name']:<18} | {r['prompt_tokens']:>7d} | "
            f"{r['ttft_ms']:>6.0f}ms | {r['pp_tps']:>7.1f} t/s | "
            f"{r['tg_tps']:>7.1f} t/s | {vram_str:>14}"
        )
    print("======================================================================")
    if peak_ratio >= 0.95:
        print(
            "⚠️  VRAM utilization >= 95%: on WSL2, spilling into Windows shared GPU memory "
            "can silently halve tok/s. Consider lowering context or MoE cache size."
        )


if __name__ == "__main__":
    main()
