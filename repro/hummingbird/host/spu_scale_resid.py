#!/usr/bin/env python3
"""Test hb_scale_resid on real layer-0 o_proj and FFN-down dots.

For o_proj the dots are the RTL hb_gemv dumps; for down they are the exact
integer dots from the host W4 contract (the down GEMV is already bit-exact).
The host supplies scale_q = weight_scale * sx * 2^E and the global E.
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

from hb_format import qwen3_8b  # noqa: E402
from hb_real_layer import load_layer  # noqa: E402
from m3_gemv_oproj import quant_act  # noqa: E402
from m3_real_attention import err  # noqa: E402

Q16 = 65536.0
I32_MIN = -(1 << 31)
I32_MAX = (1 << 31) - 1


def q16(x: np.ndarray) -> np.ndarray:
    return np.clip(
        np.rint(np.asarray(x, dtype=np.float64) * Q16), I32_MIN, I32_MAX
    ).astype(np.int64)


def write_hex(path: Path, values: np.ndarray, width: int) -> None:
    mask = (1 << (4 * width)) - 1
    with path.open("w", encoding="ascii") as f:
        for v in np.asarray(values).reshape(-1):
            f.write(f"{int(v) & mask:0{width}x}\n")


def read_hex(path: Path) -> np.ndarray:
    vals = [
        int(line.strip(), 16)
        for line in path.read_text(encoding="ascii").splitlines()
        if line.strip()
    ]
    out = np.asarray(vals, dtype=np.int64)
    return np.where(out >= (1 << 31), out - (1 << 32), out)


def dots_and_sx(t, x: np.ndarray) -> tuple[np.ndarray, np.float32]:
    xq, sx = quant_act(x)
    n, kp = t.q.shape
    ng = kp // t.group
    if xq.size < kp:
        xq = np.pad(xq, (0, kp - xq.size))
    xg = xq.reshape(ng, t.group).astype(np.int64)
    qg = t.q.reshape(n, ng, t.group).astype(np.int64)
    return np.einsum("gk,ogk->og", xg, qg, optimize=True), sx


def choose_shift(scales: np.ndarray, sx: float) -> tuple[int, np.ndarray]:
    combined = np.abs(scales.astype(np.float64) * float(sx))
    maxc = float(combined.max()) if combined.size else 0.0
    if maxc == 0.0:
        e = 48
    else:
        e = int(np.floor(np.log2((1 << 20) / maxc)))
    e = max(16, min(60, e))
    for _ in range(32):
        sq = np.rint(scales.astype(np.float64) * float(sx) * (2.0**e)).astype(np.int64)
        if int(np.max(np.abs(sq))) <= I32_MAX:
            return e, sq
        e -= 1
    raise SystemExit("cannot fit scale_q into signed 32 bits")


def run_sim(prefix: Path, shift: int, g: int) -> None:
    subprocess.run(
        [
            "powershell",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            str(HERE.parent / "rtl" / "run_scale_resid.ps1"),
            "-Prefix",
            prefix.name,
            "-Shift",
            str(shift),
            "-G",
            str(g),
            "-N",
            "4096",
        ],
        cwd=ROOT,
        check=True,
    )


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--qkv-dir", default="build/repro/hummingbird/m3_qkv")
    ap.add_argument("--gemv-dir", default="build/repro/hummingbird/gemv_qkv")
    ap.add_argument("--layer-dir", default="build/repro/hummingbird/m1/layer0")
    ap.add_argument("--out", default="build/repro/hummingbird/spu/scale_resid")
    ap.add_argument("--reuse", action="store_true")
    args = ap.parse_args()

    d = Path(args.qkv_dir)
    gd = Path(args.gemv_dir)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    z = np.load(d / "m3_all_vectors.npz")
    o = np.load(gd / "m3_gemv_oproj.npz")
    f = np.load(gd / "m3_gemv_ffn.npz")
    orep = json.loads((gd / "m3_gemv_oproj.json").read_text(encoding="utf-8"))
    w = load_layer(Path(args.layer_dir))
    cfg = qwen3_8b()

    cases = {}
    t = w["attn_output"]
    for name in ("case0", "case1"):
        resid = z["x0"] if name == "case0" else z["y0"]
        cases[f"oproj_{name}"] = {
            "tensor": "attn_output",
            "dots": np.asarray(o[f"dots_{name}_rtl"], dtype=np.int64),
            "scales": t.scales,
            "resid": resid,
            "expected": (resid + o[f"y_{name}_rtl"]).astype(np.float32),
            "sx": float(orep["cases"][name]["gemv"]["sx"]),
            "g": 32,
        }

    t = w["ffn_down"]
    for name in ("case0", "case1"):
        y_o = o[f"y_{name}_rtl"]
        resid = (
            (z["x0"] + y_o).astype(np.float32)
            if name == "case0"
            else (z["y0"] + y_o).astype(np.float32)
        )
        x = np.asarray(f[f"ffn_in_{name}"], dtype=np.float32)
        dots, sx = dots_and_sx(t, x)
        cases[f"down_{name}"] = {
            "tensor": "ffn_down",
            "dots": dots,
            "scales": t.scales,
            "resid": resid,
            "expected": (resid + t.linear(x)).astype(np.float32),
            "sx": float(sx),
            "g": 96,
        }

    report = {"op": "scale_resid", "q16": True, "cases": {}}
    for name, c in cases.items():
        shift, scale_q = choose_shift(c["scales"], c["sx"])
        dots = c["dots"]
        resid = c["resid"]
        expected = c["expected"]
        acc = (dots.astype(np.int64) * scale_q).sum(axis=1)
        yq = (acc >> (shift - 16)) + q16(resid)
        eq = q16(expected)
        prefix = out / name
        write_hex(out / f"{name}.dot.hex", dots, 12)
        write_hex(out / f"{name}.scale.hex", scale_q, 8)
        write_hex(out / f"{name}.resid.hex", q16(resid), 8)
        write_hex(out / f"{name}.expected.hex", eq, 8)
        if not (args.reuse and Path(str(prefix) + ".rtl.hex").exists()):
            run_sim(prefix, shift, c["g"])
        rq = read_hex(Path(str(prefix) + ".rtl.hex"))
        if rq.size != dots.shape[0]:
            raise SystemExit(f"{name}: RTL has {rq.size}, expected {dots.shape[0]}")
        diff = rq - eq
        report["cases"][name] = {
            "tensor": c["tensor"],
            "n": int(rq.size),
            "g": int(c["g"]),
            "shift": int(shift),
            "sx": float(c["sx"]),
            "scale_q_abs_max": int(np.max(np.abs(scale_q))),
            "max_abs_q16": int(np.max(np.abs(diff))),
            "mismatches": int(np.count_nonzero(diff)),
            "rtl_vs_float": err(rq.astype(np.float64) / Q16, expected),
        }
        print(
            f"{name}: n={rq.size} g={c['g']} shift={shift} "
            f"max_abs_q16={report['cases'][name]['max_abs_q16']} "
            f"cos={report['cases'][name]['rtl_vs_float']['cosine']}"
        )

    (out / "scale_resid.json").write_text(
        json.dumps(report, indent=2), encoding="utf-8"
    )
    print(json.dumps(report, ensure_ascii=False))
    ok = all(c["rtl_vs_float"]["cosine"] > 0.999 for c in report["cases"].values())
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
