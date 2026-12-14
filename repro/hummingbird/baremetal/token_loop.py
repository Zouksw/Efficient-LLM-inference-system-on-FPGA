#!/usr/bin/env python3
"""36-layer Qwen3-8B decode skeleton with INT8 KV.

This is a functional PS/PL dataflow model, not an RTL top or a board driver:
one layer is loaded at a time, the KV cache is INT8, and the token loop exposes
the per-layer weight/KV traffic that a bare-metal + PL implementation must
schedule.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "host"))

import hb_full  # noqa: E402
from hb_decode import rmsnorm, rope, silu, softmax  # noqa: E402
from kv_cache import Int8KVCache  # noqa: E402

GROUP = 128


def w4_bytes(n: int, k: int, group: int = GROUP) -> int:
    return (n * k + 1) // 2 + n * ((k + group - 1) // group) * 2


def layer_manifest(cfg) -> dict:
    h, q, kv, f = cfg.hidden, cfg.q_dim, cfg.kv_dim, cfg.intermediate
    tensors = {
        "attn_q": w4_bytes(q, h),
        "attn_k": w4_bytes(kv, h),
        "attn_v": w4_bytes(kv, h),
        "attn_output": w4_bytes(h, q),
        "ffn_gate": w4_bytes(f, h),
        "ffn_up": w4_bytes(f, h),
        "ffn_down": w4_bytes(h, f),
    }
    return {"tensors": tensors, "total": sum(tensors.values())}


def forward_layer_int8kv(w, x, pos, cache: Int8KVCache, layer: int, cfg):
    h = rmsnorm(x, cfg.eps) * w["attn_norm"]
    q = hb_full._mat(w["attn_q"], h).reshape(cfg.q_heads, cfg.head_dim)
    k = hb_full._mat(w["attn_k"], h).reshape(cfg.kv_heads, cfg.head_dim)
    v = hb_full._mat(w["attn_v"], h).reshape(cfg.kv_heads, cfg.head_dim)
    q = np.stack(
        [
            hb_full._head_norm(q[i], w["attn_q_norm"], cfg.eps)
            for i in range(cfg.q_heads)
        ]
    )
    k = np.stack(
        [
            hb_full._head_norm(k[i], w["attn_k_norm"], cfg.eps)
            for i in range(cfg.kv_heads)
        ]
    )
    q = np.stack([rope(q[i], pos, cfg.rope_theta) for i in range(cfg.q_heads)])
    k = np.stack([rope(k[i], pos, cfg.rope_theta) for i in range(cfg.kv_heads)])
    cache.append(layer, pos, k, v)
    kk, vv = cache.read(layer, pos + 1)

    group = cfg.q_heads // cfg.kv_heads
    qg = q.reshape(cfg.kv_heads, group, cfg.head_dim)
    scores = np.einsum("kgd,kld->kgl", qg, kk) / np.sqrt(np.float32(cfg.head_dim))
    probs = softmax(scores)
    ctx = np.einsum("kgl,kld->kgd", probs, vv).reshape(-1)
    x = x + hb_full._mat(w["attn_output"], ctx)

    h = rmsnorm(x, cfg.eps) * w["ffn_norm"]
    gate = hb_full._mat(w["ffn_gate"], h)
    up = hb_full._mat(w["ffn_up"], h)
    x = x + hb_full._mat(w["ffn_down"], silu(gate) * up)
    return x.astype(np.float32)


def run_decode(layer_root, reader, tokens, cfg, ctx=8, layers=36, lm_mode="w4"):
    cache = Int8KVCache(cfg)
    logits = []
    events = []
    for pos, tok in enumerate(tokens):
        x = reader.read_row("token_embd.weight", tok).astype(np.float32)
        for layer in range(layers):
            w = hb_full.materialize(hb_full.load_layer_w4(Path(layer_root), layer))
            before = cache.length
            x = forward_layer_int8kv(w, x, pos, cache, layer, cfg)
            events.append(
                {
                    "pos": pos,
                    "layer": layer,
                    "x_norm": float(np.linalg.norm(x)),
                    "kv_len": int(cache.length),
                    "kv_appended": int(cache.length - before),
                }
            )
        xn = rmsnorm(x, cfg.eps) * reader.read_tensor("output_norm.weight")
        logits.append(hb_full.lm_head(reader, xn, lm_mode))
    return np.stack(logits), cache, events
