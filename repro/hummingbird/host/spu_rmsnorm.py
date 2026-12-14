#!/usr/bin/env python3
"""Test hb_rmsnorm on real Qwen3-8B layer-0 vectors.

The host writes Q16.16 x/w/expected vectors plus the 1536-entry rsqrt LUT,
runs the RTL testbench, then compares the RTL output with the float RMSNorm.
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

from hb_decode import rmsnorm  # noqa: E402
from hb_format import qwen3_8b  # noqa: E402
from hb_real_layer import load_layer  # noqa: E402
from m3_real_attention import err  # noqa: E402

Q16 = 65536.0
I32_MIN = -(1 << 31)
I32_MAX = (1 << 31) - 1
LUT_N = 1536


def q16(x: np.ndarray) -> np.ndarray:
    return np.clip(
        np.rint(np.asarray(x, dtype=np.float64) * Q16), I32_MIN, I32_MAX
    ).astype(np.int64)


def write_hex(path: Path, values: np.ndarray) -> None:
    with path.open("w", encoding="ascii") as f:
        for v in np.asarray(values).reshape(-1):
            f.write(f"{int(v) & 0xFFFFFFFF:08x}\n")


def write_lut(path: Path) -> None:
    i = np.arange(LUT_N, dtype=np.float64)
    m = 1.0 + 3.0 * (i + 0.5) / LUT_N
    vals = np.rint(Q16 / np.sqrt(m)).astype(np.int64)
    write_hex(path, vals)


def run_sim(prefix: Path) -> None:
    script = HERE.parent / "rtl" / "run_rmsnorm.ps1"
    subprocess.run(
        [
            "powershell",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            str(script),
            "-Prefix",
            prefix.name,
        ],
        cwd=ROOT,
        check=True,
    )


def read_hex(path: Path, signed: bool = True) -> np.ndarray:
    vals = [
        int(line.strip(), 16)
        for line in path.read_text(encoding="ascii").splitlines()
        if line.strip()
    ]
    out = np.asarray(vals, dtype=np.int64)
    if signed:
        out = np.where(out >= (1 << 31), out - (1 << 32), out)
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--qkv-dir", default="build/repro/hummingbird/m3_qkv")
    ap.add_argument("--oproj-dir", default="build/repro/hummingbird/gemv_qkv")
    ap.add_argument("--layer-dir", default="build/repro/hummingbird/m1/layer0")
    ap.add_argument("--out", default="build/repro/hummingbird/spu/rmsnorm")
    ap.add_argument("--reuse", action="store_true")
    args = ap.parse_args()

    d = Path(args.qkv_dir)
    od = Path(args.oproj_dir)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    z = np.load(d / "m3_all_vectors.npz")
    o = np.load(od / "m3_gemv_oproj.npz")
    w = load_layer(Path(args.layer_dir))
    cfg = qwen3_8b()

    x1_0 = (z["x0"] + o["y_case0_rtl"]).astype(np.float32)
    x1_1 = (z["y0"] + o["y_case1_rtl"]).astype(np.float32)
    cases = {
        "attn_case0": (z["x0"], w["attn_norm"]),
        "attn_case1": (z["y0"], w["attn_norm"]),
        "ffn_case0": (x1_0, w["ffn_norm"]),
        "ffn_case1": (x1_1, w["ffn_norm"]),
    }

    lut = out / "rsqrt_lut.hex"
    write_lut(lut)

    report = {"op": "rmsnorm", "q16": True, "cases": {}}
    for name, (x, wt) in cases.items():
        h = (rmsnorm(x, cfg.eps) * wt).astype(np.float32)
        xq = q16(x)
        wq = q16(wt)
        eq = q16(h)
        prefix = out / name
        write_hex(out / f"{name}.x.hex", xq)
        write_hex(out / f"{name}.w.hex", wq)
        write_hex(out / f"{name}.expected.hex", eq)
        (out / f"{name}.lut.hex").write_text(
            lut.read_text(encoding="ascii"), encoding="ascii"
        )
        if not (args.reuse and Path(str(prefix) + ".rtl.hex").exists()):
            run_sim(prefix)
        rq = read_hex(Path(str(prefix) + ".rtl.hex"))
        if rq.size != xq.size:
            raise SystemExit(f"{name}: RTL has {rq.size}, expected {xq.size}")
        diff = rq - eq
        rf = rq.astype(np.float64) / Q16
        report["cases"][name] = {
            "n": int(xq.size),
            "x_abs_max": float(np.max(np.abs(x))),
            "h_abs_max": float(np.max(np.abs(h))),
            "max_abs_q16": int(np.max(np.abs(diff))),
            "mismatches": int(np.count_nonzero(diff)),
            "rtl_vs_float": err(rf, h),
        }
        print(
            f"{name}: n={xq.size} max_abs_q16={report['cases'][name]['max_abs_q16']} "
            f"cos={report['cases'][name]['rtl_vs_float']['cosine']}"
        )

    (out / "rmsnorm.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, ensure_ascii=False))
    return (
        0
        if all(c["rtl_vs_float"]["cosine"] > 0.999 for c in report["cases"].values())
        else 1
    )


if __name__ == "__main__":
    raise SystemExit(main())
