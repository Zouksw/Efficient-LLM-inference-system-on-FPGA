#!/usr/bin/env python3
"""ZCU102 decode roofline for Qwen3 GGUF models.

All model bytes come from the actual GGUF headers (gguf_budget.py).  Board
numbers are the documented ZCU102 values; every scenario is labelled as an
estimate, not a board measurement.

Key idea: decode is weight-streaming bound.  One token must read every
non-embedding weight once, plus the KV cache for the current context.  The
ZCU102 PS DDR4 ceiling is 17.06 GB/s at 2133 MT/s and 19.2 GB/s at 2400 MT/s;
four 128-bit HP ports at 300 MHz also top out at 19.2 GB/s.  A 10 tok/s target
therefore needs <= ~1.7-1.9 GB of traffic per token, which rules out an 8B
model at any practical quantization.
"""

from __future__ import annotations

import argparse
import json
from dataclasses import dataclass
from pathlib import Path

GiB = 1024**3
GB = 1e9

BOARD = {
    "ddr_2133_gbs": 17.06,
    "ddr_2400_gbs": 19.20,
    "pl_ddr_gbs": 4.80,
    "eff_realistic": 0.90,
    "eff_paper": 0.94,
    "pl_clock_mhz": 300.0,
    "mac_per_cycle_v5": 256,
    "mac_per_cycle_128lane": 128,
    "mem_limit_b": 3.9 * GiB,
    "os_b": 350e6,
    "attn_gflops_ps": 60.0,
}


@dataclass(frozen=True)
class Model:
    key: str
    label: str
    file_bytes: int
    decode_bytes: int
    decode_params: int
    layers: int
    q_heads: int
    kv_heads: int
    head_dim: int = 128
    kv_bytes_per_elem: float = 1.0625  # q8_0 KV: 34 B / 32 values

    def kv_bytes(self, ctx: int) -> int:
        return int(
            2
            * self.layers
            * self.kv_heads
            * self.head_dim
            * ctx
            * self.kv_bytes_per_elem
        )

    def attn_gflop(self, ctx: int) -> float:
        # QK^T + AV, two MACs per element; 2 FLOP per MAC.
        macs = 2 * self.layers * self.q_heads * ctx * self.head_dim
        return macs * 2 / 1e9


def load_model(
    path: Path, key: str, label: str, layers: int, q_heads: int, kv_heads: int
) -> Model:
    d = json.loads(path.read_text(encoding="utf-8"))
    if isinstance(d, list):
        d = d[0]
    params = sum(t["elements"] for t in d["tensors"] if "token_embd" not in t["name"])
    return Model(
        key=key,
        label=label,
        file_bytes=d["file_bytes"],
        decode_bytes=d["decode_weight_bytes"],
        decode_params=params,
        layers=layers,
        q_heads=q_heads,
        kv_heads=kv_heads,
    )


def t_attn_ms(m: Model, ctx: int, batch: int = 1) -> float:
    # Four A53 cores; assume two sequences can overlap well.
    parallel = min(2, batch) if batch > 1 else 1
    return m.attn_gflop(ctx) * batch / (BOARD["attn_gflops_ps"] * parallel) * 1000.0


def t_cpu_ms(m: Model, ctx: int, batch: int = 1, extra_ms: float = 5.0) -> float:
    return t_attn_ms(m, ctx, batch) + extra_ms


def scenario(
    m: Model,
    ctx: int,
    bw_gbs: float,
    eff: float,
    batch: int = 1,
    draft: Model | None = None,
    gamma: int = 0,
    alpha: float = 0.0,
    mem_extra_b: int = 0,
) -> dict:
    kv = m.kv_bytes(ctx) * batch
    if draft and gamma:
        # draft reads gamma tokens of its own weights; its KV is tiny.
        draft_bytes = gamma * draft.decode_bytes + draft.kv_bytes(ctx) * gamma
        total = m.decode_bytes + kv + draft_bytes
    else:
        draft_bytes = 0
        total = m.decode_bytes + kv
    t_mem = total / (bw_gbs * eff * 1e9) * 1000
    t_cpu = t_cpu_ms(m, ctx, batch)
    if draft and gamma:
        # Draft is assumed to run on the PL as well; CPU draft at 4.8 tok/s
        # would cost ~833 ms for gamma=4 and is not viable.
        t_cpu += 0  # PL time is already bandwidth-bound in t_mem
    t_no_overlap = t_mem + t_cpu
    t_overlap = max(t_mem, t_cpu)
    if draft and gamma:
        accepted = (1 - alpha ** (gamma + 1)) / (1 - alpha) if alpha != 1 else gamma + 1
    else:
        accepted = batch
    fit_bytes = (
        m.file_bytes
        + (draft.file_bytes if draft else 0)
        + m.kv_bytes(ctx) * batch
        + BOARD["os_b"]
        + mem_extra_b
    )
    compute_ms = (
        m.decode_params
        / (BOARD["mac_per_cycle_v5"] * BOARD["pl_clock_mhz"] * 1e6)
        * 1000
    )
    req_mac = m.decode_params / (t_mem / 1000 * BOARD["pl_clock_mhz"] * 1e6)
    return {
        "bytes": total,
        "kv_bytes": kv,
        "draft_bytes": draft_bytes,
        "t_mem_ms": t_mem,
        "t_cpu_ms": t_cpu,
        "t_no_overlap_ms": t_no_overlap,
        "t_overlap_ms": t_overlap,
        "tps_no_overlap": accepted / (t_no_overlap / 1000),
        "tps_overlap": accepted / (t_overlap / 1000),
        "accepted": accepted,
        "fit_bytes": fit_bytes,
        "fit": fit_bytes <= BOARD["mem_limit_b"],
        "compute_ms_v5": compute_ms,
        "compute_util_v5": compute_ms / t_overlap,
        "req_mac_per_cycle": req_mac,
        "bw_util": total / (t_overlap / 1000) / (bw_gbs * 1e9),
    }


def fmt_bytes(n: int) -> str:
    return f"{n / GB:.3f} GB"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--budget-dir", type=Path, default=Path("build/repro/performance"))
    ap.add_argument(
        "--out", type=Path, default=Path("build/repro/performance/roofline.json")
    )
    args = ap.parse_args()
    b = args.budget_dir

    raw = json.loads((b / "gguf_budget.json").read_text(encoding="utf-8"))
    by_file = {Path(x["file"]).name: x for x in raw}

    def load_named(
        name: str, key: str, label: str, layers: int, qh: int, kvh: int
    ) -> Model:
        d = by_file[name]
        params = sum(
            t["elements"] for t in d["tensors"] if "token_embd" not in t["name"]
        )
        return Model(
            key,
            label,
            d["file_bytes"],
            d["decode_weight_bytes"],
            params,
            layers,
            qh,
            kvh,
        )

    models = {
        "8b_q2k": load_named(
            "Qwen3-8B-Q2_K.gguf", "8b_q2k", "Qwen3-8B Q2_K", 36, 32, 8
        ),
        "8b_iq2m": load_named(
            "Qwen3-8B-UD-IQ2_M.gguf", "8b_iq2m", "Qwen3-8B IQ2_M", 36, 32, 8
        ),
        "4b_q2k": load_model(
            b / "gguf_budget_4b_q2k.json", "4b_q2k", "Qwen3-4B Q2_K*", 36, 32, 8
        ),
        "4b_q4": load_named(
            "Qwen3-4B-Instruct-2507-Q4_K_M.gguf",
            "4b_q4",
            "Qwen3-4B Q4_K_M",
            36,
            32,
            8,
        ),
        "17b_q4": load_named(
            "Qwen3-1.7B-Q4_K_M.gguf", "17b_q4", "Qwen3-1.7B Q4_K_M", 28, 16, 8
        ),
        "06b_q4": load_named(
            "Qwen3-0.6B-Q4_K_M.gguf", "06b_q4", "Qwen3-0.6B Q4_K_M", 28, 16, 8
        ),
    }

    print("=== model weight budget (actual GGUF header) ===")
    print("| model | file | decode/token | params/token | kv/token@2048 |")
    print("|---|---:|---:|---:|---:|")
    for m in models.values():
        print(
            f"| {m.label} | {fmt_bytes(m.file_bytes)} | {fmt_bytes(m.decode_bytes)} | {m.decode_params / 1e9:.3f} B | {fmt_bytes(m.kv_bytes(2048))} |"
        )

    print("\n=== single-stream roofline ===")
    print(
        "| model | ctx | bytes/token | tps @17.06x0.90 | tps @19.2x0.94 | tps @19.2 no CPU | fit 3.9GiB |"
    )
    print("|---|---:|---:|---:|---:|---:|---|")
    rows = []
    for key, ctx in [
        ("8b_q2k", 2048),
        ("8b_iq2m", 2048),
        ("4b_q2k", 1024),
        ("4b_q2k", 2048),
        ("4b_q4", 2048),
        ("17b_q4", 2048),
        ("06b_q4", 2048),
    ]:
        m = models[key]
        a = scenario(m, ctx, BOARD["ddr_2133_gbs"], BOARD["eff_realistic"])
        c = scenario(m, ctx, BOARD["ddr_2400_gbs"], BOARD["eff_paper"])
        raw = m.decode_bytes + m.kv_bytes(ctx)
        ceiling = raw / (BOARD["ddr_2400_gbs"] * 1e9)
        rows.append(
            {
                "model": m.label,
                "ctx": ctx,
                **a,
                "tps_2400": c["tps_no_overlap"],
                "tps_ceiling": 1 / ceiling,
            }
        )
        print(
            f"| {m.label} | {ctx} | {fmt_bytes(raw)} | {a['tps_no_overlap']:.2f} | {c['tps_no_overlap']:.2f} | {1 / ceiling:.2f} | {'yes' if a['fit'] else 'NO'} |"
        )

    print("\n=== batch / speculative scenarios (aggregate tok/s) ===")
    print(
        "| scenario | bytes/token | tps @17.06x0.90 | tps @19.2x0.94 | fit 3.9GiB | note |"
    )
    print("|---|---:|---:|---:|---|---|")
    scen = []

    def add(
        label,
        m,
        ctx,
        batch=1,
        draft=None,
        gamma=0,
        alpha=0.0,
        bw=BOARD["ddr_2133_gbs"],
        eff=BOARD["eff_realistic"],
        note="",
    ):
        s = scenario(
            m, ctx, bw, eff, batch=batch, draft=draft, gamma=gamma, alpha=alpha
        )
        s2 = scenario(
            m,
            ctx,
            BOARD["ddr_2400_gbs"],
            BOARD["eff_paper"],
            batch=batch,
            draft=draft,
            gamma=gamma,
            alpha=alpha,
        )
        scen.append(
            {
                "scenario": label,
                "ctx": ctx,
                "batch": batch,
                "gamma": gamma,
                "alpha": alpha,
                **s,
                "tps_2400": s2["tps_no_overlap"],
            }
        )
        print(
            f"| {label} | {fmt_bytes(s['bytes'])} | {s['tps_no_overlap']:.2f} | {s2['tps_no_overlap']:.2f} | {'yes' if s['fit'] else 'NO'} | {note} |"
        )

    add(
        "8B Q2_K batch2",
        models["8b_q2k"],
        1024,
        batch=2,
        note="weights amortized; KV x2",
    )
    add("8B Q2_K batch2", models["8b_q2k"], 2048, batch=2)
    add("8B IQ2_M batch2", models["8b_iq2m"], 1024, batch=2)
    add("8B IQ2_M batch3", models["8b_iq2m"], 1024, batch=3, note="memory marginal")
    add(
        "4B Q2_K batch2",
        models["4b_q2k"],
        2048,
        batch=2,
        note="quality/speed sweet spot",
    )
    add(
        "8B Q2_K spec g4 a0.5",
        models["8b_q2k"],
        2048,
        draft=models["06b_q4"],
        gamma=4,
        alpha=0.5,
        note="draft on PL",
    )
    add(
        "8B Q2_K spec g4 a0.6",
        models["8b_q2k"],
        2048,
        draft=models["06b_q4"],
        gamma=4,
        alpha=0.6,
    )
    add(
        "8B Q2_K spec g4 a0.7",
        models["8b_q2k"],
        2048,
        draft=models["06b_q4"],
        gamma=4,
        alpha=0.7,
    )
    add(
        "8B Q2_K spec g4 a0.7 @1024",
        models["8b_q2k"],
        1024,
        draft=models["06b_q4"],
        gamma=4,
        alpha=0.7,
        note="memory just fits",
    )
    add(
        "8B IQ2_M spec g4 a0.7 @1024",
        models["8b_iq2m"],
        1024,
        draft=models["06b_q4"],
        gamma=4,
        alpha=0.7,
        note="memory fits",
    )
    add("1.7B Q4 batch2", models["17b_q4"], 2048, batch=2, note="easy 10+")

    print("\n=== 10 tok/s traffic ceiling ===")
    for bw in (BOARD["ddr_2133_gbs"], BOARD["ddr_2400_gbs"]):
        print(
            f"- {bw:.2f} GB/s -> max {bw / 10:.3f} GB/token for 10 tok/s (before CPU overhead)"
        )
    print(
        f"- 8B Q2_K single ctx2048: {fmt_bytes(models['8b_q2k'].decode_bytes + models['8b_q2k'].kv_bytes(2048))}"
    )
    print(
        f"- 4B Q2_K single ctx1024: {fmt_bytes(models['4b_q2k'].decode_bytes + models['4b_q2k'].kv_bytes(1024))}"
    )

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(
        json.dumps(
            {
                "board": BOARD,
                "models": [m.__dict__ for m in models.values()],
                "single": rows,
                "scenarios": scen,
            },
            ensure_ascii=False,
            indent=2,
        ),
        encoding="utf-8",
    )
    print(f"\nwrote {args.out}")


if __name__ == "__main__":
    main()
