#!/usr/bin/env python3
"""Test hb_norm_rope (q/k RMSNorm + NeoX RoPE) on real layer-0 vectors."""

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
    write_hex(path, np.rint(Q16 / np.sqrt(m)).astype(np.int64))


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
            str(HERE.parent / "rtl" / "run_norm_rope.ps1"),
            "-Prefix",
            prefix.name,
        ],
        cwd=ROOT,
        check=True,
    )


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--qkv-dir", default="build/repro/hummingbird/m3_qkv")
    ap.add_argument("--layer-dir", default="build/repro/hummingbird/m1/layer0")
    ap.add_argument("--out", default="build/repro/hummingbird/spu/norm_rope")
    ap.add_argument("--reuse", action="store_true")
    args = ap.parse_args()

    d = Path(args.qkv_dir)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    z = np.load(d / "m3_all_vectors.npz")
    w = load_layer(Path(args.layer_dir))
    cfg = qwen3_8b()
    half = cfg.head_dim // 2
    inv = cfg.rope_theta ** (-np.arange(half, dtype=np.float64) / half)
    lut = out / "rsqrt_lut.hex"
    write_lut(lut)

    cases = {"pos0": (z["x0"], 0), "pos1": (z["y0"], 1)}
    report = {"op": "norm_rope", "q16": True, "cases": {}}
    for name, (x, pos) in cases.items():
        h = (rmsnorm(x, cfg.eps) * w["attn_norm"]).astype(np.float32)
        qraw = w["attn_q"].linear(h).reshape(cfg.q_heads, cfg.head_dim)
        kraw = w["attn_k"].linear(h).reshape(cfg.kv_heads, cfg.head_dim)
        ang = pos * inv
        cos = np.cos(ang)
        sin = np.sin(ang)
        qref = z[f"q{pos}"]
        kref = z[f"k{pos}"]

        prefix = out / name
        write_hex(out / f"{name}.q.hex", q16(qraw))
        write_hex(out / f"{name}.k.hex", q16(kraw))
        write_hex(out / f"{name}.wq.hex", q16(w["attn_q_norm"]))
        write_hex(out / f"{name}.wk.hex", q16(w["attn_k_norm"]))
        write_hex(out / f"{name}.cos.hex", q16(cos))
        write_hex(out / f"{name}.sin.hex", q16(sin))
        write_hex(out / f"{name}.q.expected.hex", q16(qref))
        write_hex(out / f"{name}.k.expected.hex", q16(kref))
        (out / f"{name}.lut.hex").write_text(
            lut.read_text(encoding="ascii"), encoding="ascii"
        )
        if not (args.reuse and Path(str(prefix) + ".q.rtl.hex").exists()):
            run_sim(prefix)

        qr = read_hex(Path(str(prefix) + ".q.rtl.hex"))
        kr = read_hex(Path(str(prefix) + ".k.rtl.hex"))
        qe = q16(qref).reshape(-1)
        ke = q16(kref).reshape(-1)
        report["cases"][name] = {
            "pos": pos,
            "q": {
                "n": int(qr.size),
                "max_abs_q16": int(np.max(np.abs(qr - qe))),
                "mismatches": int(np.count_nonzero(qr - qe)),
                "rtl_vs_float": err(qr.astype(np.float64) / Q16, qref.reshape(-1)),
            },
            "k": {
                "n": int(kr.size),
                "max_abs_q16": int(np.max(np.abs(kr - ke))),
                "mismatches": int(np.count_nonzero(kr - ke)),
                "rtl_vs_float": err(kr.astype(np.float64) / Q16, kref.reshape(-1)),
            },
        }
        print(
            f"{name}: q max_abs_q16={report['cases'][name]['q']['max_abs_q16']} "
            f"cos={report['cases'][name]['q']['rtl_vs_float']['cosine']}; "
            f"k max_abs_q16={report['cases'][name]['k']['max_abs_q16']} "
            f"cos={report['cases'][name]['k']['rtl_vs_float']['cosine']}"
        )

    (out / "norm_rope.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, ensure_ascii=False))
    ok = all(
        c[part]["rtl_vs_float"]["cosine"] > 0.999
        for c in report["cases"].values()
        for part in ("q", "k")
    )
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
