#!/usr/bin/env python3
"""Run the 36-layer INT8-KV decode skeleton and compare with the host reference."""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "host"))

import dataflow  # noqa: E402
import hb_full  # noqa: E402
from hb_format import qwen3_8b  # noqa: E402
from hb_gguf import GGUFReader  # noqa: E402
from token_loop import run_decode  # noqa: E402


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--layer-root", default="build/repro/hummingbird/m2")
    ap.add_argument("--gguf", default="build/qwen3-8b/dl/q8_0/Qwen3-8B-Q8_0.gguf")
    ap.add_argument("--tokens", default="151643,151644")
    ap.add_argument("--layers", type=int, default=36)
    ap.add_argument("--ctx", type=int, default=8)
    ap.add_argument("--lm-head", default="w4", choices=["w4", "q8"])
    ap.add_argument(
        "--reference", default="build/repro/hummingbird/m2/logits_gguf_2tok.npz"
    )
    ap.add_argument(
        "--out", default="build/repro/hummingbird/baremetal/decode_2tok.json"
    )
    args = ap.parse_args()

    tokens = [int(t) for t in args.tokens.split(",") if t.strip()]
    cfg = qwen3_8b()
    r = GGUFReader(ROOT / args.gguf)
    t0 = time.perf_counter()
    logits, cache, events = run_decode(
        ROOT / args.layer_root, r, tokens, cfg, args.ctx, args.layers, args.lm_head
    )
    seconds = time.perf_counter() - t0

    report = {
        "layers": args.layers,
        "tokens": tokens,
        "ctx": args.ctx,
        "lm_head": args.lm_head,
        "seconds": round(seconds, 3),
        "kv_len": int(cache.length),
        "kv_bytes": int(cache.nbytes()),
        "logits_finite": bool(np.isfinite(logits).all()),
        "events": events,
        "budget": dataflow.budget(cfg, args.layers, cfg.context),
    }
    ref_path = ROOT / args.reference
    if ref_path.exists() and args.layers == cfg.layers:
        ref = np.load(ref_path)["w4"]
        if ref.shape == logits.shape:
            if logits.ndim == 2:
                report["reference"] = [
                    hb_full.compare(logits[i], ref[i]) for i in range(logits.shape[0])
                ]
            else:
                report["reference"] = hb_full.compare(logits, ref)
    print(json.dumps(report, indent=2))
    out = ROOT / args.out
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(report, indent=2), encoding="utf-8")
    return 0 if report["logits_finite"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
