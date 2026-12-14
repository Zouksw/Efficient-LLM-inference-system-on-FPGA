#!/usr/bin/env python3
"""Validate the Qwen3-8B DataPath fork config against the extracted GGUF table."""

import csv
import json
import os
import sys

ROOT = os.path.dirname(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
)
CFG = os.path.join(ROOT, "qwen", "edgellm", "config", "Qwen3_8B.json")
CSV = os.path.join(ROOT, "qwen", "baremetal", "gen", "qwen3_8b", "qwen3_8b_tensors.csv")
MODEL_SIZE = 3281733440

TYPES = {"F32": 0, "Q2_K": 10, "Q3_K": 11, "Q4_K": 12, "Q6_K": 14}

EXPECT = {
    "attn_q": ("Q2_K", [4096, 4096]),
    "attn_k": ("Q2_K", [4096, 1024]),
    "attn_v": ("Q4_K", [4096, 1024]),
    "attn_output": ("Q3_K", [4096, 4096]),
    "attn_q_norm": ("F32", [128]),
    "attn_k_norm": ("F32", [128]),
    "attn_norm": ("F32", [4096]),
    "ffn_gate": ("Q2_K", [4096, 12288]),
    "ffn_up": ("Q2_K", [4096, 12288]),
    "ffn_down": ("Q3_K", [12288, 4096]),
    "ffn_norm": ("F32", [4096]),
}


def main():
    with open(CFG, encoding="utf-8") as f:
        cfg = json.load(f)
    with open(CSV, newline="", encoding="utf-8") as f:
        rows = {r["name"]: r for r in csv.DictReader(f)}

    errors = []

    def eq(k, v):
        if cfg.get(k) != v:
            errors.append(f"config {k}={cfg.get(k)!r}, expected {v!r}")

    eq("layers", 36)
    eq("dim", 4096)
    eq("head", 32)
    eq("head_kv", 8)
    eq("head_dim", 128)
    eq("mlp_dim", 12288)
    eq("vocab_size", 151936)
    eq("rope_theta", 1000000.0)
    if cfg["head"] % cfg["head_kv"]:
        errors.append("head % head_kv != 0")
    if cfg["head"] * cfg["head_dim"] != cfg["dim"]:
        errors.append("head * head_dim != dim")
    if cfg["head_kv"] * cfg["head_dim"] != 1024:
        errors.append("head_kv * head_dim != 1024")

    for layer in range(cfg["layers"]):
        for short, (qname, shape) in EXPECT.items():
            name = f"blk.{layer}.{short}.weight"
            r = rows.get(name)
            if r is None:
                errors.append(f"missing {name}")
                continue
            if int(r["type"]) != TYPES[qname]:
                errors.append(f"{name} type {r['type']} != {TYPES[qname]}")
            got = [int(x) for x in r["shape"].split("x") if x]
            if got != shape:
                errors.append(f"{name} shape {got} != {shape}")
            off, n = int(r["offset"]), int(r["n_bytes"])
            if off + n > MODEL_SIZE:
                errors.append(f"{name} out of file")

    for name, qname, shape in (
        ("output.weight", "Q6_K", [4096, 151936]),
        ("output_norm.weight", "F32", [4096]),
        ("token_embd.weight", "Q2_K", [4096, 151936]),
    ):
        r = rows.get(name)
        if r is None:
            errors.append(f"missing {name}")
            continue
        if int(r["type"]) != TYPES[qname]:
            errors.append(f"{name} type {r['type']} != {TYPES[qname]}")
        got = [int(x) for x in r["shape"].split("x") if x]
        if got != shape:
            errors.append(f"{name} shape {got} != {shape}")

    if len(rows) != 399:
        errors.append(f"tensor count {len(rows)} != 399")

    if errors:
        for e in errors[:20]:
            print("ERROR", e)
        print(f"QWEN_DATAPATH_CONFIG_FAIL errors={len(errors)}")
        return 1

    total = sum(int(r["n_bytes"]) for r in rows.values())
    print(
        f"layers={cfg['layers']} dim={cfg['dim']} head={cfg['head']} head_kv={cfg['head_kv']}"
    )
    print(
        f"group={cfg['head'] // cfg['head_kv']} head_dim={cfg['head_dim']} mlp={cfg['mlp_dim']} vocab={cfg['vocab_size']}"
    )
    print(f"tensors={len(rows)} weight_bytes={total} model_bytes={MODEL_SIZE}")
    print("QWEN_DATAPATH_CONFIG_OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
