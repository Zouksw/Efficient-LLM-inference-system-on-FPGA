#!/usr/bin/env python3
"""DATE25 component reproduction: AWQ W4A16 g128 layout and KV8 error.

The paper uses LLaMA2-7B (gated).  This script measures the same AutoAWQ
g128 layout on the public Qwen2.5-0.5B-Instruct-AWQ checkpoint, then projects
the packed size to LLaMA2-7B's parameter count.  KV8 is evaluated on K/V
projected from real Qwen2.5 AWQ weights with random hidden states.

Usage:
  uv run --python 3.12 --no-project --with numpy python repro/date25/awq_kv8.py \
      --awq build/repro/qwen25-awq/header.bin \
      --out build/repro/date25/awq_kv8.json
"""

import argparse
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "qwen25"))
from awq_macro import SafeTensors, unpack_nibbles  # noqa: E402


def awq_dequant(st, base, gs=128):
    """Return [out,in] float32 and metadata for one AutoAWQ linear."""
    qw = st.get(base + ".qweight", "I32")
    qz = st.get(base + ".qzeros", "I32")
    sc = st.get(base + ".scales", "F16")
    in_features, out_words = qw.shape
    out_features = out_words * 8
    ngroups = in_features // gs
    if in_features % gs or qz.shape != (ngroups, out_words):
        raise ValueError(f"{base}: bad AWQ shapes qw={qw.shape} qz={qz.shape}")
    q = unpack_nibbles(qw, out_features).T.reshape(out_features, ngroups, gs)
    z = unpack_nibbles(qz, out_features)  # [ngroups,out]
    s = sc.astype(np.float32)
    w = (q.astype(np.float32) - z.T[:, :, None]) * s.T[:, :, None]
    return w.reshape(out_features, in_features), qw, qz, sc


def kv8_metrics(kv, heads):
    """Symmetric INT8 per (token,head) vector; kv [T, heads*head_dim]."""
    t, d = kv.shape
    head_dim = d // heads
    v = kv.reshape(t, heads, head_dim)
    scale = np.maximum(np.abs(v).max(axis=2, keepdims=True) / 127.0, 1e-8)
    q = np.clip(np.rint(v / scale), -127, 127)
    deq = q * scale
    err = deq - v
    sig = float(np.mean(v.astype(np.float64) ** 2))
    noise = float(np.mean(err.astype(np.float64) ** 2))
    sqnr = 10.0 * np.log10(sig / max(noise, 1e-30))
    cos = float(np.sum(v * deq) / (np.linalg.norm(v) * np.linalg.norm(deq) + 1e-30))
    return {
        "max_abs": float(np.abs(err).max()),
        "mean_abs": float(np.abs(err).mean()),
        "sqnr_db": float(sqnr),
        "cosine": cos,
        "bits_per_value": 8.0,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--awq", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--gs", type=int, default=128)
    ap.add_argument("--tokens", type=int, default=8)
    ap.add_argument("--seed", type=int, default=0)
    args = ap.parse_args()

    st = SafeTensors(args.awq)
    bases = sorted(n[: -len(".qweight")] for n in st.names() if n.endswith(".qweight"))
    total_w4 = 0
    total_params = 0
    layers = []
    for b in bases:
        qw = st.get(b + ".qweight", "I32")
        qz = st.get(b + ".qzeros", "I32")
        sc = st.get(b + ".scales", "F16")
        in_features, out_words = qw.shape
        out_features = out_words * 8
        n = in_features * out_features
        total_params += n
        total_w4 += qw.nbytes + qz.nbytes + sc.nbytes
        layers.append(
            {
                "name": b,
                "in": in_features,
                "out": out_features,
                "params": n,
                "packed_bytes": int(qw.nbytes + qz.nbytes + sc.nbytes),
            }
        )

    # Project the measured 4.15625 bit/weight to LLaMA2-7B (6.738B params).
    bits_per_weight = total_w4 * 8.0 / total_params
    llama2_params = 6_738_415_616
    projected = llama2_params * bits_per_weight / 8.0

    rng = np.random.default_rng(args.seed)
    hidden = 896
    x = rng.standard_normal((args.tokens, hidden)).astype(np.float32)
    kv = {}
    for name in ["q_proj", "k_proj", "v_proj"]:
        base = f"model.layers.0.self_attn.{name}"
        w, _, _, _ = awq_dequant(st, base, args.gs)
        kv[name] = (x @ w.T).astype(np.float32)
    # 2 KV heads, head_dim 64 => 128 outputs for K and V.
    kv8 = {
        "k": kv8_metrics(kv["k_proj"], 2),
        "v": kv8_metrics(kv["v_proj"], 2),
    }

    out = {
        "checkpoint": os.path.abspath(args.awq),
        "group_size": args.gs,
        "linear_params": int(total_params),
        "linear_packed_bytes": int(total_w4),
        "bits_per_weight": float(bits_per_weight),
        "llama2_7b_params": llama2_params,
        "llama2_7b_projected_bytes": float(projected),
        "llama2_7b_projected_MiB": float(projected / 2**20),
        "kv8": kv8,
        "layers": layers,
    }
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps({k: v for k, v in out.items() if k != "layers"}, indent=2))
    print(f"wrote {args.out}")


if __name__ == "__main__":
    main()
