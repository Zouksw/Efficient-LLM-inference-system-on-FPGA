#!/usr/bin/env python3
"""Finalize the real-weight projection run and write real_layer.json.

The authoritative check is bit-exact against the Python golden that mirrors
hb_layer0_top.sv's fixed-point contract:
  * every INT48 dot from hb_gemv must equal the golden group dot;
  * every Q16.16 y from hb_scale_resid must equal scale_resid_int().
A second, non-bit-exact comparison against W4Tensor.linear() (the host float
reference, which uses max/INT24_MAX activation scaling) is reported as cosine
and max_abs so the difference between the two quantisers is visible.
"""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]


def read_hex(path: Path) -> np.ndarray:
    vals = [
        int(line.strip(), 16)
        for line in path.read_text(encoding="ascii").splitlines()
        if line.strip()
    ]
    return np.asarray(vals, dtype=np.int64)


def read_i32(path: Path) -> np.ndarray:
    a = read_hex(path)
    return np.where(a >= (1 << 31), a - (1 << 32), a)


def read_i48(path: Path) -> np.ndarray:
    a = read_hex(path)
    return np.where(a >= (1 << 47), a - (1 << 48), a)


def err(a: np.ndarray, b: np.ndarray) -> dict:
    a = np.asarray(a, dtype=np.float64).reshape(-1)
    b = np.asarray(b, dtype=np.float64).reshape(-1)
    d = a - b
    denom = float(np.linalg.norm(a) * np.linalg.norm(b))
    cos = float(np.dot(a, b) / denom) if denom else 0.0
    return {
        "max_abs": float(np.abs(d).max()) if d.size else 0.0,
        "mean_abs": float(np.abs(d).mean()) if d.size else 0.0,
        "cosine": cos,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--vec", default="build/repro/hummingbird/full_layer/vectors")
    ap.add_argument("--sim", default="build/repro/hummingbird/full_layer/sim")
    ap.add_argument(
        "--out", default="build/repro/hummingbird/full_layer/real_layer.json"
    )
    args = ap.parse_args()

    vec = (ROOT / args.vec).resolve()
    sim = (ROOT / args.sim).resolve()
    out = (ROOT / args.out).resolve()

    meta = json.loads((vec / "q.meta.json").read_text(encoding="utf-8"))
    g = np.load(vec / "q.golden.npz")
    exp_dots = np.asarray(g["dots"], dtype=np.int64)  # [N, NG]
    exp_y = np.asarray(g["y_q16"], dtype=np.int64).reshape(-1)
    host_y = np.asarray(g["host_y"], dtype=np.float32).reshape(-1)

    n = int(meta["shape"][0])
    ng = int(meta["ng"])
    nblocks = int(meta["n_blocks"])
    lanes = int(meta["lanes"])
    gmax = int(meta["gmax"])

    rtl_dots = read_i48(vec / "q.dots.rtl.hex")
    rtl_y = read_i32(vec / "q.y.rtl.hex")
    if rtl_dots.size != ng * n:
        raise SystemExit(f"RTL dots {rtl_dots.size}, expected {ng * n}")
    if rtl_y.size != n:
        raise SystemExit(f"RTL y {rtl_y.size}, expected {n}")

    # Golden dump order: group -> output block -> lane.
    gd = np.empty((ng, nblocks, lanes), dtype=np.int64)
    for gg in range(ng):
        for ob in range(nblocks):
            gd[gg, ob, :] = exp_dots[ob * lanes : (ob + 1) * lanes, gg]
    gd = gd.reshape(-1)

    ddiff = rtl_dots - gd
    ydiff = rtl_y - exp_y
    yf = rtl_y.astype(np.float64) / 65536.0

    cycles = None
    console = sim / "run_console.txt"
    if console.exists():
        m = re.search(r"^PROJ_CYCLES (\d+)$", console.read_text(errors="replace"), re.M)
        if m:
            cycles = int(m.group(1))

    wall = None
    wall_path = sim / "wall.json"
    if wall_path.exists():
        wall = json.loads(wall_path.read_text(encoding="utf-8"))

    projection_pass = (
        int(np.count_nonzero(ddiff)) == 0
        and int(np.count_nonzero(ydiff)) == 0
        and err(yf, host_y)["cosine"] > 0.9999
    )

    report = {
        "scope": "single real-weight projection, not the full integrated layer",
        "actually_run": [
            "gen_real_proj.py: read real m2/layer0 attn_q W4 nibbles/scales and "
            "the m3 RMSNorm h; build the exact top-contract golden",
            "xvlog/xelab/xsim tb_real_proj: hb_gemv + hb_scale_resid at "
            "N=4096, ng=32, GMAX=96",
            "finalize.py: bit-exact INT48 dot and Q16.16 y comparison",
            "feasibility.py: full-layer cycle/memory table",
            "Vivado 2026.1 synth hb_scale_resid N=12288/G=96: utilization only",
        ],
        "full_layer": {
            "run": False,
            "pass": False,
            "feasible": False,
            "reason": (
                "hb_scale_resid at the top's full NMAX=12288/GMAX=96 "
                "synthesises to 2614 RAMB36 (286.62% of the ZU9EG's 912); "
                "the analytic dot+scl bank is 94.37 Mbit vs 32.1 Mb BRAM and "
                "ZU9EG has no UltraRAM; see feasibility.json"
            ),
        },
        "projection": {
            "tensor": meta["tensor"],
            "weights": meta["weights"],
            "shape": meta["shape"],
            "k": int(meta["k"]),
            "group": int(meta["group"]),
            "ng": ng,
            "gmax": gmax,
            "h_source": meta["h_source"],
            "e_act": int(meta["e_act"]),
            "w_shift": int(meta["w_shift"]),
            "e_shift": int(meta["e_shift"]),
            "scale_q_abs_max": int(meta["scale_q_abs_max"]),
            "dot_abs_max": int(meta["dot_abs_max"]),
            "dots_checked": int(rtl_dots.size),
            "dots_mismatches": int(np.count_nonzero(ddiff)),
            "dots_max_abs": int(np.abs(ddiff).max()) if ddiff.size else 0,
            "y_checked": int(rtl_y.size),
            "y_mismatches": int(np.count_nonzero(ydiff)),
            "y_max_abs_q16": int(np.abs(ydiff).max()) if ydiff.size else 0,
            "vs_host_float": err(yf, host_y),
            "cycles": cycles,
            "wall": wall,
            "pass": bool(projection_pass),
        },
        "verdict": "BLOCKED_FULL_LAYER_SINGLE_PROJECTION_PASS"
        if projection_pass
        else "BLOCKED_FULL_LAYER_PROJECTION_FAIL",
        "note": (
            "The projection run drives the existing hb_gemv + hb_scale_resid "
            "at the top's q-stage parameters (GMAX=96, zero groups 32..95) "
            "with real m2/layer0 W4 weights.  It is not a full-layer run."
        ),
    }
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(report, indent=2), encoding="utf-8")

    p = report["projection"]
    print(
        "REAL_PROJECTION "
        f"tensor={p['tensor']} dots={p['dots_checked']} "
        f"dot_mismatch={p['dots_mismatches']} "
        f"y={p['y_checked']} y_mismatch={p['y_mismatches']} "
        f"cos_host={p['vs_host_float']['cosine']:.9f} "
        f"cycles={p['cycles']}"
    )
    if projection_pass:
        print(
            "REAL_PROJECTION_PASS "
            f"checked_dots={p['dots_checked']} checked_y={p['y_checked']} "
            f"cos_host={p['vs_host_float']['cosine']:.9f}"
        )
        print(
            "REAL_LAYER_BLOCKED full_layer_infeasible: "
            "hb_scale_resid dot+scl bank 94.37 Mbit > 32.1 Mb BRAM, "
            "ZU9EG UltraRAM=0; real-weight q projection passed"
        )
        return 0

    print(
        "REAL_LAYER_BLOCKED projection_failed: "
        f"dot_mismatch={p['dots_mismatches']} y_mismatch={p['y_mismatches']} "
        f"cos_host={p['vs_host_float']['cosine']:.9f}"
    )
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
