#!/usr/bin/env python3
"""Pack one real Qwen3-8B tensor into the Hummingbird W4 g128 format.

Reads only the selected tensor from the 8.7 GB Q8_0 GGUF, dequantizes it to
float32, runs the same RTN W4 g128 quantizer used by the tiny harness, verifies
the nibble roundtrip and the dequantization error, and writes a portable .npz.
"""

from __future__ import annotations

import argparse
import json
import time
from pathlib import Path

import numpy as np

from hb_format import W4Tensor, pack_w4, unpack_w4
from hb_gguf import GGUFReader


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--gguf", required=True)
    ap.add_argument("--tensor", default="blk.0.attn_q.weight")
    ap.add_argument("--group", type=int, default=128)
    ap.add_argument(
        "--out",
        default="build/repro/hummingbird/m1/qwen3_8b_blk0_attn_q_w4_g128.npz",
    )
    args = ap.parse_args()

    t0 = time.time()
    reader = GGUFReader(args.gguf)
    info = reader.describe(args.tensor)
    w = reader.read_tensor(args.tensor)
    if w.ndim != 2:
        raise SystemExit(f"expected a 2-D linear weight, got {w.shape}")
    n, k = w.shape
    if k % args.group:
        raise SystemExit(f"K={k} is not a multiple of group={args.group}")

    t1 = time.time()
    wt = W4Tensor.from_float(w.astype(np.float32, copy=False), args.group)
    t2 = time.time()
    qbytes = pack_w4(wt.q)
    q2 = unpack_w4(qbytes, wt.q.shape[0], wt.q.shape[1])
    roundtrip_exact = bool(np.array_equal(q2, wt.q))
    deq = wt.dequant()
    err = deq - w
    abs_err = np.abs(err)
    rel_l2 = float(np.linalg.norm(err) / max(np.linalg.norm(w), 1e-12))

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(
        out,
        q=wt.q.astype(np.int8),
        scales=wt.scales.astype(np.float16),
        k=np.int64(wt.k),
        group=np.int64(wt.group),
        source_tensor=np.array(args.tensor),
        source_shape=np.array([n, k], dtype=np.int64),
        source_type=np.array(info["type"]),
    )
    packed_bytes = out.stat().st_size
    scale_bytes = int(wt.scales.nbytes)
    qweight_bytes = len(qbytes)
    bits_per_weight = 8.0 * (qweight_bytes + scale_bytes) / (n * k)

    # A deterministic linear check exercises the INT24 activation/INT48 dot path.
    x = np.linspace(-1.0, 1.0, k, dtype=np.float32)
    y = wt.linear(x)
    result = {
        "tensor": args.tensor,
        "source_type": info["type"],
        "source_shape": [n, k],
        "source_bytes": info["nbytes"],
        "group": args.group,
        "qweight_bytes": qweight_bytes,
        "scale_bytes": scale_bytes,
        "w4_payload_bytes": qweight_bytes + scale_bytes,
        "bits_per_weight": round(bits_per_weight, 6),
        "npz_file_bytes": packed_bytes,
        "roundtrip_exact": roundtrip_exact,
        "max_abs_err": float(abs_err.max()),
        "mean_abs_err": float(abs_err.mean()),
        "rel_l2": rel_l2,
        "linear_finite": bool(np.isfinite(y).all()),
        "linear_max_abs": float(np.abs(y).max()),
        "read_s": round(t1 - t0, 3),
        "quantize_s": round(t2 - t1, 3),
        "out": str(out),
    }
    print(json.dumps(result, ensure_ascii=False))
    return 0 if roundtrip_exact and np.isfinite(y).all() else 1


if __name__ == "__main__":
    raise SystemExit(main())
