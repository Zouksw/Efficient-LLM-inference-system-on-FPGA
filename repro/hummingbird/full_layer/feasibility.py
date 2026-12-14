#!/usr/bin/env python3
"""Exact full-layer-pos0 feasibility numbers for hb_layer0_top at Qwen3-8B.

Counts follow the top's own FSM:
  S_PJ_ZERODOT      N*GMAX cycles per projection
  hb_gemv           N*ng beats (+ ~8 cycles per 128-output block)
  dot copy          N*ng cycles (one lane per cycle)
  S_PJ_SCL          N*GMAX cycles per projection
  S_PJ_RES          N cycles
  hb_scale_resid    N*(2*GMAX+1) cycles (it always walks GMAX groups)
  S_PJ_SRRD..RDC    3*N cycles

GMAX=96, NMAX=12288 for the full Qwen3-8B layer.  Memory is the sizes of the
instantiated hb_scale_resid arrays plus the top's activation buffers.  Board
capacity is from docs/board-reference.md: 912 BRAM x 36 Kib = 32.1 Mb,
UltraRAM = 0 on XCZU9EG.

If --wall is given (the projection run's wall.json), the measured xsim
cycles/second is used to project the full-layer wall time.  No full-layer xsim
is run here: the point of the file is to show why it cannot lead to a valid
ZU9EG implementation.
"""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]

H = 4096
Q_DIM = 4096
KV_DIM = 1024
I = 12288
GMAX = 96
GROUP = 128
NMAX = 12288
BRAM_BITS = 912 * 36 * 1024  # 33,619,968 bits (docs say 32.1 Mb)
URAM_BITS = 0  # ZU9EG has no UltraRAM
W4_BYTES = 192_937_984
SCALE_BYTES = 3_014_656

PROJECTIONS = [
    # name, N, K, ng
    ("q", Q_DIM, H, H // GROUP),
    ("k", KV_DIM, H, H // GROUP),
    ("v", KV_DIM, H, H // GROUP),
    ("o", H, Q_DIM, Q_DIM // GROUP),
    ("gate", I, H, H // GROUP),
    ("up", I, H, H // GROUP),
    ("down", H, I, I // GROUP),
]


def proj_cycles(n_out: int, ng: int) -> dict:
    nblocks = n_out // 128
    beats = n_out * ng
    overhead = nblocks * 8
    zero = n_out * GMAX
    copy = n_out * ng
    scl = n_out * GMAX
    resid = n_out
    sr = n_out * (2 * GMAX + 1) + 2
    readback = 3 * n_out
    # The 128-lane dot copy runs in S_PJ_GWAIT while hb_gemv streams the next
    # block (y_valid spacing is 136 cycles, copy is 128), so it is overlapped
    # and is not added to the projection total.
    total = zero + beats + overhead + scl + resid + sr + readback
    return {
        "n_out": n_out,
        "n_groups": ng,
        "n_blocks": nblocks,
        "gemv_beats": beats,
        "gemv_overhead": overhead,
        "zero_dot": zero,
        "dot_copy_overlapped": copy,
        "scale_stream": scl,
        "resid_write": resid,
        "scale_resid": sr,
        "readback": readback,
        "total": total,
    }


def parse_ramb36(path: Path) -> dict | None:
    """Read the RAMB36/FIFO row from a Vivado utilization report."""
    if not path.exists():
        return None
    for line in path.read_text(errors="replace").splitlines():
        if "RAMB36/FIFO*" not in line:
            continue
        parts = [p.strip() for p in line.split("|")]
        # ['', 'RAMB36/FIFO*', used, fixed, prohibited, available, util%, '']
        try:
            return {
                "source": str(path.relative_to(ROOT)),
                "ramb36_used": int(parts[2]),
                "ramb36_available": int(parts[5]),
                "util_pct": float(parts[6]),
            }
        except (ValueError, IndexError):
            return None
    return None


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument(
        "--out", default="build/repro/hummingbird/full_layer/feasibility.json"
    )
    ap.add_argument(
        "--wall", default="build/repro/hummingbird/full_layer/sim/wall.json"
    )
    ap.add_argument(
        "--real-layer",
        default="build/repro/hummingbird/full_layer/real_layer.json",
    )
    args = ap.parse_args()

    out = (ROOT / args.out).resolve()
    rows = []
    totals = {
        "gemv_beats": 0,
        "gemv_overhead": 0,
        "zero_dot": 0,
        "dot_copy_overlapped": 0,
        "scale_stream": 0,
        "resid_write": 0,
        "scale_resid": 0,
        "readback": 0,
        "total": 0,
    }
    for name, n, k, ng in PROJECTIONS:
        r = proj_cycles(n, ng)
        r.update(name=name, k=k)
        rows.append(r)
        for key in totals:
            totals[key] += r[key]

    entries = NMAX * GMAX
    dot_bits = entries * 48
    scl_bits = entries * 32
    r_bits = NMAX * 32
    y_bits = NMAX * 32
    sr_bits = dot_bits + scl_bits + r_bits + y_bits

    per_projection_bank = []
    for name, n, k, ng in PROJECTIONS:
        ep = n * GMAX
        per_projection_bank.append(
            {
                "name": name,
                "n_out": n,
                "gmax": GMAX,
                "entries": ep,
                "dot_bits": ep * 48,
                "scale_bits": ep * 32,
                "resid_bits": n * 32,
                "y_bits": n * 32,
                "total_bits": ep * 80 + n * 64,
            }
        )

    stage_vectors = 14 * NMAX * 32
    attn_int = NMAX * 48
    act_ram = NMAX * 24
    kv_raw = 2 * 8 * 2 * 128 * 32
    kv_stage = 2 * 8 * 2 * 128 * 8
    head_norm = 2 * 128 * 32
    q_bus = 32 * 128 * 24
    activation_bits = (
        stage_vectors + attn_int + act_ram + kv_raw + kv_stage + head_norm + q_bus
    )
    onchip_bits = sr_bits + activation_bits

    measured = None
    wall_path = (ROOT / args.wall).resolve()
    real_path = (ROOT / args.real_layer).resolve()
    real = None
    cycles = None
    if real_path.exists():
        real = json.loads(real_path.read_text(encoding="utf-8"))
        cycles = real.get("projection", {}).get("cycles")
    if wall_path.exists():
        wall = json.loads(wall_path.read_text(encoding="utf-8"))
        seconds = wall.get("wall_seconds")
        if seconds and cycles:
            cps = float(cycles) / float(seconds)
            est = totals["total"] / cps
            measured = {
                "source": str(wall_path.relative_to(ROOT)),
                "xsim_wall_seconds": float(seconds),
                "xsim_cycles": int(cycles),
                "xsim_cycles_per_second": cps,
                "full_layer_est_seconds": est,
                "full_layer_est_minutes": est / 60.0,
            }

    report = {
        "scope": "full Qwen3-8B layer-0, one position, hb_layer0_top.sv",
        "geometry": {
            "H": H,
            "q_dim": Q_DIM,
            "kv_dim": KV_DIM,
            "I": I,
            "group": GROUP,
            "GMAX": GMAX,
            "NMAX": NMAX,
            "ctx": 2,
        },
        "projection_cycles": rows,
        "totals": totals,
        "notes_on_totals": {
            "projection_stages_only": True,
            "excluded": (
                "RMSNorm, INT24 quantise, q/k norm+RoPE, INT8 K/V quant, "
                "attention and SwiGLU are not in the table; they are small "
                "relative to the 18.15M projection cycles but are not exact here"
            ),
            "gmax_note": (
                "hb_scale_resid is shared at N=NMAX, G=GMAX and walks all 96 "
                "groups for every output, including q/k/v/o/gate/up with ng=32"
            ),
            "dot_copy_note": (
                "dot_copy_overlapped is reported but not added to total: the "
                "128-lane copy runs in S_PJ_GWAIT while hb_gemv streams the "
                "next block (136-cycle y_valid spacing). The measured q run "
                "confirms this (1,724,555 cycles vs 1,724,416 modelled + "
                "reset/overhead)."
            ),
            "reduced_integrated_cross_check": {
                "source": "build/repro/hummingbird/integrated/integrated.json",
                "reduced_total_cycles": 161871,
                "reduced_projection_cycles_modelled": 39936,
                "reduced_non_projection_cycles": 121935,
                "note": (
                    "The reduced run's non-projection share (RMSNorm, "
                    "quantise, norm+RoPE, attention, SwiGLU) is not in the "
                    "16.65M projection total; 16.65M is a lower bound for a "
                    "full-layer position."
                ),
            },
        },
        "memory": {
            "scale_resid_entries": entries,
            "note": (
                "The top shares ONE hb_scale_resid at NMAX=12288/GMAX=96, so "
                "the resident bank is sized by the largest projection "
                "(gate/up), not by the sum over projections; per_projection_"
                "bank_if_not_shared is shown for reference."
            ),
            "per_projection_bank_if_not_shared": per_projection_bank,
            "dot_mem_bits": dot_bits,
            "scl_mem_bits": scl_bits,
            "dot_scl_bits": dot_bits + scl_bits,
            "dot_scl_vs_bram": (dot_bits + scl_bits) / BRAM_BITS,
            "r_mem_bits": r_bits,
            "y_mem_bits": y_bits,
            "scale_resid_total_bits": sr_bits,
            "scale_resid_total_mib": sr_bits / 8 / (1024 * 1024),
            "activation_buffers_bits": activation_bits,
            "onchip_total_bits": onchip_bits,
            "onchip_total_mib": onchip_bits / 8 / (1024 * 1024),
            "bram_bits": BRAM_BITS,
            "bram_mbit": BRAM_BITS / 1e6,
            "uram_bits": URAM_BITS,
            "scale_resid_vs_bram": sr_bits / BRAM_BITS,
            "onchip_vs_bram": onchip_bits / BRAM_BITS,
        },
        "weights": {
            "w4_qweight_bytes": W4_BYTES,
            "w4_scale_bytes": SCALE_BYTES,
            "payload_bytes": W4_BYTES + SCALE_BYTES,
            "payload_mib": (W4_BYTES + SCALE_BYTES) / (1024 * 1024),
        },
        "measured_synthesis": {
            "full_nmax_gmax": {
                "N": 12288,
                "G": 96,
                "device": "xczu9eg-ffvb1156-2-e",
                **(
                    parse_ramb36(
                        ROOT
                        / "build/repro/hummingbird/full_layer/synth_scale_resid_full/utilization.rpt"
                    )
                    or {}
                ),
                "status": (
                    "synth_design completed; report_utilization written; "
                    "report_timing_summary ran out of memory (design is 2.87x "
                    "the device BRAM)"
                ),
            },
            "q_stage_4096_96": {
                "N": 4096,
                "G": 96,
                "device": "xczu9eg-ffvb1156-2-e",
                **(
                    parse_ramb36(
                        ROOT
                        / "build/repro/hummingbird/synth_spu/scale_resid_g96/utilization.rpt"
                    )
                    or {}
                ),
                "note": "existing synth_spu artifact, same device",
            },
            "q_stage_4096_32": {
                "N": 4096,
                "G": 32,
                "device": "xczu9eg-ffvb1156-2-e",
                **(
                    parse_ramb36(
                        ROOT
                        / "build/repro/hummingbird/synth_spu/scale_resid_g32/utilization.rpt"
                    )
                    or {}
                ),
                "note": "existing synth_spu artifact, same device",
            },
        },
        "xsim_measured": measured,
        "full_layer_feasible": False,
        "blockers": [
            {
                "kind": "on_chip_memory",
                "detail": (
                    "Measured Vivado 2026.1 synthesis of hb_scale_resid at the "
                    "full top parameters (N=12288, G=96) uses 2614 RAMB36 "
                    "(286.62% of the ZU9EG's 912). Even the q-stage parameter "
                    "set (N=4096, G=96) already uses 872 RAMB36 (95.61%), "
                    "leaving 40 for the entire rest of the top. The analytic "
                    "dot+scl bank is 94.37 Mbit (11.25 MiB, 2.81x 32.1 Mb; "
                    "full scale_resid incl. r/y is 95.16 Mbit, 2.83x) and "
                    "ZU9EG has zero UltraRAM."
                ),
                "numbers": {
                    "dot_scl_bits": dot_bits + scl_bits,
                    "scale_resid_bits": sr_bits,
                    "bram_bits": BRAM_BITS,
                    "ratio": sr_bits / BRAM_BITS,
                    "onchip_bits": onchip_bits,
                    "onchip_ratio": onchip_bits / BRAM_BITS,
                    "measured_ramb36_full": 2614,
                    "measured_ramb36_available": 912,
                    "measured_util_pct_full": 286.62,
                    "measured_ramb36_q_stage": 872,
                    "measured_util_pct_q_stage": 95.61,
                },
            },
            {
                "kind": "throughput",
                "detail": (
                    "The shared scale-resid block walks 96 groups for every "
                    "output, so the seven projections alone take "
                    f"{totals['total'] / 1e6:.2f}M cycles per position before "
                    "RMSNorm/attention/SwiGLU."
                ),
                "numbers": {
                    "projection_cycles": totals["total"],
                    "scale_resid_cycles": totals["scale_resid"],
                },
            },
        ],
        "verdict": "FULL_LAYER_BLOCKED_MEMORY",
        "single_projection": None,
        "sources": [
            "repro/hummingbird/rtl/integrated/hb_layer0_top.sv",
            "repro/hummingbird/rtl/integrated/SPEC.md",
            "repro/hummingbird/rtl/hb_scale_resid.sv",
            "repro/hummingbird/rtl/hb_gemv.sv",
            "docs/board-reference.md (912 BRAM / 32.1 Mb, UltraRAM=0)",
            "build/repro/hummingbird/m2/layer0/layer_manifest.json",
            "build/repro/hummingbird/full_layer/synth_scale_resid_full/utilization.rpt",
            "build/repro/hummingbird/synth_spu/scale_resid_g96/utilization.rpt",
            "build/repro/hummingbird/synth_spu/scale_resid_g32/utilization.rpt",
        ],
    }
    if real is not None:
        p = real.get("projection", {})
        report["single_projection"] = {
            "run": True,
            "tensor": p.get("tensor"),
            "dots_checked": p.get("dots_checked"),
            "dots_mismatches": p.get("dots_mismatches"),
            "y_checked": p.get("y_checked"),
            "y_mismatches": p.get("y_mismatches"),
            "vs_host_float": p.get("vs_host_float"),
            "cycles": p.get("cycles"),
            "pass": p.get("pass"),
            "real_layer_json": str(real_path.relative_to(ROOT)),
        }

    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(report, indent=2), encoding="utf-8")

    print(
        json.dumps(
            {
                "verdict": report["verdict"],
                "projection_cycles": totals["total"],
                "scale_resid_cycles": totals["scale_resid"],
                "scale_resid_bits": sr_bits,
                "bram_bits": BRAM_BITS,
                "ratio": sr_bits / BRAM_BITS,
                "measured_synthesis": report["measured_synthesis"],
                "xsim_measured": measured,
                "single_projection": report["single_projection"],
            },
            ensure_ascii=False,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
