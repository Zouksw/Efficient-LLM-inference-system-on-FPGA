#!/usr/bin/env python3
"""End-to-end layer-0 co-sim with the RTL SPU activations.

Pipeline per position:
  RTL RMSNorm h -> hb_gemv q/k/v -> RTL q/k norm+RoPE -> RTL attention
  -> hb_gemv o_proj -> RTL scale+residual -> RTL RMSNorm ffn
  -> hb_gemv gate/up -> RTL scale+residual -> RTL SwiGLU
  -> hb_gemv down -> RTL scale+residual -> layer.

With `--rtl-swiglu`, the elementwise silu(gate)*up multiply is also in RTL;
the host only orchestrates.  Every GEMV uses the RTL h/q/k/SwiGLU/scale
outputs from this run.
"""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE))

from hb_decode import rmsnorm, rope, silu  # noqa: E402
from hb_format import qwen3_8b  # noqa: E402
from hb_real_layer import load_layer  # noqa: E402
from m3_gemv_oproj import (  # noqa: E402
    quant_act,
    read_rtl_dots,
    run_sim as gemv_run,
    write_gemv_streams,
)
from m3_gemv_qkv import (  # noqa: E402
    Q_SCALE,
    combine_qkv,
    run_position,
    split_qkv,
)
from m3_layer_attention import (  # noqa: E402
    build_case,
    quant_i8,
    quant_q,
    write_vectors,
)
from m3_layer_cosim import dequant_ctx, read_int48  # noqa: E402
from m3_real_attention import (  # noqa: E402
    DIM,
    err,
    head_norm,
    write_hex as write_hex_raw,
)
from spu_scale_resid import choose_shift  # noqa: E402

Q16 = 65536.0
I32_MIN = -(1 << 31)
I32_MAX = (1 << 31) - 1


def q16(x: np.ndarray) -> np.ndarray:
    return np.clip(
        np.rint(np.asarray(x, dtype=np.float64) * Q16), I32_MIN, I32_MAX
    ).astype(np.int64)


def write_hex(path: Path, values: np.ndarray, width: int) -> None:
    write_hex_raw(path, np.asarray(values).reshape(-1).tolist(), width)


def read_q16(path: Path) -> np.ndarray:
    vals = [
        int(line.strip(), 16)
        for line in Path(path).read_text(encoding="ascii").splitlines()
        if line.strip()
    ]
    a = np.asarray(vals, dtype=np.int64)
    a = np.where(a >= (1 << 31), a - (1 << 32), a)
    return a.astype(np.float64) / Q16


def run_ps(script: Path, *args: str) -> None:
    subprocess.run(
        [
            "powershell",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            str(script),
            *args,
        ],
        cwd=ROOT,
        check=True,
    )


def lut(spu: Path, op: str, name: str) -> Path:
    p = spu / op / name
    if not p.exists():
        raise SystemExit(f"missing LUT {p}")
    return p


def run_rmsnorm_rtl(
    x: np.ndarray, w: np.ndarray, prefix: Path, spu: Path
) -> tuple[np.ndarray, np.ndarray]:
    h = (rmsnorm(x, 1e-6) * w).astype(np.float32)
    write_hex(Path(str(prefix) + ".x.hex"), q16(x), 8)
    write_hex(Path(str(prefix) + ".w.hex"), q16(w), 8)
    write_hex(Path(str(prefix) + ".expected.hex"), q16(h), 8)
    shutil.copyfile(
        lut(spu, "rmsnorm", "rsqrt_lut.hex"), Path(str(prefix) + ".lut.hex")
    )
    run_ps(HERE.parent / "rtl" / "run_rmsnorm.ps1", "-Prefix", prefix.name)
    return read_q16(Path(str(prefix) + ".rtl.hex")).astype(np.float32), h


def run_norm_rope_rtl(
    qraw: np.ndarray,
    kraw: np.ndarray,
    w,
    pos: int,
    prefix: Path,
    spu: Path,
    cfg,
) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    half = cfg.head_dim // 2
    inv = cfg.rope_theta ** (-np.arange(half, dtype=np.float64) / half)
    ang = pos * inv
    cos, sin = np.cos(ang), np.sin(ang)
    write_hex(Path(str(prefix) + ".q.hex"), q16(qraw), 8)
    write_hex(Path(str(prefix) + ".k.hex"), q16(kraw), 8)
    write_hex(Path(str(prefix) + ".wq.hex"), q16(w["attn_q_norm"]), 8)
    write_hex(Path(str(prefix) + ".wk.hex"), q16(w["attn_k_norm"]), 8)
    write_hex(Path(str(prefix) + ".cos.hex"), q16(cos), 8)
    write_hex(Path(str(prefix) + ".sin.hex"), q16(sin), 8)
    write_hex(
        Path(str(prefix) + ".q.expected.hex"), np.zeros(qraw.size, dtype=np.int64), 8
    )
    write_hex(
        Path(str(prefix) + ".k.expected.hex"), np.zeros(kraw.size, dtype=np.int64), 8
    )
    shutil.copyfile(
        lut(spu, "norm_rope", "rsqrt_lut.hex"), Path(str(prefix) + ".lut.hex")
    )
    run_ps(HERE.parent / "rtl" / "run_norm_rope.ps1", "-Prefix", prefix.name)

    qr = (
        read_q16(Path(str(prefix) + ".q.rtl.hex"))
        .astype(np.float32)
        .reshape(cfg.q_heads, cfg.head_dim)
    )
    kr = (
        read_q16(Path(str(prefix) + ".k.rtl.hex"))
        .astype(np.float32)
        .reshape(cfg.kv_heads, cfg.head_dim)
    )
    qh = np.stack(
        [
            rope(head_norm(qraw[i], w["attn_q_norm"], cfg.eps), pos, cfg.rope_theta)
            for i in range(cfg.q_heads)
        ]
    )
    kh = np.stack(
        [
            rope(head_norm(kraw[i], w["attn_k_norm"], cfg.eps), pos, cfg.rope_theta)
            for i in range(cfg.kv_heads)
        ]
    )
    return qr, kr, qh.astype(np.float32), kh.astype(np.float32)


def run_silu_rtl(x: np.ndarray, prefix: Path, spu: Path) -> np.ndarray:
    write_hex(Path(str(prefix) + ".x.hex"), q16(x), 8)
    write_hex(Path(str(prefix) + ".expected.hex"), q16(silu(x)), 8)
    shutil.copyfile(lut(spu, "silu", "silu_lut.hex"), Path(str(prefix) + ".lut.hex"))
    run_ps(HERE.parent / "rtl" / "run_silu.ps1", "-Prefix", prefix.name)
    return read_q16(Path(str(prefix) + ".rtl.hex")).astype(np.float32)


def run_swiglu_rtl(
    gate: np.ndarray, up: np.ndarray, prefix: Path, spu: Path
) -> np.ndarray:
    expected = (silu(gate) * up).astype(np.float32)
    write_hex(Path(str(prefix) + ".gate.hex"), q16(gate), 8)
    write_hex(Path(str(prefix) + ".up.hex"), q16(up), 8)
    write_hex(Path(str(prefix) + ".expected.hex"), q16(expected), 8)
    shutil.copyfile(lut(spu, "silu", "silu_lut.hex"), Path(str(prefix) + ".lut.hex"))
    run_ps(HERE.parent / "rtl" / "run_swiglu.ps1", "-Prefix", prefix.name)
    return read_q16(Path(str(prefix) + ".rtl.hex")).astype(np.float32)


def run_scale_rtl(
    t,
    dots: np.ndarray,
    resid: np.ndarray,
    sx: float,
    prefix: Path,
    expected: np.ndarray,
    g: int,
) -> tuple[np.ndarray, dict]:
    shift, scale_q = choose_shift(t.scales, sx)
    n = int(t.q.shape[0])
    write_hex(Path(str(prefix) + ".dot.hex"), dots, 12)
    write_hex(Path(str(prefix) + ".scale.hex"), scale_q, 8)
    write_hex(Path(str(prefix) + ".resid.hex"), q16(resid), 8)
    write_hex(Path(str(prefix) + ".expected.hex"), q16(expected), 8)
    run_ps(
        HERE.parent / "rtl" / "run_scale_resid.ps1",
        "-Prefix",
        prefix.name,
        "-Shift",
        str(shift),
        "-G",
        str(g),
        "-N",
        str(n),
    )
    y = read_q16(Path(str(prefix) + ".rtl.hex")).astype(np.float32)
    acc = (dots.astype(np.int64) * scale_q).sum(axis=1)
    yq = (acc >> (shift - 16)) + q16(resid)
    return y, {
        "n": n,
        "g": g,
        "shift": shift,
        "scale_q_abs_max": int(np.max(np.abs(scale_q))),
        "mismatches": int(np.count_nonzero(q16(y) - yq)),
        "max_abs_q16": int(np.max(np.abs(q16(y) - yq))),
        "rtl_vs_float": err(y, expected),
    }


def run_gemv_tensor(
    t, x: np.ndarray, prefix: Path
) -> tuple[np.ndarray, np.ndarray, float]:
    dots, sx = write_gemv_streams(t, x, prefix)
    n, kp = t.q.shape
    ng = kp // t.group
    max_beats = (n // 128) * ng * 128
    gemv_run(prefix, n, ng, max_beats, True)
    rtl = read_rtl_dots(prefix, n, ng)
    return rtl, dots, float(sx)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--src-dir", default="build/repro/hummingbird/m3_qkv")
    ap.add_argument("--out", default="build/repro/hummingbird/m3_spu")
    ap.add_argument("--gemv-dir", default="build/repro/hummingbird/gemv_spu")
    ap.add_argument("--spu-dir", default="build/repro/hummingbird/spu")
    ap.add_argument("--layer-dir", default="build/repro/hummingbird/m1/layer0")
    ap.add_argument(
        "--rtl-swiglu",
        action="store_true",
        help="use hb_swiglu for silu(gate)*up instead of the host multiply",
    )
    args = ap.parse_args()

    src = Path(args.src_dir)
    out = Path(args.out)
    gd = Path(args.gemv_dir)
    spu = Path(args.spu_dir)
    out.mkdir(parents=True, exist_ok=True)
    gd.mkdir(parents=True, exist_ok=True)
    z = np.load(src / "m3_all_vectors.npz")
    w = load_layer(Path(args.layer_dir))
    cfg = qwen3_8b()
    combined = combine_qkv(w)
    shifts = z["shifts"].astype(np.int32)
    kscales = z["kscales"]
    vscales = z["vscales"]

    report = {"pipeline": "RTL SPU -> hb_gemv -> RTL attention -> RTL SPU", "cases": {}}
    pos = {}
    for name, x, p in (("case0", z["x0"], 0), ("case1", z["y0"], 1)):
        h_attn = read_q16(spu / "rmsnorm" / f"attn_{name}.rtl.hex").astype(np.float32)
        y, _, qkv_info = run_position(combined, h_attn, gd / f"qkv_{name}", True, True)
        qr, kr, vr = split_qkv(y, cfg)
        qf, kf, qh, kh = run_norm_rope_rtl(
            qr, kr, w, p, spu / "norm_rope" / f"full_{name}", spu, cfg
        )
        vh = w["attn_v"].linear(h_attn).reshape(cfg.kv_heads, cfg.head_dim)
        qi = quant_q(qf, Q_SCALE)
        kq = np.stack([quant_i8(kf[h], kscales[h]) for h in range(cfg.kv_heads)])
        vq = np.stack([quant_i8(vr[h], vscales[h]) for h in range(cfg.kv_heads)])
        pos[name] = {
            "x": x,
            "h": h_attn,
            "qf": qf,
            "kf": kf,
            "vf": vr,
            "qi": qi,
            "kq": kq,
            "vq": vq,
            "info": {
                "qkv": qkv_info,
                "q_final_vs_host": err(qf, qh),
                "k_final_vs_host": err(kf, kh),
                "v_raw_vs_host": err(vr, vh),
                "q_int_mismatches": int(np.count_nonzero(qi != z[f"q{p}i"])),
                "k_int_mismatches": int(np.count_nonzero(kq != z[f"k{p}i"])),
                "v_int_mismatches": int(np.count_nonzero(vq != z[f"v{p}i"])),
            },
        }

    zero = np.zeros(DIM, dtype=np.int64)
    k0_pad = [np.stack([pos["case0"]["kq"][h], zero]) for h in range(cfg.kv_heads)]
    v0_pad = [np.stack([pos["case0"]["vq"][h], zero]) for h in range(cfg.kv_heads)]
    qi0, exp0, _ = build_case(cfg, pos["case0"]["qf"], k0_pad, v0_pad, shifts, 1)
    k1_two = [
        np.stack([pos["case0"]["kq"][h], pos["case1"]["kq"][h]])
        for h in range(cfg.kv_heads)
    ]
    v1_two = [
        np.stack([pos["case0"]["vq"][h], pos["case1"]["vq"][h]])
        for h in range(cfg.kv_heads)
    ]
    qi1, exp1, _ = build_case(cfg, pos["case1"]["qf"], k1_two, v1_two, shifts, 2)
    write_vectors(out, "case0", qi0, k0_pad, v0_pad, exp0, shifts)
    write_vectors(out, "case1", qi1, k1_two, v1_two, exp1, shifts)
    write_hex(out / "m3_all_shifts.hex", shifts, 2)
    np.savez(
        out / "m3_all_vectors.npz",
        x0=z["x0"],
        y0=z["y0"],
        y1=z["y1"],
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
    run_ps(
        HERE.parent / "rtl" / "run_m3_qkv.ps1",
        "-BuildDir",
        out.resolve().relative_to(ROOT.resolve()).as_posix(),
    )
    raw0 = read_int48(out / "m3_layer_case0_rtl.hex")
    raw1 = read_int48(out / "m3_layer_case1_rtl.hex")
    expv = {"case0": (exp0, raw0), "case1": (exp1, raw1)}

    for name, res_idx in (("case0", 0), ("case1", 1)):
        x = pos[name]["x"]
        raw = expv[name][1]
        expected = expv[name][0]
        info = pos[name]["info"]
        info["attention"] = {
            "checked": int(raw.size),
            "mismatches": int(np.count_nonzero(raw - expected.reshape(-1))),
            "max_abs": int(np.max(np.abs(raw - expected.reshape(-1)))),
        }
        ctx = dequant_ctx(raw, vscales)

        t = w["attn_output"]
        ctxv = ctx.reshape(-1)
        dots, _, sx = run_gemv_tensor(t, ctxv, gd / f"oproj_{name}")
        expected_x1 = (x + t.linear(ctxv)).astype(np.float32)
        x1, info["oproj"] = run_scale_rtl(
            t, dots, x, sx, spu / "scale_resid" / f"full_oproj_{name}", expected_x1, 32
        )

        hffn, _ = run_rmsnorm_rtl(
            x1, w["ffn_norm"], spu / "rmsnorm" / f"full_ffn_{name}", spu
        )
        gate_rtl = {}
        for proj in ("gate", "up"):
            tt = w[f"ffn_{proj}"]
            d, _, ss = run_gemv_tensor(tt, hffn, gd / f"{proj}_{name}")
            e = tt.linear(hffn).astype(np.float32)
            gate_rtl[proj], info[proj] = run_scale_rtl(
                tt,
                d,
                np.zeros(tt.q.shape[0], dtype=np.float32),
                ss,
                spu / "scale_resid" / f"full_{proj}_{name}",
                e,
                32,
            )
        if args.rtl_swiglu:
            ffn_in = run_swiglu_rtl(
                gate_rtl["gate"],
                gate_rtl["up"],
                spu / "swiglu" / f"full_{name}",
                spu,
            )
            sref = (silu(gate_rtl["gate"]) * gate_rtl["up"]).astype(np.float32)
            sdiff = np.abs(q16(ffn_in) - q16(sref))
            info["swiglu"] = {
                "max_abs_q16": int(np.max(sdiff)),
                "mismatches": int(np.count_nonzero(sdiff)),
                "rtl_vs_float": err(ffn_in, sref),
            }
        else:
            silu_gate = run_silu_rtl(
                gate_rtl["gate"], spu / "silu" / f"full_gate_{name}", spu
            )
            ffn_in = (silu_gate * gate_rtl["up"]).astype(np.float32)

        td = w["ffn_down"]
        d, _, ss = run_gemv_tensor(td, ffn_in, gd / f"down_{name}")
        expected_layer = (x1 + td.linear(ffn_in)).astype(np.float32)
        layer, info["down"] = run_scale_rtl(
            td, d, x1, ss, spu / "scale_resid" / f"full_down_{name}", expected_layer, 96
        )
        info["layer"] = err(layer, z["y0"] if name == "case0" else z["y1"])
        info["layer_max_abs"] = float(
            np.max(np.abs(layer - (z["y0"] if name == "case0" else z["y1"])))
        )
        info["ffn_in_abs_max"] = float(np.max(np.abs(ffn_in)))
        report["cases"][name] = info
        print(
            f"{name}: attention {info['attention']['mismatches']} mismatch, "
            f"oproj {info['oproj']['max_abs_q16']} LSB, "
            f"gate {info['gate']['max_abs_q16']} up {info['up']['max_abs_q16']} "
            f"down {info['down']['max_abs_q16']} LSB, "
            f"layer cos {info['layer']['cosine']}"
        )

    (out / "m3_spu_full.json").write_text(
        json.dumps(report, indent=2), encoding="utf-8"
    )
    print(json.dumps(report["cases"], ensure_ascii=False))
    ok = all(
        c["attention"]["mismatches"] == 0
        and c["oproj"]["max_abs_q16"] <= 4
        and c["gate"]["max_abs_q16"] <= 4
        and c["up"]["max_abs_q16"] <= 4
        and c["down"]["max_abs_q16"] <= 4
        for c in report["cases"].values()
    )
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
