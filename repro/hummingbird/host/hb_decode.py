#!/usr/bin/env python3
"""Minimal host-driven decode harness for the Hummingbird phase-2A contract.

Every projection goes through W4Tensor.linear (INT24 x, INT4 w, INT48 group
dot), so the integer VPU semantics are exercised.  Attention, norms, RoPE and
softmax stay in float32 in this reference; only the KV cache is INT8.
"""

from __future__ import annotations

import argparse
import json
from dataclasses import dataclass, field

import numpy as np

from hb_format import HBConfig, W4Tensor, memory_plan, tiny, qwen3_8b


def rmsnorm(x: np.ndarray, eps: float) -> np.ndarray:
    x = np.asarray(x, dtype=np.float32)
    return x / np.sqrt(np.mean(x * x, axis=-1, keepdims=True) + eps)


def silu(x: np.ndarray) -> np.ndarray:
    # Clip the exponent to avoid overflow warnings on large logits; the
    # saturated tail is identical to the mathematical SiLU within float32.
    return x / (1.0 + np.exp(-np.clip(x, -80.0, 80.0)))


def softmax(x: np.ndarray) -> np.ndarray:
    x = x - np.max(x, axis=-1, keepdims=True)
    e = np.exp(x)
    return e / np.sum(e, axis=-1, keepdims=True)


def rope(x: np.ndarray, pos: int, theta: float) -> np.ndarray:
    """x[..., heads, head_dim], rotate_half (NeoX) style."""
    d = x.shape[-1]
    half = d // 2
    inv = theta ** (-np.arange(0, half, dtype=np.float32) / half)
    ang = np.float32(pos) * inv
    c, s = np.cos(ang), np.sin(ang)
    x1, x2 = x[..., :half], x[..., half:]
    return np.concatenate([x1 * c - x2 * s, x2 * c + x1 * s], axis=-1)


def quant_i8(x: np.ndarray) -> np.ndarray:
    """Symmetric INT8 per last axis, one scale; returns dequantized float."""
    x = np.asarray(x, dtype=np.float32)
    s = np.max(np.abs(x), axis=-1, keepdims=True) / 127.0
    s = np.where(s == 0.0, 1.0, s)
    q = np.clip(np.rint(x / s), -127, 127)
    return (q * s).astype(np.float32)


@dataclass
class HBTinyModel:
    cfg: HBConfig
    seed: int = 20261128
    wq: W4Tensor = field(init=False)
    wk: W4Tensor = field(init=False)
    wv: W4Tensor = field(init=False)
    wo: W4Tensor = field(init=False)
    w_gate: W4Tensor = field(init=False)
    w_up: W4Tensor = field(init=False)
    w_down: W4Tensor = field(init=False)
    w_lm: W4Tensor = field(init=False)
    embed: np.ndarray = field(init=False)
    norm_w: list = field(init=False)
    q_norm_w: list = field(init=False)
    k_norm_w: list = field(init=False)
    final_w: np.ndarray = field(init=False)
    kv: list = field(init=False)

    def __post_init__(self):
        rng = np.random.default_rng(self.seed)
        c = self.cfg

        def w4(n, k):
            return W4Tensor.from_float(rng.normal(0, 0.02, (n, k)).astype(np.float32))

        self.wq, self.wk, self.wv = (
            w4(c.q_dim, c.hidden),
            w4(c.kv_dim, c.hidden),
            w4(c.kv_dim, c.hidden),
        )
        self.wo = w4(c.hidden, c.q_dim)
        self.w_gate, self.w_up = (
            w4(c.intermediate, c.hidden),
            w4(c.intermediate, c.hidden),
        )
        self.w_down = w4(c.hidden, c.intermediate)
        self.w_lm = w4(c.vocab, c.hidden) if not c.tie else None
        self.embed = rng.normal(0, 0.02, (c.vocab, c.hidden)).astype(np.float32)
        self.norm_w = [
            1.0 + 0.01 * rng.normal(size=c.hidden).astype(np.float32)
            for _ in range(c.layers)
        ]
        self.q_norm_w = [
            1.0 + 0.01 * rng.normal(size=c.head_dim).astype(np.float32)
            for _ in range(c.layers)
        ]
        self.k_norm_w = [
            1.0 + 0.01 * rng.normal(size=c.head_dim).astype(np.float32)
            for _ in range(c.layers)
        ]
        self.final_w = 1.0 + 0.01 * rng.normal(size=c.hidden).astype(np.float32)
        self.kv = [{"k": [], "v": []} for _ in range(c.layers)]

    def _head_norm(self, x: np.ndarray, w: np.ndarray) -> np.ndarray:
        return rmsnorm(x, self.cfg.eps) * w[None, :]

    def decode(self, token: int, pos: int) -> np.ndarray:
        c = self.cfg
        x = self.embed[token].copy()
        group = c.q_heads // c.kv_heads
        for li in range(c.layers):
            h = rmsnorm(x, c.eps) * self.norm_w[li]
            q = self.wq.linear(h).reshape(c.q_heads, c.head_dim)
            k = self.wk.linear(h).reshape(c.kv_heads, c.head_dim)
            v = self.wv.linear(h).reshape(c.kv_heads, c.head_dim)
            q = self._head_norm(q, self.q_norm_w[li])
            k = self._head_norm(k, self.k_norm_w[li])
            q, k = rope(q, pos, c.rope_theta), rope(k, pos, c.rope_theta)
            self.kv[li]["k"].append(quant_i8(k))
            self.kv[li]["v"].append(quant_i8(v))
            K = np.stack(self.kv[li]["k"])  # [t, kv_heads, d]
            V = np.stack(self.kv[li]["v"])
            out = np.empty((c.q_heads, c.head_dim), dtype=np.float32)
            for qh in range(c.q_heads):
                kh = qh // group
                s = np.einsum("d,td->t", q[qh], K[:, kh, :]) / np.sqrt(c.head_dim)
                p = softmax(s)
                out[qh] = np.einsum("t,td->d", p, V[:, kh, :])
            x = x + self.wo.linear(out.reshape(-1))
            h = rmsnorm(x, c.eps) * self.norm_w[li]
            gate = self.w_gate.linear(h)
            up = self.w_up.linear(h)
            x = x + self.w_down.linear(silu(gate) * up)
        h = rmsnorm(x, c.eps) * self.final_w
        if c.tie:
            return self.embed @ h
        return self.w_lm.linear(h)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", choices=["qwen3-8b", "tiny"], default=None)
    ap.add_argument("--tiny", action="store_true")
    ap.add_argument("--steps", type=int, default=2)
    a = ap.parse_args()
    if a.plan:
        print(
            json.dumps(
                memory_plan(qwen3_8b() if a.plan == "qwen3-8b" else tiny()), indent=2
            )
        )
        return 0
    if not a.tiny:
        ap.error("choose --tiny or --plan")
    cfg = tiny()
    m = HBTinyModel(cfg)
    logits = None
    for pos in range(a.steps):
        logits = m.decode(token=(7 + pos) % cfg.vocab, pos=pos)
        print(
            json.dumps(
                {
                    "pos": pos,
                    "logits": list(logits.shape),
                    "argmax": int(np.argmax(logits)),
                    "sum": float(np.sum(logits)),
                    "finite": bool(np.isfinite(logits).all()),
                }
            )
        )
    print(
        json.dumps(
            {
                "tiny_done": True,
                "steps": a.steps,
                "checksum": float(np.sum(logits)),
                "kv_len": len(m.kv[0]["k"]),
            }
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
