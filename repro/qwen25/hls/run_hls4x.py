#!/usr/bin/env python3
"""Four-port AWQ_MACRO GEMV 的 Vitis HLS 2026.1 批处理驱动。

环境变量：
    AWQ4X_STEPS  csim,synth（默认两个都跑）
    AWQ4X_WS     指定工作区；不给就新建时间戳目录
"""

import os
import time

import vitis

HERE = os.path.dirname(os.path.abspath(__file__))
steps = [
    s.strip()
    for s in os.environ.get("AWQ4X_STEPS", "csim,synth").split(",")
    if s.strip()
]
for s in steps:
    if s not in ("csim", "synth"):
        raise SystemExit("AWQ4X_STEPS 只支持 csim,synth，收到 %r" % s)
ws = os.environ.get("AWQ4X_WS") or os.path.join(
    HERE, "ws_awq4x_%s" % time.strftime("%Y%m%d_%H%M%S")
)
cfg = os.path.join(HERE, "awq4x.cfg")

print("[awq4x-hls] steps=%s" % ",".join(steps), flush=True)
print("[awq4x-hls] workspace=%s" % ws, flush=True)
print("[awq4x-hls] cfg=%s" % cfg, flush=True)

client = vitis.create_client()
client.set_workspace(ws)
comp = client.create_hls_component(name="awq_macro_gemv4x", cfg_file=cfg)
if "csim" in steps:
    print("[awq4x-hls] ==== C_SIMULATION ====", flush=True)
    comp.run("C_SIMULATION")
    print("[awq4x-hls] ==== C_SIMULATION done ====", flush=True)
if "synth" in steps:
    print("[awq4x-hls] ==== SYNTHESIS ====", flush=True)
    comp.run("SYNTHESIS")
    print("[awq4x-hls] ==== SYNTHESIS done ====", flush=True)
vitis.dispose()
print("AWQ4X_HLS DONE", flush=True)
