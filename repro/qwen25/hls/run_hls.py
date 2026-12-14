#!/usr/bin/env python3
"""On-Device Qwen2.5 AWQ_MACRO GEMV 的 Vitis HLS 2026.1 批处理驱动。

用法（cmd 里先 call E:\\Vivado\\2026.1\\Vitis\\settings64.bat）：
    E:\\Vivado\\2026.1\\Vitis\\bin\\vitis.bat -s F:\\FPGA\\repro\\qwen25\\hls\\run_hls.py

环境变量：
    AWQ_STEPS  csim,synth（默认两个都跑）
    AWQ_WS     指定工作区；不给就新建时间戳目录
"""

import os
import time

import vitis

HERE = os.path.dirname(os.path.abspath(__file__))
steps = [
    s.strip() for s in os.environ.get("AWQ_STEPS", "csim,synth").split(",") if s.strip()
]
for s in steps:
    if s not in ("csim", "synth"):
        raise SystemExit("AWQ_STEPS 只支持 csim,synth，收到 %r" % s)
ws = os.environ.get("AWQ_WS") or os.path.join(
    HERE, "ws_awq_%s" % time.strftime("%Y%m%d_%H%M%S")
)
cfg = os.path.join(HERE, "awq.cfg")

print("[awq-hls] steps=%s" % ",".join(steps), flush=True)
print("[awq-hls] workspace=%s" % ws, flush=True)
print("[awq-hls] cfg=%s" % cfg, flush=True)

client = vitis.create_client()
client.set_workspace(ws)
comp = client.create_hls_component(name="awq_macro_gemv", cfg_file=cfg)
if "csim" in steps:
    print("[awq-hls] ==== C_SIMULATION ====", flush=True)
    comp.run("C_SIMULATION")
    print("[awq-hls] ==== C_SIMULATION done ====", flush=True)
if "synth" in steps:
    print("[awq-hls] ==== SYNTHESIS ====", flush=True)
    comp.run("SYNTHESIS")
    print("[awq-hls] ==== SYNTHESIS done ====", flush=True)
vitis.dispose()
print("AWQ_HLS DONE", flush=True)
