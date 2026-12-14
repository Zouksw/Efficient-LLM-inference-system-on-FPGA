#!/usr/bin/env python3
"""Compose the layer-0 SPU block outputs with the existing RTL layer pipeline.

The four SPU blocks were run in xsim on real layer-0 data.  This script reads
their RTL dumps and checks the composed layer output against the float layer.
It deliberately reports that q/k/v and gate/up GEMV were not rerun with the
RTL SPU activations; the block-level RTL evidence is separate from that gap.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE))

from m3_real_attention import err  # noqa: E402

Q16 = 65536.0


def read_q16(path: Path) -> np.ndarray:
    vals = [
        int(line.strip(), 16)
        for line in path.read_text(encoding="ascii").splitlines()
        if line.strip()
    ]
    a = np.asarray(vals, dtype=np.int64)
    a = np.where(a >= (1 << 31), a - (1 << 32), a)
    return a.astype(np.float64) / Q16


def main() -> int:
    base = ROOT / "build/repro/hummingbird"
    spu = base / "spu"
    z = np.load(base / "m3_qkv/m3_all_vectors.npz")
    o = np.load(base / "gemv_qkv/m3_gemv_oproj.npz")
    f = np.load(base / "gemv_qkv/m3_gemv_ffn.npz")
    rms = json.loads((spu / "rmsnorm/rmsnorm.json").read_text(encoding="utf-8"))
    nr = json.loads((spu / "norm_rope/norm_rope.json").read_text(encoding="utf-8"))
    silu_j = json.loads((spu / "silu/silu.json").read_text(encoding="utf-8"))
    sr = json.loads((spu / "scale_resid/scale_resid.json").read_text(encoding="utf-8"))

    report = {
        "blocks": {
            "rmsnorm": rms,
            "norm_rope": nr,
            "silu": silu_j,
            "scale_resid": sr,
        },
        "cases": {},
    }
    for name in ("case0", "case1"):
        x = z["x0"] if name == "case0" else z["y0"]
        ref = z["y0"] if name == "case0" else z["y1"]
        x1_host = (x + o[f"y_{name}_rtl"]).astype(np.float32)
        oproj_rtl = read_q16(spu / "scale_resid" / f"oproj_{name}.rtl.hex").astype(
            np.float32
        )
        down_rtl = read_q16(spu / "scale_resid" / f"down_{name}.rtl.hex").astype(
            np.float32
        )
        # down_rtl is x1_host + down.  Move its residual to the RTL o_proj x1.
        layer_rtl = (down_rtl + (oproj_rtl - x1_host)).astype(np.float32)
        # The unadjusted RTL down output is also reported; its residual is the
        # host x1 because spu_scale_resid was fed host x1 for this run.
        report["cases"][name] = {
            "layer_rtl": err(layer_rtl, ref),
            "layer_rtl_max_abs": float(np.max(np.abs(layer_rtl - ref))),
            "layer_down_rtl": err(down_rtl, ref),
            "oproj_rtl_vs_host": err(oproj_rtl, x1_host),
            "x1_norm": [
                round(float(np.linalg.norm(oproj_rtl)), 6),
                round(float(np.linalg.norm(x1_host)), 6),
            ],
        }
        print(
            f"{name}: layer cos {report['cases'][name]['layer_rtl']['cosine']} "
            f"max_abs {report['cases'][name]['layer_rtl_max_abs']}"
        )
    (spu / "m3_spu_layer.json").write_text(
        json.dumps(report, indent=2), encoding="utf-8"
    )
    print(json.dumps(report["cases"], ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
