#!/usr/bin/env python3
"""Generate and validate the Qwen3-8B per-layer command/weight-stream skeleton.

The output is a transport-neutral command list.  It is not RTL and does not
execute a model; it fixes the order, tensor offsets, dimensions and GQA/QK-Norm
metadata that a Qwen DataPath (or a host emulator) must consume.
"""

import csv
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
CFG = ROOT / "qwen" / "edgellm" / "config" / "Qwen3_8B.json"
CSV = ROOT / "qwen" / "baremetal" / "gen" / "qwen3_8b" / "qwen3_8b_tensors.csv"
OUT = ROOT / "qwen" / "edgellm" / "gen" / "qwen3_8b_layer_commands.json"
MODEL_BYTES = 3_281_733_440

TYPE_NAME = {0: "F32", 10: "Q2_K", 11: "Q3_K", 12: "Q4_K", 14: "Q6_K"}
EXPECTED_TYPE = {
    "attn_q": 10,
    "attn_k": 10,
    "attn_v": 12,
    "attn_output": 11,
    "attn_q_norm": 0,
    "attn_k_norm": 0,
    "attn_norm": 0,
    "ffn_gate": 10,
    "ffn_up": 10,
    "ffn_down": 11,
    "ffn_norm": 0,
}

OPS = [
    "rmsnorm_attn",
    "gemm_q",
    "gemm_k",
    "gemm_v",
    "qk_norm_q",
    "qk_norm_k",
    "rope_q",
    "rope_k",
    "attention",
    "gemm_o",
    "residual_attn",
    "rmsnorm_ffn",
    "gemm_gate",
    "gemm_up",
    "silu_mul",
    "gemm_down",
    "residual_ffn",
]


def load_tensors():
    out = {}
    with CSV.open(newline="") as f:
        for row in csv.DictReader(f):
            shape = [int(x) for x in row["shape"].split("x")]
            out[row["name"]] = {
                "type": int(row["type"]),
                "shape": shape,
                "offset": int(row["offset"]),
                "n_bytes": int(row["n_bytes"]),
            }
    return out


def main():
    cfg = json.loads(CFG.read_text())
    tensors = load_tensors()

    def tensor(layer, key):
        name = f"blk.{layer}.{key}.weight"
        t = tensors.get(name)
        if t is None:
            raise SystemExit(f"missing tensor {name}")
        exp = EXPECTED_TYPE[key]
        if t["type"] != exp:
            raise SystemExit(f"{name}: type {t['type']} != {exp}")
        if t["offset"] + t["n_bytes"] > MODEL_BYTES:
            raise SystemExit(f"{name}: out of file")
        return name, t

    commands = []
    used = set()

    def add(layer, op, key=None, **kw):
        rec = {"id": len(commands), "layer": layer, "op": op}
        if key is not None:
            name, t = tensor(layer, key)
            rec.update(
                {
                    "tensor": name,
                    "type": TYPE_NAME[t["type"]],
                    "type_id": t["type"],
                    "shape": t["shape"],
                    "offset": t["offset"],
                    "n_bytes": t["n_bytes"],
                }
            )
            used.add(name)
            if op.startswith("gemm_"):
                rec["n_in"], rec["n_out"] = t["shape"][0], t["shape"][1]
        rec.update(kw)
        commands.append(rec)

    head = cfg["head"]
    head_kv = cfg["head_kv"]
    head_dim = cfg["head_dim"]
    group = head // head_kv
    if (
        head % head_kv
        or head * head_dim != cfg["dim"]
        or head_kv * head_dim * group != cfg["dim"]
    ):
        raise SystemExit("invalid GQA geometry")

    for layer in range(cfg["layers"]):
        add(layer, "rmsnorm_attn", "attn_norm", n=cfg["dim"], eps=cfg["rms_eps"])
        add(layer, "gemm_q", "attn_q")
        add(layer, "gemm_k", "attn_k")
        add(layer, "gemm_v", "attn_v")
        add(
            layer,
            "qk_norm_q",
            "attn_q_norm",
            head=head,
            head_dim=head_dim,
            n=head_dim,
            eps=cfg["rms_eps"],
        )
        add(
            layer,
            "qk_norm_k",
            "attn_k_norm",
            head=head_kv,
            head_dim=head_dim,
            n=head_dim,
            eps=cfg["rms_eps"],
        )
        add(
            layer,
            "rope_q",
            head=head,
            head_dim=head_dim,
            theta=cfg["rope_theta"],
            pos="token",
        )
        add(
            layer,
            "rope_k",
            head=head_kv,
            head_dim=head_dim,
            theta=cfg["rope_theta"],
            pos="token",
        )
        add(
            layer,
            "attention",
            q_heads=head,
            kv_heads=head_kv,
            group=group,
            head_dim=head_dim,
            ctx=cfg["max_token"],
        )
        add(layer, "gemm_o", "attn_output")
        add(layer, "residual_attn")
        add(layer, "rmsnorm_ffn", "ffn_norm", n=cfg["dim"], eps=cfg["rms_eps"])
        add(layer, "gemm_gate", "ffn_gate")
        add(layer, "gemm_up", "ffn_up")
        add(layer, "silu_mul", n=cfg["mlp_dim"])
        add(layer, "gemm_down", "ffn_down")
        add(layer, "residual_ffn")

    # Structural validation.
    n_layer = cfg["layers"]
    if len(commands) != n_layer * len(OPS):
        raise SystemExit(f"command count {len(commands)} != {n_layer * len(OPS)}")
    for layer in range(n_layer):
        got = [c["op"] for c in commands[layer * len(OPS) : (layer + 1) * len(OPS)]]
        if got != OPS:
            raise SystemExit(f"layer {layer} op order mismatch: {got}")
    if len(used) != n_layer * 11:
        raise SystemExit(f"unique layer tensors {len(used)} != {n_layer * 11}")

    doc = {
        "format": "qwen-datapath-commands-v1",
        "model": cfg,
        "model_bytes": MODEL_BYTES,
        "commands_per_layer": len(OPS),
        "layers": n_layer,
        "command_count": len(commands),
        "commands": commands,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(doc, indent=1) + "\n")
    print(
        f"QWEN_LAYER_COMMANDS_OK layers={n_layer} commands={len(commands)} "
        f"ops_per_layer={len(OPS)} tensors={len(used)} out={OUT}"
    )


if __name__ == "__main__":
    main()
