#!/usr/bin/env python3
"""Run the real layer-0 q/k/v projections on hb_gemv.

The three projection tensors are concatenated along the output dimension
(q rows first, then k, then v) so one GEMV stream covers all 6144 outputs for
one position.  The host keeps the RMSNorm, q/k norm, RoPE and the per-head
scale application; the integer group dots come from the RTL.  The resulting
q/k/v are fed to the existing all-head attention testbench and then to the
host o_proj/FFN reference.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE))

from hb_decode import rmsnorm, rope  # noqa: E402
from hb_format import W4Tensor, qwen3_8b  # noqa: E402
from hb_real_layer import load_layer  # noqa: E402
from m3_gemv_oproj import (  # noqa: E402
    read_rtl_dots,
    run_sim,
    write_gemv_streams,
)
from m3_layer_attention import (  # noqa: E402
    Q_SCALE,
    build_case,
    quant_i8,
    quant_q,
    write_vectors,
)
from m3_layer_cosim import read_int48  # noqa: E402
from m3_real_attention import (  # noqa: E402
    DIM,
    GROUPS,
    err,
    head_norm,
    pre_attn,
    write_hex,
)

LANES = 128


def combine_qkv(w) -> W4Tensor:
    qw, kw, vw = w["attn_q"], w["attn_k"], w["attn_v"]
    if not (qw.k == kw.k == vw.k):
        raise SystemExit("q/k/v have different k")
    if not (qw.group == kw.group == vw.group):
        raise SystemExit("q/k/v have different group size")
    q = np.concatenate([qw.q, kw.q, vw.q], axis=0).astype(np.int8)
    scales = np.concatenate([qw.scales, kw.scales, vw.scales], axis=0).astype(
        np.float16
    )
    return W4Tensor(q, scales, qw.k, qw.group)


def split_qkv(y: np.ndarray, cfg) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    qn = cfg.q_heads * cfg.head_dim
    kn = cfg.kv_heads * cfg.head_dim
    q = np.asarray(y[:qn], dtype=np.float32).reshape(cfg.q_heads, cfg.head_dim)
    k = np.asarray(y[qn : qn + kn], dtype=np.float32).reshape(
        cfg.kv_heads, cfg.head_dim
    )
    v = np.asarray(y[qn + kn : qn + 2 * kn], dtype=np.float32).reshape(
        cfg.kv_heads, cfg.head_dim
    )
    return q, k, v


def norm_rope(q, k, v, w, pos: int, cfg):
    q = np.stack(
        [
            rope(head_norm(q[i], w["attn_q_norm"], cfg.eps), pos, cfg.rope_theta)
            for i in range(cfg.q_heads)
        ]
    )
    k = np.stack(
        [
            rope(head_norm(k[i], w["attn_k_norm"], cfg.eps), pos, cfg.rope_theta)
            for i in range(cfg.kv_heads)
        ]
    )
    return q, k, v


def count_diff(a, b) -> int:
    return int(np.count_nonzero(np.asarray(a) != np.asarray(b)))


def apply_scales_linear(t, dots: np.ndarray, sx: np.float32) -> np.ndarray:
    """Match W4Tensor.linear's host scale order exactly for one x row."""
    y = np.einsum(
        "nog,og->no",
        dots[None].astype(np.float32),
        t.scales.astype(np.float32),
    )[0]
    return (y * sx).astype(np.float32)


def run_position(combined, h, prefix, behav: bool, reuse: bool):
    dots, sx = write_gemv_streams(combined, h, prefix)
    n, kp = combined.q.shape
    ng = kp // combined.group
    max_beats = (n // LANES) * ng * LANES
    rtl_path = Path(str(prefix) + ".rtl.hex")
    if not (reuse and rtl_path.exists()):
        run_sim(prefix, n, ng, max_beats, behav)
    rtl = read_rtl_dots(prefix, n, ng)
    diff = rtl - dots
    y = apply_scales_linear(combined, rtl, sx)
    info = {
        "gemv": {
            "checked": int(rtl.size),
            "mismatches": int(np.count_nonzero(diff)),
            "max_abs": int(np.abs(diff).max()) if rtl.size else 0,
            "sx": float(sx),
            "dot_abs_max": int(np.abs(rtl).max()),
            "beats": int(max_beats),
        }
    }
    return y, rtl, info


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--dir", default="build/repro/hummingbird/m3")
    ap.add_argument("--out", default="build/repro/hummingbird/m3_qkv")
    ap.add_argument("--gemv-dir", default="build/repro/hummingbird/gemv_qkv")
    ap.add_argument("--layer-dir", default="build/repro/hummingbird/m1/layer0")
    ap.add_argument("--behav", action="store_true")
    ap.add_argument("--reuse", action="store_true")
    args = ap.parse_args()

    d = Path(args.dir)
    out = Path(args.out)
    gd = Path(args.gemv_dir)
    out.mkdir(parents=True, exist_ok=True)
    gd.mkdir(parents=True, exist_ok=True)

    z = np.load(d / "m3_all_vectors.npz")
    w = load_layer(Path(args.layer_dir))
    cfg = qwen3_8b()
    combined = combine_qkv(w)
    shifts = z["shifts"].astype(np.int32)
    kscales = z["kscales"]
    vscales = z["vscales"]

    report = {
        "tensor": "attn_q/attn_k/attn_v",
        "combined_shape": [int(combined.q.shape[0]), int(combined.k)],
        "q_scale": Q_SCALE,
        "cases": {},
    }
    pos = {}
    for name, x, p in (("case0", z["x0"], 0), ("case1", z["y0"], 1)):
        h = (rmsnorm(x, cfg.eps) * w["attn_norm"]).astype(np.float32)
        y, _, info = run_position(
            combined, h, gd / f"qkv_{name}", args.behav, args.reuse
        )
        qr, kr, vr = split_qkv(y, cfg)
        qf, kf, vf = norm_rope(qr, kr, vr, w, p, cfg)

        qh = w["attn_q"].linear(h).reshape(cfg.q_heads, cfg.head_dim)
        kh = w["attn_k"].linear(h).reshape(cfg.kv_heads, cfg.head_dim)
        vh = w["attn_v"].linear(h).reshape(cfg.kv_heads, cfg.head_dim)
        info["raw_vs_host"] = {
            "q": err(qr, qh),
            "k": err(kr, kh),
            "v": err(vr, vh),
        }

        qp, kp, vp = pre_attn(w, x, p, cfg)
        info["final_vs_pre_attn"] = {
            "q": err(qf, qp),
            "k": err(kf, kp),
            "v": err(vf, vp),
        }

        qi = quant_q(qf, Q_SCALE)
        kq = np.stack([quant_i8(kf[h], kscales[h]) for h in range(cfg.kv_heads)])
        vq = np.stack([quant_i8(vf[h], vscales[h]) for h in range(cfg.kv_heads)])
        old_q = z[f"q{p}i"]
        old_k = z[f"k{p}i"]
        old_v = z[f"v{p}i"]
        info["int_vs_old"] = {
            "q_mismatches": count_diff(qi, old_q),
            "k_mismatches": count_diff(kq, old_k),
            "v_mismatches": count_diff(vq, old_v),
        }
        pos[name] = {
            "x": x,
            "y": y,
            "qr": qr,
            "kr": kr,
            "vr": vr,
            "qf": qf,
            "kf": kf,
            "vf": vf,
            "qi": qi,
            "kq": kq,
            "vq": vq,
            "info": info,
        }

    zero = np.zeros(DIM, dtype=np.int64)
    k0_pad = [np.stack([pos["case0"]["kq"][h], zero]) for h in range(cfg.kv_heads)]
    v0_pad = [np.stack([pos["case0"]["vq"][h], zero]) for h in range(cfg.kv_heads)]
    qi0, exp0, meta0 = build_case(cfg, pos["case0"]["qf"], k0_pad, v0_pad, shifts, 1)

    k1_two = [
        np.stack([pos["case0"]["kq"][h], pos["case1"]["kq"][h]])
        for h in range(cfg.kv_heads)
    ]
    v1_two = [
        np.stack([pos["case0"]["vq"][h], pos["case1"]["vq"][h]])
        for h in range(cfg.kv_heads)
    ]
    qi1, exp1, meta1 = build_case(cfg, pos["case1"]["qf"], k1_two, v1_two, shifts, 2)

    write_vectors(out, "case0", qi0, k0_pad, v0_pad, exp0, shifts)
    write_vectors(out, "case1", qi1, k1_two, v1_two, exp1, shifts)
    write_hex(out / "m3_all_shifts.hex", shifts, 2)

    for name, p, qi, exp in (
        ("case0", 0, qi0, exp0),
        ("case1", 1, qi1, exp1),
    ):
        info = pos[name]["info"]
        info["case"] = {
            "valid_len": 1 if name == "case0" else 2,
            "q_mismatches": count_diff(qi, z[f"q{p}i"]),
            "expected_mismatches": count_diff(exp, z[f"exp{p}"]),
            "meta": meta0 if name == "case0" else meta1,
        }
        report["cases"][name] = info

    out_npz = {k: z[k] for k in z.files}
    out_npz.update(
        q0_host=z["q0"],
        q1_host=z["q1"],
        k0_host=z["k0"],
        k1_host=z["k1"],
        v0_host=z["v0"],
        v1_host=z["v1"],
        q0=pos["case0"]["qf"],
        q1=pos["case1"]["qf"],
        k0=pos["case0"]["kf"],
        k1=pos["case1"]["kf"],
        v0=pos["case0"]["vf"],
        v1=pos["case1"]["vf"],
        q0i=qi0,
        q1i=qi1,
        k0i=np.stack([pos["case0"]["kq"][h] for h in range(cfg.kv_heads)]),
        k1i=np.stack([pos["case1"]["kq"][h] for h in range(cfg.kv_heads)]),
        v0i=np.stack([pos["case0"]["vq"][h] for h in range(cfg.kv_heads)]),
        v1i=np.stack([pos["case1"]["vq"][h] for h in range(cfg.kv_heads)]),
        exp0=exp0,
        exp1=exp1,
        shifts=shifts,
        kscales=kscales,
        vscales=vscales,
    )
    np.savez(out / "m3_all_vectors.npz", **out_npz)

    script = HERE.parent / "rtl" / "run_m3_qkv.ps1"
    subprocess.run(
        [
            "powershell",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            str(script),
        ],
        cwd=ROOT,
        check=True,
    )

    new0 = read_int48(out / "m3_layer_case0_rtl.hex")
    new1 = read_int48(out / "m3_layer_case1_rtl.hex")
    old0 = read_int48(d / "m3_layer_case0_rtl.hex")
    old1 = read_int48(d / "m3_layer_case1_rtl.hex")
    report["attention"] = {
        "case0": {
            "checked": int(new0.size),
            "vs_expected": count_diff(new0, exp0.reshape(-1)),
            "vs_old_rtl": count_diff(new0, old0),
        },
        "case1": {
            "checked": int(new1.size),
            "vs_expected": count_diff(new1, exp1.reshape(-1)),
            "vs_old_rtl": count_diff(new1, old1),
        },
    }

    (out / "m3_gemv_qkv.json").write_text(
        json.dumps(report, indent=2), encoding="utf-8"
    )
    print(json.dumps(report, ensure_ascii=False))
    ok = all(c["gemv"]["mismatches"] == 0 for c in report["cases"].values())
    ok = ok and all(
        v == 0
        for c in report["cases"].values()
        for v in (
            c["int_vs_old"]["q_mismatches"],
            c["int_vs_old"]["k_mismatches"],
            c["int_vs_old"]["v_mismatches"],
            c["case"]["expected_mismatches"],
        )
    )
    ok = ok and all(c["vs_expected"] == 0 for c in report["attention"].values())
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
