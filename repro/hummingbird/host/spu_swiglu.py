#!/usr/bin/env python3
"""Test hb_swiglu on the real layer-0 gate/up vectors."""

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

from hb_decode import silu  # noqa: E402
from m3_real_attention import err  # noqa: E402

Q16 = 65536.0
I32_MIN = -(1 << 31)
I32_MAX = (1 << 31) - 1


def q16(x: np.ndarray) -> np.ndarray:
    return np.clip(
        np.rint(np.asarray(x, dtype=np.float64) * Q16), I32_MIN, I32_MAX
    ).astype(np.int64)


def write_hex(path: Path, values: np.ndarray) -> None:
    with path.open("w", encoding="ascii") as f:
        for v in np.asarray(values).reshape(-1):
            f.write(f"{int(v) & 0xFFFFFFFF:08x}\n")


def read_hex(path: Path) -> np.ndarray:
    vals = [
        int(line.strip(), 16)
        for line in path.read_text(encoding="ascii").splitlines()
        if line.strip()
    ]
    out = np.asarray(vals, dtype=np.int64)
    return np.where(out >= (1 << 31), out - (1 << 32), out)


def run_sim(prefix: Path) -> None:
    subprocess.run(
        [
            "powershell",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            str(HERE.parent / "rtl" / "run_swiglu.ps1"),
            "-Prefix",
            prefix.name,
        ],
        cwd=ROOT,
        check=True,
    )


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--gemv-dir", default="build/repro/hummingbird/gemv_qkv")
    ap.add_argument("--silu-dir", default="build/repro/hummingbird/spu/silu")
    ap.add_argument("--out", default="build/repro/hummingbird/spu/swiglu")
    ap.add_argument("--reuse", action="store_true")
    args = ap.parse_args()

    gd = Path(args.gemv_dir)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    z = np.load(gd / "m3_gemv_ffn.npz")
    lut_src = Path(args.silu_dir) / "silu_lut.hex"
    lut_text = lut_src.read_text(encoding="ascii")

    report = {"op": "swiglu", "q16": True, "cases": {}}
    for name in ("case0", "case1"):
        gate = np.asarray(z[f"gate_{name}"], dtype=np.float32)
        up = np.asarray(z[f"up_{name}"], dtype=np.float32)
        expected = (silu(gate) * up).astype(np.float32)
        gq = q16(gate)
        uq = q16(up)
        eq = q16(expected)
        prefix = out / name
        write_hex(out / f"{name}.gate.hex", gq)
        write_hex(out / f"{name}.up.hex", uq)
        write_hex(out / f"{name}.expected.hex", eq)
        (out / f"{name}.lut.hex").write_text(lut_text, encoding="ascii")
        if not (args.reuse and Path(str(prefix) + ".rtl.hex").exists()):
            run_sim(prefix)
        rq = read_hex(Path(str(prefix) + ".rtl.hex"))
        if rq.size != gq.size:
            raise SystemExit(f"{name}: RTL has {rq.size}, expected {gq.size}")
        diff = rq - eq
        report["cases"][name] = {
            "n": int(gq.size),
            "max_abs_q16": int(np.max(np.abs(diff))),
            "mismatches": int(np.count_nonzero(diff)),
            "rtl_vs_float": err(rq.astype(np.float64) / Q16, expected),
        }
        print(
            f"{name}: n={gq.size} max_abs_q16={report['cases'][name]['max_abs_q16']} "
            f"cos={report['cases'][name]['rtl_vs_float']['cosine']}"
        )

    (out / "swiglu.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, ensure_ascii=False))
    ok = all(c["rtl_vs_float"]["cosine"] > 0.9999 for c in report["cases"].values())
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
