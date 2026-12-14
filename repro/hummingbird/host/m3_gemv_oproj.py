#!/usr/bin/env python3
"""Run the real layer-0 o_proj on hb_gemv and compare with W4Tensor.linear.

The GEMV uses the existing group-128 W4 weights unchanged: 128 output channels
per AXPY beat, one INT24 activation scalar per beat, 128 beats per group.  The
host applies scale[o,g]*sx and sums the 32 groups, so the integer dots must be
bit-exact with the host contract.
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

from hb_decode import rmsnorm, silu  # noqa: E402
from hb_format import INT24_MAX, qwen3_8b  # noqa: E402
from hb_real_layer import load_layer  # noqa: E402
from m3_layer_cosim import dequant_ctx, read_int48  # noqa: E402
from m3_real_attention import err  # noqa: E402

LANES = 128
DIM = 128
Q_HEADS = 32
MASK24 = (1 << 24) - 1
MASK48 = (1 << 48) - 1


def quant_act(x: np.ndarray) -> tuple[np.ndarray, np.float32]:
    """Exactly the activation quantization in W4Tensor.linear (float32)."""
    x = np.asarray(x, dtype=np.float32).reshape(-1)
    sx = np.float32(np.max(np.abs(x)) / float(INT24_MAX))
    if sx == 0.0:
        sx = np.float32(1.0)
    xq = np.clip(np.rint(x / sx), -INT24_MAX, INT24_MAX).astype(np.int64)
    return xq, sx


def write_gemv_streams(t, x: np.ndarray, prefix: Path) -> tuple[np.ndarray, np.float32]:
    """Write w/x/dots hex for one tensor and return [N, ng] expected dots."""
    xq, sx = quant_act(x)
    n, kp = t.q.shape
    ng = kp // t.group
    nblocks = n // LANES
    if n % LANES:
        raise SystemExit(f"{n} is not a multiple of {LANES}")
    if xq.size != t.k:
        raise SystemExit(f"x has {xq.size} values, tensor k={t.k}")
    if xq.size < kp:
        xq = np.pad(xq, (0, kp - xq.size))

    q = t.q.astype(np.int8)
    dots = np.empty((n, ng), dtype=np.int64)

    wpath = Path(str(prefix) + ".w.hex")
    with wpath.open("w", encoding="ascii") as fw:
        for g in range(ng):
            xg = xq[g * t.group : (g + 1) * t.group]
            for ob in range(nblocks):
                block = q[
                    ob * LANES : (ob + 1) * LANES,
                    g * t.group : (g + 1) * t.group,
                ]
                dots[ob * LANES : (ob + 1) * LANES, g] = block.astype(np.int64) @ xg
                # One 128-byte beat per k, lane 127 first and lane 0 last so
                # $readmemh puts lane 0 in w[7:0].  No nibble unpack in the TB.
                stream = block.T  # [128 k, 128 lanes]
                fw.write(
                    "\n".join(
                        row[::-1].astype(np.uint8).tobytes().hex() for row in stream
                    )
                    + "\n"
                )

    with open(Path(str(prefix) + ".x.hex"), "w", encoding="ascii") as fx:
        for v in xq:
            fx.write(f"{int(v) & MASK24:06x}\n")

    dots_flat = dots.reshape(nblocks, LANES, ng).transpose(2, 0, 1).reshape(-1)
    with open(Path(str(prefix) + ".dots.hex"), "w", encoding="ascii") as fd:
        for v in dots_flat:
            fd.write(f"{int(v) & MASK48:012x}\n")

    meta = {
        "prefix": prefix.name,
        "n_out": int(n),
        "n_groups": int(ng),
        "n_blocks": int(nblocks),
        "k": int(t.k),
        "group": int(t.group),
        "sx": float(sx),
        "beats": int(ng * nblocks * LANES),
        "dot_abs_max": int(np.abs(dots).max()),
    }
    Path(str(prefix) + ".meta.json").write_text(
        json.dumps(meta, indent=2), encoding="utf-8"
    )
    return dots, sx


def run_sim(
    prefix: Path, n_out: int, n_groups: int, max_beats: int, behav: bool = False
) -> None:
    script = HERE.parent / "rtl" / "run_gemv.ps1"
    parent = prefix.parent.resolve()
    try:
        build_dir = parent.relative_to(ROOT.resolve()).as_posix()
    except ValueError:
        build_dir = str(parent)
    cmd = [
        "powershell",
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        str(script),
        "-BuildDir",
        build_dir,
        "-Prefix",
        prefix.name,
        "-NOut",
        str(n_out),
        "-NGroups",
        str(n_groups),
        "-MaxBeats",
        str(max_beats),
    ]
    if behav:
        cmd.append("-Behav")
    subprocess.run(cmd, cwd=ROOT, check=True)


def read_rtl_dots(prefix: Path, n_out: int, n_groups: int) -> np.ndarray:
    raw = read_int48(Path(str(prefix) + ".rtl.hex"))
    nblocks = n_out // LANES
    if raw.size != n_groups * n_out:
        raise SystemExit(
            f"{prefix.name}: RTL dump has {raw.size}, expected {n_groups * n_out}"
        )
    return (
        raw.reshape(n_groups, nblocks, LANES)
        .transpose(1, 2, 0)
        .reshape(n_out, n_groups)
    )


def apply_scales(t, dots: np.ndarray, sx: np.float32) -> np.ndarray:
    y = (dots.astype(np.float32) * t.scales.astype(np.float32)).sum(axis=1)
    return (y * sx).astype(np.float32)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--dir", default="build/repro/hummingbird/m3")
    ap.add_argument("--gemv-dir", default="build/repro/hummingbird/gemv")
    ap.add_argument("--layer-dir", default="build/repro/hummingbird/m1/layer0")
    ap.add_argument(
        "--reuse",
        action="store_true",
        help="reuse an existing PREFIX.rtl.hex instead of rerunning xsim",
    )
    ap.add_argument(
        "--behav",
        action="store_true",
        help="use the cycle-accurate DSP model for the GEMV run",
    )
    args = ap.parse_args()

    d = Path(args.dir)
    gd = Path(args.gemv_dir)
    gd.mkdir(parents=True, exist_ok=True)

    z = np.load(d / "m3_all_vectors.npz")
    w = load_layer(Path(args.layer_dir))
    cfg = qwen3_8b()
    t = w["attn_output"]

    raw0 = read_int48(d / "m3_layer_case0_rtl.hex")
    raw1 = read_int48(d / "m3_layer_case1_rtl.hex")
    vscales = z["vscales"]
    contexts = {
        "case0": dequant_ctx(raw0, vscales),
        "case1": dequant_ctx(raw1, vscales),
    }
    resid = {"case0": z["x0"], "case1": z["y0"]}
    yref = {"case0": z["y0"], "case1": z["y1"]}
    valid_len = {"case0": 1, "case1": 2}

    report = {"tensor": "attn_output", "cases": {}}
    out_npz = {}
    n, kp = t.q.shape
    ng = kp // t.group
    nblocks = n // LANES
    max_beats = ng * nblocks * LANES

    for name, ctx in contexts.items():
        prefix = gd / f"oproj_{name}"
        dots, sx = write_gemv_streams(t, ctx, prefix)
        rtl_path = Path(str(prefix) + ".rtl.hex")
        if not (args.reuse and rtl_path.exists()):
            run_sim(prefix, n, ng, max_beats, args.behav)
        else:
            print(f"{name}: reusing {rtl_path.name}")
        rtl = read_rtl_dots(prefix, n, ng)

        diff = rtl - dots
        mismatches = int(np.count_nonzero(diff))
        y_rtl = apply_scales(t, rtl, sx)
        y_host = t.linear(ctx.reshape(-1))
        x_rtl = (resid[name] + y_rtl).astype(np.float32)
        x_host = (resid[name] + y_host).astype(np.float32)

        h = (rmsnorm(x_rtl, cfg.eps) * w["ffn_norm"]).astype(np.float32)
        gate = w["ffn_gate"].linear(h)
        up = w["ffn_up"].linear(h)
        layer_rtl = (x_rtl + w["ffn_down"].linear(silu(gate) * up)).astype(np.float32)

        hh = (rmsnorm(x_host, cfg.eps) * w["ffn_norm"]).astype(np.float32)
        gate_h = w["ffn_gate"].linear(hh)
        up_h = w["ffn_up"].linear(hh)
        layer_host = (x_host + w["ffn_down"].linear(silu(gate_h) * up_h)).astype(
            np.float32
        )

        out_npz[f"y_{name}_rtl"] = y_rtl
        out_npz[f"dots_{name}_rtl"] = rtl
        report["cases"][name] = {
            "valid_len": valid_len[name],
            "gemv": {
                "checked": int(rtl.size),
                "mismatches": mismatches,
                "max_abs": int(np.abs(diff).max()) if rtl.size else 0,
                "sx": float(sx),
                "dot_abs_max": int(np.abs(rtl).max()),
                "beats": int(max_beats),
            },
            "oproj_y": err(y_rtl, y_host),
            "layer_rtl_oproj": err(layer_rtl, yref[name]),
            "layer_host_oproj": err(layer_host, yref[name]),
            "layer_norm": [
                round(float(np.linalg.norm(layer_rtl)), 6),
                round(float(np.linalg.norm(yref[name])), 6),
            ],
        }
        print(
            f"{name}: dots {mismatches} mismatches, "
            f"oproj y cos {report['cases'][name]['oproj_y']['cosine']}, "
            f"layer rtl cos {report['cases'][name]['layer_rtl_oproj']['cosine']}"
        )

    (gd / "m3_gemv_oproj.json").write_text(
        json.dumps(report, indent=2), encoding="utf-8"
    )
    np.savez(gd / "m3_gemv_oproj.npz", **out_npz)
    print(json.dumps(report, ensure_ascii=False))
    return (
        0 if all(c["gemv"]["mismatches"] == 0 for c in report["cases"].values()) else 1
    )


if __name__ == "__main__":
    raise SystemExit(main())
