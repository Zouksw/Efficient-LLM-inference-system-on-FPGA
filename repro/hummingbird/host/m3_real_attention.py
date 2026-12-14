#!/usr/bin/env python3
"""M3 vectors: one real Qwen3-8B W4 layer's attention head, two KV positions.

The q/k/v projections use `W4Tensor.linear`, the same INT24 x INT4 integer
contract as the VPU.  They are then quantized to the RTL attention contract:
q is INT24, K/V are INT8, and the dot is shifted before the integer softmax.
The generated expected values are the bit-exact integer reference for
`hb_attention_head`; a float reference is also reported for context.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "rtl"))

import golden  # noqa: E402
from hb_decode import rmsnorm, rope, silu, softmax  # noqa: E402
from hb_format import qwen3_8b  # noqa: E402
from hb_gguf import GGUFReader  # noqa: E402
from hb_real_layer import load_layer  # noqa: E402

DIM = 128
GROUPS = 4
# Scales chosen from the real layer-0 ranges (q max ~10.5, k max ~91,
# v max ~0.096) so INT24/INT8 use their range without saturation.  SHIFT
# cancels Q_SCALE*K_SCALE, leaving integer scores on the float q*k scale.
Q_SCALE = 262144.0
K_SCALE = 1.25
V_SCALE = 1200.0
SHIFT = 18
INT24_MIN = -(1 << 23)
INT24_MAX = (1 << 23) - 1


def head_norm(x: np.ndarray, w: np.ndarray, eps: float) -> np.ndarray:
    return rmsnorm(x, eps) * w


def pre_attn(w, x: np.ndarray, pos: int, cfg):
    h = rmsnorm(x, cfg.eps) * w["attn_norm"]
    q = w["attn_q"].linear(h).reshape(cfg.q_heads, cfg.head_dim)
    k = w["attn_k"].linear(h).reshape(cfg.kv_heads, cfg.head_dim)
    v = w["attn_v"].linear(h).reshape(cfg.kv_heads, cfg.head_dim)
    q = np.stack(
        [head_norm(q[i], w["attn_q_norm"], cfg.eps) for i in range(cfg.q_heads)]
    )
    k = np.stack(
        [head_norm(k[i], w["attn_k_norm"], cfg.eps) for i in range(cfg.kv_heads)]
    )
    q = np.stack([rope(q[i], pos, cfg.rope_theta) for i in range(cfg.q_heads)])
    k = np.stack([rope(k[i], pos, cfg.rope_theta) for i in range(cfg.kv_heads)])
    return q, k, v


def layer_forward(w, x: np.ndarray, pos: int, cache_k: list, cache_v: list, cfg):
    """Full layer for one token with a persistent per-layer K/V list."""
    q, k, v = pre_attn(w, x, pos, cfg)
    cache_k.append(k)
    cache_v.append(v)
    kk = np.stack(cache_k)  # [L, kv_heads, head_dim]
    vv = np.stack(cache_v)
    group = cfg.q_heads // cfg.kv_heads
    ctx = np.empty((cfg.q_heads, cfg.head_dim), dtype=np.float32)
    for qh in range(cfg.q_heads):
        kh = qh // group
        s = q[qh] @ kk[:, kh, :].T / np.sqrt(np.float32(cfg.head_dim))
        p = softmax(s)
        ctx[qh] = p @ vv[:, kh, :]
    x = x + w["attn_output"].linear(ctx.reshape(-1))
    h = rmsnorm(x, cfg.eps) * w["ffn_norm"]
    gate = w["ffn_gate"].linear(h)
    up = w["ffn_up"].linear(h)
    return x + w["ffn_down"].linear(silu(gate) * up)


def quant_q(q: np.ndarray) -> np.ndarray:
    return np.clip(np.rint(q * Q_SCALE), INT24_MIN, INT24_MAX).astype(np.int64)


def quant_i8(x: np.ndarray, scale: float) -> np.ndarray:
    return np.clip(np.rint(x * scale), -128, 127).astype(np.int64)


def integer_attention(qi: np.ndarray, ki: np.ndarray, vi: np.ndarray):
    """qi [G,D] int24, ki/vi [L,D] int8 -> per-group integer scores/p/out."""
    scores = (qi @ ki.T) >> SHIFT
    probs = [golden.softmax(row.tolist()) for row in scores]
    out = np.zeros((GROUPS, DIM), dtype=np.int64)
    for g in range(GROUPS):
        p = np.asarray(probs[g], dtype=np.int64)
        out[g] = (p @ vi) >> 16
    return scores, probs, out


def float_attention(q: np.ndarray, k: np.ndarray, v: np.ndarray):
    k = np.atleast_2d(k)
    v = np.atleast_2d(v)
    s = np.atleast_1d(q @ k.T / np.sqrt(np.float32(DIM)))
    p = softmax(s)
    return p @ v


def err(a: np.ndarray, b: np.ndarray) -> dict:
    aa = a.astype(np.float64).reshape(-1)
    bb = b.astype(np.float64).reshape(-1)
    den = float(np.linalg.norm(aa) * np.linalg.norm(bb))
    return {
        "max_abs": round(float(np.max(np.abs(aa - bb))), 6),
        "mean_abs": round(float(np.mean(np.abs(aa - bb))), 6),
        "cosine": round(float(np.dot(aa, bb) / den), 6) if den else 0.0,
    }


def write_hex(path: Path, values: list[int], width: int) -> None:
    with path.open("w", encoding="ascii") as f:
        for value in values:
            f.write(f"{value & ((1 << (4 * width)) - 1):0{width}x}\n")


def write_case(out: Path, name: str, qi, kidx, vidx, expected) -> None:
    write_hex(out / f"m3_{name}_q.hex", [int(v) for v in qi.reshape(-1)], 6)
    kh = [golden.pack_i8_vec([int(v) for v in row]) for row in kidx]
    vh = [golden.pack_i8_vec([int(v) for v in row]) for row in vidx]
    write_hex(out / f"m3_{name}_k.hex", kh, 256)
    write_hex(out / f"m3_{name}_v.hex", vh, 256)
    write_hex(
        out / f"m3_{name}_expected.hex", [int(v) for v in expected.reshape(-1)], 12
    )


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--layer-dir", default="build/repro/hummingbird/m1/layer0")
    ap.add_argument(
        "--gguf", default=r"F:\FPGA\build\qwen3-8b\dl\q8_0\Qwen3-8B-Q8_0.gguf"
    )
    ap.add_argument("--tokens", default="151643,151644")
    ap.add_argument("--out", default="build/repro/hummingbird/m3")
    args = ap.parse_args()
    tokens = [int(t) for t in args.tokens.split(",") if t.strip()]
    if len(tokens) != 2:
        raise SystemExit("M3 expects exactly two tokens")

    cfg = qwen3_8b()
    w = load_layer(Path(args.layer_dir))
    r = GGUFReader(args.gguf)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    x0 = r.read_row("token_embd.weight", tokens[0]).astype(np.float32)
    q0, k0, v0 = pre_attn(w, x0, 0, cfg)
    ck: list = []
    cv: list = []
    y0 = layer_forward(w, x0, 0, ck, cv, cfg)
    q1, k1, v1 = pre_attn(w, y0, 1, cfg)

    q0i = quant_q(q0[:GROUPS])
    q1i = quant_q(q1[:GROUPS])
    k0i = quant_i8(k0[0], K_SCALE)
    k1i = quant_i8(k1[0], K_SCALE)
    v0i = quant_i8(v0[0], V_SCALE)
    v1i = quant_i8(v1[0], V_SCALE)

    # Case 0: valid_len=1; the second K/V slot is padded and masked by RTL.
    k0_pad = np.zeros((2, DIM), dtype=np.int64)
    v0_pad = np.zeros((2, DIM), dtype=np.int64)
    k0_pad[0], v0_pad[0] = k0i, v0i
    s0, p0, o0 = integer_attention(q0i, k0_pad[:1], v0_pad[:1])

    # Case 1: valid_len=2; K/V from positions 0 and 1.
    k1_two = np.stack([k0i, k1i])
    v1_two = np.stack([v0i, v1i])
    s1, p1, o1 = integer_attention(q1i, k1_two, v1_two)

    write_case(out, "case0", q0i, k0_pad, v0_pad, o0)
    write_case(out, "case1", q1i, k1_two, v1_two, o1)

    # The RTL decompresses p/65536 and V/V_SCALE; compare that to the same
    # quantized-score float attention, and separately to true float attention.
    f0 = np.stack([float_attention(q0[g], k0[0], v0[0]) for g in range(GROUPS)])
    f1 = np.stack(
        [
            float_attention(q1[g], np.stack([k0[0], k1[0]]), np.stack([v0[0], v1[0]]))
            for g in range(GROUPS)
        ]
    )
    q0_deq = np.stack(
        [
            np.atleast_1d(np.asarray(p0[g], dtype=np.float64) / 65535.0)
            @ np.atleast_2d(v0i / V_SCALE)
            for g in range(GROUPS)
        ]
    )
    q1_deq = np.stack(
        [
            np.atleast_1d(np.asarray(p1[g], dtype=np.float64) / 65535.0)
            @ (np.stack([v0i, v1i]) / V_SCALE)
            for g in range(GROUPS)
        ]
    )
    rtl0 = o0 / V_SCALE
    rtl1 = o1 / V_SCALE
    meta = {
        "layer": 0,
        "kv_head": 0,
        "q_heads": [0, 1, 2, 3],
        "tokens": tokens,
        "q_scale": Q_SCALE,
        "k_scale": K_SCALE,
        "v_scale": V_SCALE,
        "score_shift": SHIFT,
        "case0": {
            "valid_len": 1,
            "score_range": [int(s0.min()), int(s0.max())],
            "out_int_range": [int(o0.min()), int(o0.max())],
            "sum_p": [int(sum(p0[g])) for g in range(GROUPS)],
            "rtl_vs_quant_float": err(rtl0, q0_deq),
            "rtl_vs_true_float": err(rtl0, f0),
        },
        "case1": {
            "valid_len": 2,
            "score_range": [int(s1.min()), int(s1.max())],
            "out_int_range": [int(o1.min()), int(o1.max())],
            "sum_p": [int(sum(p1[g])) for g in range(GROUPS)],
            "rtl_vs_quant_float": err(rtl1, q1_deq),
            "rtl_vs_true_float": err(rtl1, f1),
        },
        "input_norm": [float(np.linalg.norm(x0)), float(np.linalg.norm(y0))],
        "out": str(out),
    }
    (out / "m3_meta.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(json.dumps(meta, ensure_ascii=False))
    return 0 if all(np.isfinite(x).all() for x in (o0, o1, f0, f1)) else 1


if __name__ == "__main__":
    raise SystemExit(main())
