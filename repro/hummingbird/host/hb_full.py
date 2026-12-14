#!/usr/bin/env python3
"""M2: host-side Qwen3-8B token loop over real W4 layers.

The transformer weights are packed per layer by `hb_model.py --pack-layer N`
and loaded lazily here. For host speed the W4 matrices are dequantized to FP32
before the BLAS matmul; this is a weight-format reference, not the VPU's
INT24xINT4 arithmetic. `--exact-vpu` is intentionally not implemented yet.

KV cache is persistent across the supplied token sequence. `--ref` runs the
same tokens on Q8_0 GGUF weights for a top-k/logit comparison.
"""

from __future__ import annotations

import argparse
import json
import time
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

from hb_decode import rmsnorm, rope, silu, softmax
from hb_format import HBConfig, W4Tensor, qwen3_8b
from hb_gguf import GGUFReader
from hb_real_layer import load_layer

W4_KEYS = (
    "attn_q",
    "attn_k",
    "attn_v",
    "attn_output",
    "ffn_gate",
    "ffn_up",
    "ffn_down",
)
Q8_NAMES = {
    "attn_q": "attn_q.weight",
    "attn_k": "attn_k.weight",
    "attn_v": "attn_v.weight",
    "attn_output": "attn_output.weight",
    "ffn_gate": "ffn_gate.weight",
    "ffn_up": "ffn_up.weight",
    "ffn_down": "ffn_down.weight",
    "attn_norm": "attn_norm.weight",
    "ffn_norm": "ffn_norm.weight",
    "attn_q_norm": "attn_q_norm.weight",
    "attn_k_norm": "attn_k_norm.weight",
}


@dataclass
class KVCache:
    cfg: HBConfig
    length: int = 0
    k: list[np.ndarray] = field(init=False)
    v: list[np.ndarray] = field(init=False)

    def __post_init__(self) -> None:
        c = self.cfg
        self.k = [
            np.zeros((c.kv_heads, c.context, c.head_dim), np.float32)
            for _ in range(c.layers)
        ]
        self.v = [
            np.zeros((c.kv_heads, c.context, c.head_dim), np.float32)
            for _ in range(c.layers)
        ]

    def append(self, layer: int, pos: int, k: np.ndarray, v: np.ndarray) -> None:
        self.k[layer][:, pos, :] = k
        self.v[layer][:, pos, :] = v
        self.length = max(self.length, pos + 1)


def _mat(w: np.ndarray, x: np.ndarray) -> np.ndarray:
    return x @ w.T


def load_layer_w4(root: Path, layer: int) -> dict[str, object]:
    return load_layer(root / f"layer{layer}")


def load_layer_q8(r: GGUFReader, layer: int) -> dict[str, object]:
    out: dict[str, object] = {}
    for short, suffix in Q8_NAMES.items():
        out[short] = r.read_tensor(f"blk.{layer}.{suffix}")
    return out


def materialize(w: dict[str, object]) -> dict[str, np.ndarray]:
    out: dict[str, np.ndarray] = {}
    for k, v in w.items():
        if isinstance(v, W4Tensor):
            out[k] = v.dequant().astype(np.float32)
        else:
            out[k] = np.asarray(v, dtype=np.float32)
    return out


def _head_norm(x: np.ndarray, weight: np.ndarray, eps: float) -> np.ndarray:
    return rmsnorm(x, eps) * weight


def forward_layer(
    w: dict[str, np.ndarray],
    x: np.ndarray,
    pos: int,
    cache: KVCache,
    layer: int,
    cfg: HBConfig,
) -> np.ndarray:
    h = rmsnorm(x, cfg.eps) * w["attn_norm"]
    q = _mat(w["attn_q"], h).reshape(cfg.q_heads, cfg.head_dim)
    k = _mat(w["attn_k"], h).reshape(cfg.kv_heads, cfg.head_dim)
    v = _mat(w["attn_v"], h).reshape(cfg.kv_heads, cfg.head_dim)
    q = _head_norm(q, w["attn_q_norm"], cfg.eps)
    k = _head_norm(k, w["attn_k_norm"], cfg.eps)
    q = rope(q, pos, cfg.rope_theta)
    k = rope(k, pos, cfg.rope_theta)
    cache.append(layer, pos, k, v)

    kk = cache.k[layer][:, : pos + 1, :]
    vv = cache.v[layer][:, : pos + 1, :]
    group = cfg.q_heads // cfg.kv_heads
    qg = q.reshape(cfg.kv_heads, group, cfg.head_dim)
    scores = np.einsum("kgd,kld->kgl", qg, kk) / np.sqrt(np.float32(cfg.head_dim))
    probs = softmax(scores)
    ctx = np.einsum("kgl,kld->kgd", probs, vv).reshape(-1)
    x = x + _mat(w["attn_output"], ctx)

    h = rmsnorm(x, cfg.eps) * w["ffn_norm"]
    gate = _mat(w["ffn_gate"], h)
    up = _mat(w["ffn_up"], h)
    x = x + _mat(w["ffn_down"], silu(gate) * up)
    return x.astype(np.float32)


def lm_head(r: GGUFReader, x: np.ndarray, mode: str, chunk: int = 8192) -> np.ndarray:
    rows = 151936
    out = np.empty(rows, dtype=np.float32)
    for start in range(0, rows, chunk):
        n = min(chunk, rows - start)
        w = r.read_rows("output.weight", start, n)
        if mode == "w4":
            w = W4Tensor.from_float(w, 128).dequant()
        out[start : start + n] = _mat(w, x)
    return out


def run(
    layer_root: Path,
    r: GGUFReader,
    tokens: list[int],
    cfg: HBConfig,
    mode: str,
    ctx: int,
    layers: int,
    lm_mode: str,
) -> dict:
    cfg = HBConfig(**{**cfg.__dict__, "context": ctx})
    cache = KVCache(cfg)
    logits: list[np.ndarray] = []
    t0 = time.time()
    for pos, tok in enumerate(tokens):
        x = r.read_row("token_embd.weight", int(tok)).astype(np.float32)
        for i in range(layers):
            w = load_layer_w4(layer_root, i) if mode == "w4" else load_layer_q8(r, i)
            w = materialize(w)
            x = forward_layer(w, x, pos, cache, i, cfg)
        x = rmsnorm(x, cfg.eps) * r.read_tensor("output_norm.weight")
        logits.append(lm_head(r, x, lm_mode))
    return {
        "mode": mode,
        "lm_head": lm_mode,
        "tokens": tokens,
        "layers": layers,
        "ctx": ctx,
        "kv_len": cache.length,
        "seconds": round(time.time() - t0, 3),
        "logits": logits,
    }


def top5(v: np.ndarray) -> list[list[float]]:
    idx = np.argsort(v)[-5:][::-1]
    return [[int(i), float(v[i])] for i in idx]


def compare(a: np.ndarray, b: np.ndarray) -> dict:
    aa, bb = a.astype(np.float64), b.astype(np.float64)
    den = float(np.linalg.norm(aa) * np.linalg.norm(bb))
    return {
        "top1_match": bool(int(np.argmax(a)) == int(np.argmax(b))),
        "top5_overlap": len(
            set(np.argsort(a)[-5:].tolist()) & set(np.argsort(b)[-5:].tolist())
        ),
        "cosine": round(float(np.dot(aa, bb) / den), 6) if den else 0.0,
        "max_abs": round(float(np.max(np.abs(aa - bb))), 6),
        "mean_abs": round(float(np.mean(np.abs(aa - bb))), 6),
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--layer-root", default="build/repro/hummingbird/m2")
    ap.add_argument("--gguf", default="build/qwen3-8b/dl/q8_0/Qwen3-8B-Q8_0.gguf")
    ap.add_argument("--tokens", default="151643,151644")
    ap.add_argument("--ctx", type=int, default=8)
    ap.add_argument("--layers", type=int, default=36)
    ap.add_argument("--lm-head", choices=("w4", "q8"), default="w4")
    ap.add_argument("--ref", action="store_true")
    ap.add_argument("--out", default="build/repro/hummingbird/m2/logits.npz")
    args = ap.parse_args()
    tokens = [int(t) for t in args.tokens.split(",") if t.strip()]
    cfg = qwen3_8b()
    r = GGUFReader(args.gguf)
    t0 = time.time()
    w4 = run(
        Path(args.layer_root), r, tokens, cfg, "w4", args.ctx, args.layers, args.lm_head
    )
    report: dict = {
        "w4": {
            "seconds": w4["seconds"],
            "kv_len": w4["kv_len"],
            "top5": [top5(v) for v in w4["logits"]],
            "checksum": [
                round(float(np.sum(v, dtype=np.float64)), 4) for v in w4["logits"]
            ],
            "finite": all(bool(np.all(np.isfinite(v))) for v in w4["logits"]),
        }
    }
    if args.ref:
        q8 = run(
            Path(args.layer_root), r, tokens, cfg, "q8", args.ctx, args.layers, "q8"
        )
        report["q8"] = {
            "seconds": q8["seconds"],
            "kv_len": q8["kv_len"],
            "top5": [top5(v) for v in q8["logits"]],
            "checksum": [
                round(float(np.sum(v, dtype=np.float64)), 4) for v in q8["logits"]
            ],
        }
        report["compare"] = [compare(a, b) for a, b in zip(w4["logits"], q8["logits"])]
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    np.savez(args.out, w4=np.stack(w4["logits"]), tokens=np.asarray(tokens))
    print(
        json.dumps(
            {**report, "total_seconds": round(time.time() - t0, 3), "out": args.out},
            ensure_ascii=False,
        )
    )
    return 0 if report["w4"]["finite"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
