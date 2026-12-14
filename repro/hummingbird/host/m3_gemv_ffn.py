#!/usr/bin/env python3
"""Run the real layer-0 FFN (gate, up, down) on hb_gemv.

Consumes the RTL o_proj result from m3_gemv_oproj.npz, computes the real
ffn_norm + SwiGLU activations on the host, then runs each W4 projection through
the AXPY GEMV with the same group-128 weights as W4Tensor.linear.  The final
layer output is compared with the float layer reference.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE))

from hb_decode import rmsnorm, silu  # noqa: E402
from hb_format import qwen3_8b  # noqa: E402
from hb_real_layer import load_layer  # noqa: E402
from m3_gemv_oproj import (  # noqa: E402
    apply_scales,
    read_rtl_dots,
    run_sim,
    write_gemv_streams,
)
from m3_real_attention import err  # noqa: E402

LANES = 128


def run_projection(
    t,
    x: np.ndarray,
    prefix: Path,
    behav: bool,
    reuse: bool,
) -> tuple[np.ndarray, np.ndarray, dict]:
    dots, sx = write_gemv_streams(t, x, prefix)
    n, kp = t.q.shape
    ng = kp // t.group
    max_beats = (n // LANES) * ng * LANES
    rtl_path = Path(str(prefix) + ".rtl.hex")
    if not (reuse and rtl_path.exists()):
        run_sim(prefix, n, ng, max_beats, behav)
    rtl = read_rtl_dots(prefix, n, ng)
    diff = rtl - dots
    y = apply_scales(t, rtl, sx)
    ref = t.linear(x)
    info = {
        "shape": [int(n), int(t.k)],
        "checked": int(rtl.size),
        "mismatches": int(np.count_nonzero(diff)),
        "max_abs_dot_diff": int(np.abs(diff).max()) if rtl.size else 0,
        "dot_abs_max": int(np.abs(rtl).max()),
        "beats": int(max_beats),
        "sx": float(sx),
        "y_vs_host": err(y, ref),
    }
    return y, rtl, info


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--dir", default="build/repro/hummingbird/m3")
    ap.add_argument("--gemv-dir", default="build/repro/hummingbird/gemv")
    ap.add_argument("--layer-dir", default="build/repro/hummingbird/m1/layer0")
    ap.add_argument("--behav", action="store_true")
    ap.add_argument("--reuse", action="store_true")
    ap.add_argument("--cases", default="case0,case1")
    args = ap.parse_args()
    selected = [c.strip() for c in args.cases.split(",") if c.strip()]

    d = Path(args.dir)
    gd = Path(args.gemv_dir)
    z = np.load(d / "m3_all_vectors.npz")
    oproj = np.load(gd / "m3_gemv_oproj.npz")
    w = load_layer(Path(args.layer_dir))
    cfg = qwen3_8b()

    resid = {"case0": z["x0"], "case1": z["y0"]}
    yref = {"case0": z["y0"], "case1": z["y1"]}
    valid_len = {"case0": 1, "case1": 2}

    report = {"tensor": "ffn_gate/up/down", "cases": {}}
    out_npz = {}
    if (gd / "m3_gemv_ffn.json").exists():
        report = json.loads((gd / "m3_gemv_ffn.json").read_text(encoding="utf-8"))
    if (gd / "m3_gemv_ffn.npz").exists():
        with np.load(gd / "m3_gemv_ffn.npz") as old:
            out_npz = {k: old[k] for k in old.files}
    for name in selected:
        y_o = oproj[f"y_{name}_rtl"]
        x1 = (resid[name] + y_o).astype(np.float32)
        h = (rmsnorm(x1, cfg.eps) * w["ffn_norm"]).astype(np.float32)

        gate, _, gate_info = run_projection(
            w["ffn_gate"], h, gd / f"ffn_gate_{name}", args.behav, args.reuse
        )
        up, _, up_info = run_projection(
            w["ffn_up"], h, gd / f"ffn_up_{name}", args.behav, args.reuse
        )
        ffn_in = (silu(gate) * up).astype(np.float32)
        down, _, down_info = run_projection(
            w["ffn_down"], ffn_in, gd / f"ffn_down_{name}", args.behav, args.reuse
        )
        layer = (x1 + down).astype(np.float32)

        out_npz[f"gate_{name}"] = gate
        out_npz[f"up_{name}"] = up
        out_npz[f"ffn_in_{name}"] = ffn_in
        out_npz[f"down_{name}"] = down
        out_npz[f"layer_{name}"] = layer

        report["cases"][name] = {
            "valid_len": valid_len[name],
            "gate": gate_info,
            "up": up_info,
            "down": down_info,
            "ffn_in_abs_max": float(np.abs(ffn_in).max()),
            "layer": err(layer, yref[name]),
            "layer_norm": [
                round(float(np.linalg.norm(layer)), 6),
                round(float(np.linalg.norm(yref[name])), 6),
            ],
        }
        print(
            f"{name}: gate {gate_info['mismatches']} up {up_info['mismatches']} "
            f"down {down_info['mismatches']} mismatches; "
            f"layer cos {report['cases'][name]['layer']['cosine']}"
        )
        (gd / "m3_gemv_ffn.json").write_text(
            json.dumps(report, indent=2), encoding="utf-8"
        )
        np.savez(gd / "m3_gemv_ffn.npz", **out_npz)

    (gd / "m3_gemv_ffn.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    np.savez(gd / "m3_gemv_ffn.npz", **out_npz)
    print(json.dumps(report, ensure_ascii=False))
    ok = all(
        p["mismatches"] == 0
        for c in report["cases"].values()
        for p in (c["gate"], c["up"], c["down"])
    )
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
