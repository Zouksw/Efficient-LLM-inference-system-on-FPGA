#!/usr/bin/env python3
"""Symbolic one-layer executor for the Qwen3-8B DataPath command stream.

This does not multiply matrices.  It walks the same 17 commands per layer and
checks that every producer/consumer shape agrees with the Qwen config.  It is
the contract the Qwen DataPath fork and a future numeric executor must obey.
"""

import json
import os
import sys

ROOT = os.path.dirname(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
)
CFG = os.path.join(ROOT, "qwen", "edgellm", "config", "Qwen3_8B.json")
CMD = os.path.join(ROOT, "qwen", "edgellm", "gen", "qwen3_8b_layer_commands.json")

with open(CFG, encoding="utf-8") as f:
    cfg = json.load(f)
with open(CMD, encoding="utf-8") as f:
    _doc = json.load(f)
commands = _doc["commands"]

D = cfg["dim"]
H = cfg["head"]
KV = cfg["head_kv"]
HD = cfg["head_dim"]
MLP = cfg["mlp_dim"]
CTX = cfg["max_token"]
G = H // KV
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


def fail(msg):
    print("QWEN_LAYER_EXEC_FAIL " + msg)
    sys.exit(1)


def check_layer(layer):
    cmds = [c for c in commands if c["layer"] == layer]
    if [c["op"] for c in cmds] != OPS:
        fail("layer %d op order" % layer)
    q = k = v = gate = up = proj = None
    hidden = D
    for c in cmds:
        op = c["op"]
        if op == "rmsnorm_attn":
            if c.get("n", D) != D or hidden != D:
                fail("layer %d rmsnorm_attn" % layer)
        elif op == "gemm_q":
            if c["n_in"] != D or c["n_out"] != D:
                fail("layer %d gemm_q" % layer)
            q = c["n_out"]
        elif op in ("gemm_k", "gemm_v"):
            if c["n_in"] != D or c["n_out"] != KV * HD:
                fail("layer %d %s" % (layer, op))
            if op == "gemm_k":
                k = c["n_out"]
            else:
                v = c["n_out"]
        elif op in ("qk_norm_q", "qk_norm_k"):
            want = D if op.endswith("_q") else KV * HD
            got = q if op.endswith("_q") else k
            if (
                got != want
                or c.get("head") != (H if op.endswith("_q") else KV)
                or c.get("head_dim") != HD
            ):
                fail("layer %d %s" % (layer, op))
        elif op in ("rope_q", "rope_k"):
            want = D if op.endswith("_q") else KV * HD
            got = q if op.endswith("_q") else k
            if (
                got != want
                or c.get("head") != (H if op.endswith("_q") else KV)
                or c.get("head_dim") != HD
                or c.get("theta") != cfg["rope_theta"]
            ):
                fail("layer %d %s" % (layer, op))
        elif op == "attention":
            if q != D or k != KV * HD or v != KV * HD:
                fail("layer %d attention inputs" % layer)
            if (
                c.get("q_heads") != H
                or c.get("kv_heads") != KV
                or c.get("group") != G
                or c.get("head_dim") != HD
                or c.get("ctx") != CTX
            ):
                fail("layer %d attention geometry" % layer)
        elif op == "gemm_o":
            if c["n_in"] != D or c["n_out"] != D:
                fail("layer %d gemm_o" % layer)
            proj = c["n_out"]
        elif op == "residual_attn":
            if proj != D:
                fail("layer %d residual_attn" % layer)
        elif op == "rmsnorm_ffn":
            if c.get("n", D) != D:
                fail("layer %d rmsnorm_ffn" % layer)
        elif op in ("gemm_gate", "gemm_up"):
            if c["n_in"] != D or c["n_out"] != MLP:
                fail("layer %d %s" % (layer, op))
            if op == "gemm_gate":
                gate = c["n_out"]
            else:
                up = c["n_out"]
        elif op == "silu_mul":
            if gate != MLP or up != MLP:
                fail("layer %d silu_mul" % layer)
        elif op == "gemm_down":
            if c["n_in"] != MLP or c["n_out"] != D:
                fail("layer %d gemm_down" % layer)
            proj = c["n_out"]
        elif op == "residual_ffn":
            if proj != D:
                fail("layer %d residual_ffn" % layer)
        else:
            fail("layer %d unknown op %s" % (layer, op))
    if hidden != D or q != D or k != KV * HD or v != KV * HD:
        fail("layer %d final shapes" % layer)
    return len(cmds)


if len(commands) != cfg["layers"] * 17:
    fail("command count %d" % len(commands))
n = check_layer(0)
print("QWEN_LAYER_EXEC_OK layer=0 ops=%d" % n)
for layer in range(1, cfg["layers"]):
    check_layer(layer)
print("QWEN_LAYER_EXEC_ALL_OK layers=%d ops=%d" % (cfg["layers"], len(commands)))
