#!/usr/bin/env python3
"""Generate a full-width real-weight q-projection test for the integrated top.

This is the single-projection fallback for the full layer-0 path.  It uses the
real Qwen3-8B layer-0 W4 nibbles/scales from build/repro/hummingbird/m2/layer0
and the exact fixed-point contract of repro/hummingbird/rtl/integrated/
hb_layer0_top.sv:

  * activation quantisation is the top's power-of-two rule (sx = 2^-e,
    e = 39 - bitlen(max|x|)), not the host max/INT24_MAX rule;
  * the weight scale is scq = round(weight_scale * 2^W), W from
    spu_scale_resid.choose_shift;
  * hb_scale_resid runs at the top's GMAX=96, with zero dots/scales for
    groups >= ng (q has ng=32);
  * the output is Q16.16, compared bit-exactly with scale_resid_int().

Inputs are the real layer-0 h vector already produced by the m3 SPU pipeline
(build/repro/hummingbird/spu/rmsnorm/attn_case0.rtl.hex).  The host float
W4Tensor.linear() result is also written for a float-reference comparison.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

sys.dont_write_bytecode = True

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
HOST = ROOT / "repro" / "hummingbird" / "host"
INTEGRATED = ROOT / "repro" / "hummingbird" / "rtl" / "integrated"
sys.path.insert(0, str(HOST))
sys.path.insert(0, str(INTEGRATED))

import golden_layer as gl  # noqa: E402
from hb_format import W4Tensor  # noqa: E402

H = 4096
Q_DIM = 4096
GMAX = 96
NG = Q_DIM // 128
K = H
N = Q_DIM
LANES = 128


def read_int32_hex(path: Path, expected: int | None = None) -> np.ndarray:
    vals = [
        int(line.strip(), 16)
        for line in path.read_text(encoding="ascii").splitlines()
        if line.strip()
    ]
    a = np.asarray(vals, dtype=np.int64)
    a = np.where(a >= (1 << 31), a - (1 << 32), a)
    if expected is not None and a.size != expected:
        raise SystemExit(f"{path}: {a.size} values, expected {expected}")
    return a


def load_h(layer_dir: Path, m3_npz: Path, h_hex: Path) -> tuple[np.ndarray, str]:
    """Real layer-0 attention input h, Q16.16, and its provenance."""
    if h_hex.exists():
        hq = read_int32_hex(h_hex, H)
        return hq, str(h_hex.relative_to(ROOT))

    # Fallback: rebuild h from the recorded real x0 and the real norm weight.
    z = np.load(m3_npz)
    x0 = np.asarray(z["x0"], dtype=np.float32)
    norm = np.load(layer_dir / "attn_norm.weight.npy").astype(np.float32)
    from hb_decode import rmsnorm  # noqa: E402

    h = (rmsnorm(x0, 1.0e-6) * norm).astype(np.float32)
    return gl.q16(h).astype(np.int64), f"{m3_npz.relative_to(ROOT)} + attn_norm"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--layer-dir", default="build/repro/hummingbird/m2/layer0")
    ap.add_argument("--out", default="build/repro/hummingbird/full_layer/vectors")
    ap.add_argument(
        "--h-hex",
        default="build/repro/hummingbird/spu/rmsnorm/attn_case0.rtl.hex",
    )
    ap.add_argument(
        "--m3-npz",
        default="build/repro/hummingbird/m3_spu/m3_all_vectors.npz",
    )
    args = ap.parse_args()

    layer_dir = (ROOT / args.layer_dir).resolve()
    out = (ROOT / args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)

    tensor_path = layer_dir / "attn_q.weight.w4.npz"
    z = np.load(tensor_path)
    q = np.asarray(z["q"], dtype=np.int8)
    scales = np.asarray(z["scales"], dtype=np.float16)
    k = int(z["k"])
    group = int(z["group"])
    if q.shape != (N, K) or k != K or group != 128:
        raise SystemExit(f"unexpected q tensor: {q.shape} k={k} group={group}")

    hq, h_src = load_h(
        layer_dir, (ROOT / args.m3_npz).resolve(), (ROOT / args.h_hex).resolve()
    )
    h_float = (hq.astype(np.float32) / 65536.0).astype(np.float32)

    # Exact top contract: INT24 activation with the MSB power-of-two scale.
    xq, e_act = gl.quant_act(hq.tolist(), H)
    xq = np.asarray(xq, dtype=np.int64)

    # Weight scales and W (sx=1; the top composes E = W + e_act).
    w_shift, scq = gl.choose_shift(scales)
    scq = np.asarray(scq, dtype=np.int64)
    e_shift = int(w_shift + e_act)

    # Exact INT48 group dots, [N, NG].
    xg = xq.reshape(NG, 128).astype(np.int64)
    qg = q.reshape(N, NG, 128).astype(np.int64)
    dots = np.einsum("gk,ogk->og", xg, qg, optimize=True)

    # Exact Q16.16 golden from the same integer dots and scale_q.
    y_q16 = np.asarray(
        gl.scale_resid_int(dots.tolist(), scq.tolist(), [0] * N, e_shift, N, NG),
        dtype=np.int64,
    )

    # Float reference from the host W4 contract (different activation quant).
    host = W4Tensor(q, scales, k, group)
    host_y = host.linear(h_float).astype(np.float32)

    # Vectors consumed by tb_real_proj.sv.
    gl.write_weight_stream(out / "q.w.hex", q, NG, N)
    gl.write_hex(out / "q.x.hex", xq, 6)
    gl.write_scale_stream(out / "q.scale.hex", scq, N, NG, GMAX)
    gl.write_hex(out / "q.resid.hex", np.zeros(N, dtype=np.int64), 8)
    gl.write_hex(out / "q.expected.hex", y_q16, 8)

    # TB dump order: group -> output block -> lane.
    dot_dump = np.empty((NG, N // LANES, LANES), dtype=np.int64)
    for g in range(NG):
        for ob in range(N // LANES):
            dot_dump[g, ob, :] = dots[ob * LANES : (ob + 1) * LANES, g]
    gl.write_hex(out / "q.dots.hex", dot_dump.reshape(-1), 12)

    np.savez(
        out / "q.golden.npz",
        dots=dots,
        y_q16=y_q16,
        host_y=host_y,
        h_q16=hq,
        xq=xq,
        scq=scq,
    )

    meta = {
        "case": "q_projection",
        "tensor": "blk.0.attn_q.weight",
        "weights": str(tensor_path.relative_to(ROOT)),
        "shape": [N, K],
        "k": k,
        "group": group,
        "ng": NG,
        "gmax": GMAX,
        "lanes": LANES,
        "n_blocks": N // LANES,
        "h_source": h_src,
        "h_abs_max_q16": int(np.abs(hq).max()),
        "x_abs_max_int24": int(np.abs(xq).max()),
        "e_act": int(e_act),
        "sx": float(2.0 ** (-int(e_act))),
        "w_shift": int(w_shift),
        "e_shift": e_shift,
        "scale_q_abs_max": int(np.abs(scq).max()),
        "dot_abs_max": int(np.abs(dots).max()),
        "dots_checked": int(dots.size),
        "y_checked": int(y_q16.size),
        "beats": int(NG * (N // LANES) * LANES),
        "cycles_estimate": int(N * (4 * GMAX + NG + 5)),
        "resid": "zero vector (q has no residual)",
        "note": (
            "hb_scale_resid is instantiated at the top's GMAX=96; q has ng=32, "
            "so dots/scales for groups 32..95 are zero."
        ),
    }
    (out / "q.meta.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(json.dumps(meta, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
