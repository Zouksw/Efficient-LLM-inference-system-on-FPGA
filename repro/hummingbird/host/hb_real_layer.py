#!/usr/bin/env python3
"""Run one real Qwen3-8B layer from packed W4 tensors.

This is the M1 bridge between the tiny host harness and the full token loop:
all seven projections are the real layer-0 W4 tensors, while attention uses a
single KV position (so softmax over one score is exact). It exercises the same
W4Tensor.linear path the VPU models, including q/k per-head RMSNorm, GQA, RoPE,
SwiGLU and the residual adds.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np

from hb_decode import rmsnorm, rope, silu
from hb_format import W4Tensor, qwen3_8b


def load_w4(path: Path) -> W4Tensor:
    z = np.load(path)
    return W4Tensor(z["q"], z["scales"], int(z["k"]), int(z["group"]))


def load_layer(d: Path):
    w = {}
    for name in (
        "attn_q",
        "attn_k",
        "attn_v",
        "attn_output",
        "ffn_gate",
        "ffn_up",
        "ffn_down",
    ):
        w[name] = load_w4(d / f"{name}.weight.w4.npz")
    for name in ("attn_norm", "ffn_norm", "attn_q_norm", "attn_k_norm"):
        w[name] = np.load(d / f"{name}.weight.npy").astype(np.float32)
    return w


def forward_layer(w, x: np.ndarray, cfg=qwen3_8b()) -> np.ndarray:
    x = np.asarray(x, dtype=np.float32)
    h = rmsnorm(x, cfg.eps) * w["attn_norm"]
    q = w["attn_q"].linear(h).reshape(cfg.q_heads, cfg.head_dim)
    k = w["attn_k"].linear(h).reshape(cfg.kv_heads, cfg.head_dim)
    v = w["attn_v"].linear(h).reshape(cfg.kv_heads, cfg.head_dim)
    q = np.stack(
        [rmsnorm(q[i], cfg.eps) * w["attn_q_norm"] for i in range(cfg.q_heads)]
    )
    k = np.stack(
        [rmsnorm(k[i], cfg.eps) * w["attn_k_norm"] for i in range(cfg.kv_heads)]
    )
    q = np.stack([rope(q[i], 0, cfg.rope_theta) for i in range(cfg.q_heads)])
    k = np.stack([rope(k[i], 0, cfg.rope_theta) for i in range(cfg.kv_heads)])
    # One KV position: softmax([q·k]) == 1, so context is v for each group.
    group = cfg.q_heads // cfg.kv_heads
    ctx = np.concatenate(
        [np.repeat(v[h : h + 1], group, axis=0) for h in range(cfg.kv_heads)]
    )
    attn = w["attn_output"].linear(ctx.reshape(-1))
    x = x + attn
    h = rmsnorm(x, cfg.eps) * w["ffn_norm"]
    gate = w["ffn_gate"].linear(h)
    up = w["ffn_up"].linear(h)
    x = x + w["ffn_down"].linear(silu(gate) * up)
    return x


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--layer-dir", default="build/repro/hummingbird/m1/layer0")
    ap.add_argument("--seed", type=int, default=20261128)
    args = ap.parse_args()
    cfg = qwen3_8b()
    w = load_layer(Path(args.layer_dir))
    x = np.random.default_rng(args.seed).standard_normal(cfg.hidden).astype(np.float32)
    y = forward_layer(w, x, cfg)
    out = {
        "layer_dir": args.layer_dir,
        "shape": list(y.shape),
        "finite": bool(np.isfinite(y).all()),
        "mean_abs": float(np.abs(y).mean()),
        "max_abs": float(np.abs(y).max()),
        "checksum": float(y.astype(np.float64).sum()),
        "input_norm": float(np.linalg.norm(x)),
        "output_norm": float(np.linalg.norm(y)),
    }
    print(json.dumps(out, ensure_ascii=False))
    return 0 if out["finite"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
