#!/usr/bin/env python3
"""Feed the all-head RTL outputs through o_proj + FFN and compare to the layer.

The RTL dump `m3_layer_case{0,1}_rtl.hex` has 4096 signed INT48 values per
case, ordered by query head.  Dequantize each KV head with its own V scale,
then run the real layer-0 W4 `attn_output`, residual, and SwiGLU FFN.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from hb_decode import rmsnorm, silu  # noqa: E402
from hb_format import qwen3_8b  # noqa: E402
from hb_real_layer import load_layer  # noqa: E402
from m3_real_attention import DIM, GROUPS, err, float_attention  # noqa: E402

Q_HEADS = 32
OUT_W = 48


def read_int48(path: Path) -> np.ndarray:
    values = []
    for line in path.read_text(encoding="ascii").splitlines():
        line = line.strip()
        if not line:
            continue
        v = int(line, 16)
        if v >= 1 << (OUT_W - 1):
            v -= 1 << OUT_W
        values.append(v)
    return np.asarray(values, dtype=np.int64)


def dequant_ctx(raw: np.ndarray, vscales: np.ndarray) -> np.ndarray:
    ctx = raw.reshape(Q_HEADS, DIM).astype(np.float64)
    for kh in range(len(vscales)):
        ctx[kh * GROUPS : (kh + 1) * GROUPS] /= float(vscales[kh])
    return ctx


def ref_ctx(qf, k0, k1, v0, v1, valid_len):
    ctx = np.zeros((Q_HEADS, DIM), dtype=np.float64)
    for kh in range(8):
        if valid_len == 1:
            kk = np.atleast_2d(k0[kh])
            vv = np.atleast_2d(v0[kh])
        else:
            kk = np.stack([k0[kh], k1[kh]])
            vv = np.stack([v0[kh], v1[kh]])
        for g in range(GROUPS):
            qh = kh * GROUPS + g
            ctx[qh] = float_attention(qf[qh], kk, vv)
    return ctx


def finish_layer(w, resid, ctx, cfg):
    x = resid + w["attn_output"].linear(ctx.reshape(-1))
    h = rmsnorm(x, cfg.eps) * w["ffn_norm"]
    gate = w["ffn_gate"].linear(h)
    up = w["ffn_up"].linear(h)
    return x + w["ffn_down"].linear(silu(gate) * up)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--dir", default="build/repro/hummingbird/m3")
    ap.add_argument("--layer-dir", default="build/repro/hummingbird/m1/layer0")
    args = ap.parse_args()

    d = Path(args.dir)
    z = np.load(d / "m3_all_vectors.npz")
    w = load_layer(Path(args.layer_dir))
    cfg = qwen3_8b()

    raw0 = read_int48(d / "m3_layer_case0_rtl.hex")
    raw1 = read_int48(d / "m3_layer_case1_rtl.hex")
    if raw0.size != Q_HEADS * DIM or raw1.size != Q_HEADS * DIM:
        raise SystemExit(f"unexpected RTL dump sizes: {raw0.size}, {raw1.size}")

    vscales = z["vscales"]
    ctx0 = dequant_ctx(raw0, vscales)
    ctx1 = dequant_ctx(raw1, vscales)

    ref0 = ref_ctx(z["q0"], z["k0"], z["k1"], z["v0"], z["v1"], 1)
    ref1 = ref_ctx(z["q1"], z["k0"], z["k1"], z["v0"], z["v1"], 2)

    out0 = finish_layer(w, z["x0"], ctx0, cfg)
    out1 = finish_layer(w, z["y0"], ctx1, cfg)

    report = {
        "rtl": str((d / "m3_layer_case0_rtl.hex").resolve()),
        "cases": {
            "case0": {
                "valid_len": 1,
                "attention": err(ctx0, ref0),
                "layer": err(out0, z["y0"]),
                "layer_norm": [
                    round(float(np.linalg.norm(out0)), 6),
                    round(float(np.linalg.norm(z["y0"])), 6),
                ],
            },
            "case1": {
                "valid_len": 2,
                "attention": err(ctx1, ref1),
                "layer": err(out1, z["y1"]),
                "layer_norm": [
                    round(float(np.linalg.norm(out1)), 6),
                    round(float(np.linalg.norm(z["y1"])), 6),
                ],
            },
        },
    }
    (d / "m3_layer_cosim.json").write_text(
        json.dumps(report, indent=2), encoding="utf-8"
    )
    print(json.dumps(report, ensure_ascii=False))
    return 0 if np.isfinite(out0).all() and np.isfinite(out1).all() else 1


if __name__ == "__main__":
    raise SystemExit(main())
