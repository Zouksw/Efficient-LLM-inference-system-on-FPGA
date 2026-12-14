#!/usr/bin/env python3
"""M3 all-head vectors: one real Qwen3-8B W4 layer0, 8 KV heads, 2 positions.

q uses one global INT24 scale; each KV head gets its own INT8 K/V scale and
score shift.  The expected values are the bit-exact integer reference for
`hb_attention_layer`, which time-multiplexes one `hb_attention_head` across
all eight KV heads.
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "rtl"))

import golden  # noqa: E402
from hb_decode import rmsnorm, silu  # noqa: E402
from hb_format import qwen3_8b  # noqa: E402
from hb_gguf import GGUFReader  # noqa: E402
from hb_real_layer import load_layer  # noqa: E402
from m3_real_attention import (  # noqa: E402
    DIM,
    GROUPS,
    err,
    float_attention,
    layer_forward,
    pre_attn,
    write_hex,
)

Q_SCALE = float(1 << 19)
INT24_MIN = -(1 << 23)
INT24_MAX = (1 << 23) - 1


def quant_q(q: np.ndarray, scale: float) -> np.ndarray:
    return np.clip(np.rint(q * scale), INT24_MIN, INT24_MAX).astype(np.int64)


def quant_i8(x: np.ndarray, scale: float) -> np.ndarray:
    return np.clip(np.rint(x * scale), -128, 127).astype(np.int64)


def head_scales(cfg, q0, q1, k0, k1, v0, v1):
    """Return per-KV-head shifts, K scales and V scales."""
    shifts, kscales, vscales = [], [], []
    base = Q_SCALE * math.sqrt(cfg.head_dim)
    for h in range(cfg.kv_heads):
        kmax = max(float(np.max(np.abs(k0[h]))), float(np.max(np.abs(k1[h]))))
        shift = int(math.floor(math.log2(base * 126.0 / kmax)))
        shift = max(0, min(31, shift))
        kscale = (1 << shift) / base
        vmax = max(float(np.max(np.abs(v0[h]))), float(np.max(np.abs(v1[h]))))
        vscale = 126.0 / vmax
        shifts.append(shift)
        kscales.append(kscale)
        vscales.append(vscale)
    return shifts, kscales, vscales


def integer_head(qi, ki, vi, shift):
    """One query head: qi [DIM], ki/vi [L,DIM] -> scores [L], p [L], out [DIM]."""
    scores = (ki @ qi) >> shift
    p = np.asarray(golden.softmax(scores.tolist()), dtype=np.int64)
    out = (p @ vi) >> 16
    return scores, [p], out


def build_case(cfg, qf, kq, vq, shifts, valid_len):
    """Quantize q, use already-quantized K/V, build [Q_HEADS*DIM] outputs."""
    qi = quant_q(qf, Q_SCALE)
    expected = np.zeros((cfg.q_heads, DIM), dtype=np.int64)
    scores_all, sum_p = [], []
    out_int_min, out_int_max = 1 << 60, -(1 << 60)
    for kh in range(cfg.kv_heads):
        kh_q = np.asarray(kq[kh])[:valid_len]
        kh_v = np.asarray(vq[kh])[:valid_len]
        for g in range(GROUPS):
            qh = kh * GROUPS + g
            s, p, o = integer_head(qi[qh], kh_q, kh_v, shifts[kh])
            expected[qh] = o
            scores_all.append(s.reshape(-1))
            sum_p.extend(int(sum(row)) for row in p)
            out_int_min = min(out_int_min, int(o.min()))
            out_int_max = max(out_int_max, int(o.max()))
    scores = np.concatenate(scores_all)
    return (
        qi,
        expected,
        {
            "valid_len": valid_len,
            "score_range": [int(scores.min()), int(scores.max())],
            "out_int_range": [out_int_min, out_int_max],
            "sum_p_range": [min(sum_p), max(sum_p)],
        },
    )


def write_vectors(out: Path, name: str, qi, kq, vq, expected, shifts):
    write_hex(out / f"m3_all_{name}_q.hex", [int(v) for v in qi.reshape(-1)], 6)
    write_hex(
        out / f"m3_all_{name}_k.hex",
        [golden.pack_i8_vec([int(v) for v in row]) for h in kq for row in h],
        256,
    )
    write_hex(
        out / f"m3_all_{name}_v.hex",
        [golden.pack_i8_vec([int(v) for v in row]) for h in vq for row in h],
        256,
    )
    write_hex(
        out / f"m3_all_{name}_expected.hex", [int(v) for v in expected.reshape(-1)], 12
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
    y1 = layer_forward(w, y0, 1, ck, cv, cfg)

    shifts, kscales, vscales = head_scales(cfg, q0, q1, k0, k1, v0, v1)
    k0q = [quant_i8(k0[h], kscales[h]) for h in range(cfg.kv_heads)]
    k1q = [quant_i8(k1[h], kscales[h]) for h in range(cfg.kv_heads)]
    v0q = [quant_i8(v0[h], vscales[h]) for h in range(cfg.kv_heads)]
    v1q = [quant_i8(v1[h], vscales[h]) for h in range(cfg.kv_heads)]

    # Case 0: valid_len=1, second K/V slot zero and masked by RTL.
    k0_pad = [
        np.stack([k0q[h], np.zeros(DIM, dtype=np.int64)]) for h in range(cfg.kv_heads)
    ]
    v0_pad = [
        np.stack([v0q[h], np.zeros(DIM, dtype=np.int64)]) for h in range(cfg.kv_heads)
    ]
    qi0, exp0, meta0 = build_case(cfg, q0, k0_pad, v0_pad, shifts, 1)

    # Case 1: valid_len=2, K/V from positions 0 and 1.
    k1_two = [np.stack([k0q[h], k1q[h]]) for h in range(cfg.kv_heads)]
    v1_two = [np.stack([v0q[h], v1q[h]]) for h in range(cfg.kv_heads)]
    qi1, exp1, meta1 = build_case(cfg, q1, k1_two, v1_two, shifts, 2)

    write_vectors(out, "case0", qi0, k0_pad, v0_pad, exp0, shifts)
    write_vectors(out, "case1", qi1, k1_two, v1_two, exp1, shifts)
    write_hex(out / "m3_all_shifts.hex", shifts, 2)

    # Per-case true float attention and integer dequant error, all heads.
    def float_ctx(qf, kf, vf, valid_len):
        ctx = np.zeros((cfg.q_heads, DIM), dtype=np.float64)
        for kh in range(cfg.kv_heads):
            for g in range(GROUPS):
                qh = kh * GROUPS + g
                ctx[qh] = float_attention(
                    qf[qh], kf[kh][:valid_len], vf[kh][:valid_len]
                )
        return ctx

    def dequant_ctx(exp_int, valid_len):
        ctx = np.zeros((cfg.q_heads, DIM), dtype=np.float64)
        for kh in range(cfg.kv_heads):
            for g in range(GROUPS):
                qh = kh * GROUPS + g
                ctx[qh] = exp_int[qh] / vscales[kh]
        return ctx

    def deq_float_ctx(qf, kq, vq, valid_len):
        kf = [np.asarray(kq[h][:valid_len]) / kscales[h] for h in range(cfg.kv_heads)]
        vf = [np.asarray(vq[h][:valid_len]) / vscales[h] for h in range(cfg.kv_heads)]
        return float_ctx(qf, kf, vf, valid_len)

    zero = np.zeros(DIM, dtype=np.float32)
    k0_f = [np.stack([k0[h], zero]) for h in range(cfg.kv_heads)]
    v0_f = [np.stack([v0[h], zero]) for h in range(cfg.kv_heads)]
    k1_f = [np.stack([k0[h], k1[h]]) for h in range(cfg.kv_heads)]
    v1_f = [np.stack([v0[h], v1[h]]) for h in range(cfg.kv_heads)]
    f0 = float_ctx(q0, k0_f, v0_f, 1)
    f1 = float_ctx(q1, k1_f, v1_f, 2)
    d0 = dequant_ctx(exp0, 1)
    d1 = dequant_ctx(exp1, 2)

    np.savez(
        out / "m3_all_vectors.npz",
        x0=x0,
        y0=y0,
        y1=y1,
        q0=q0,
        q1=q1,
        k0=k0,
        k1=k1,
        v0=v0,
        v1=v1,
        q0i=qi0,
        q1i=qi1,
        k0i=np.stack([k0q[h] for h in range(cfg.kv_heads)]),
        k1i=np.stack([k1q[h] for h in range(cfg.kv_heads)]),
        v0i=np.stack([v0q[h] for h in range(cfg.kv_heads)]),
        v1i=np.stack([v1q[h] for h in range(cfg.kv_heads)]),
        exp0=exp0,
        exp1=exp1,
        shifts=np.asarray(shifts, dtype=np.int32),
        kscales=np.asarray(kscales, dtype=np.float64),
        vscales=np.asarray(vscales, dtype=np.float64),
    )

    meta = {
        "layer": 0,
        "tokens": tokens,
        "kv_heads": cfg.kv_heads,
        "q_heads": cfg.q_heads,
        "q_scale": Q_SCALE,
        "score_shifts": shifts,
        "k_scales": [round(x, 8) for x in kscales],
        "v_scales": [round(x, 8) for x in vscales],
        "k_int_abs_max": [
            int(max(np.abs(k0q[h]).max(), np.abs(k1q[h]).max()))
            for h in range(cfg.kv_heads)
        ],
        "v_int_abs_max": [
            int(max(np.abs(v0q[h]).max(), np.abs(v1q[h]).max()))
            for h in range(cfg.kv_heads)
        ],
        "case0": {
            **meta0,
            "rtl_vs_quant_float": err(d0, deq_float_ctx(q0, k0_pad, v0_pad, 1)),
            "rtl_vs_true_float": err(d0, f0),
        },
        "case1": {
            **meta1,
            "rtl_vs_quant_float": err(d1, deq_float_ctx(q1, k1_two, v1_two, 2)),
            "rtl_vs_true_float": err(d1, f1),
        },
        "input_norm": [float(np.linalg.norm(x0)), float(np.linalg.norm(y0))],
        "out": str(out),
    }
    (out / "m3_all_meta.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(json.dumps(meta, ensure_ascii=False))
    return 0 if np.isfinite(exp0).all() and np.isfinite(exp1).all() else 1


if __name__ == "__main__":
    raise SystemExit(main())
