#!/usr/bin/env python3
"""LlamaF GQMV 核的 Vitis HLS 2026.1 批处理驱动。

用法（cmd 里先 call E:\\Vivado\\2026.1\\Vitis\\settings64.bat）：
    E:\\Vivado\\2026.1\\Vitis\\bin\\vitis.bat -s build\\repro\\LlamaF\\hls\\run_hls.py

环境变量：
    LLAMAF_KERNEL  matmul1 或 matmul2（默认 matmul1）
    LLAMAF_STEPS   csim,synth（默认两个都跑）
    LLAMAF_WS      指定工作区；不给就新建时间戳目录
"""

import os
import time

import vitis

HERE = os.path.dirname(os.path.abspath(__file__))
kernel = os.environ.get("LLAMAF_KERNEL", "matmul1").strip()
if kernel not in ("matmul1", "matmul2"):
    raise SystemExit("LLAMAF_KERNEL 只能是 matmul1 或 matmul2，收到 %r" % kernel)
steps = [
    s.strip()
    for s in os.environ.get("LLAMAF_STEPS", "csim,synth").split(",")
    if s.strip()
]
for s in steps:
    if s not in ("csim", "synth"):
        raise SystemExit("LLAMAF_STEPS 只支持 csim,synth")
ws = os.environ.get("LLAMAF_WS") or os.path.join(
    HERE, "ws_%s_%s" % (kernel, time.strftime("%Y%m%d_%H%M%S"))
)
cfg = os.path.join(HERE, "%s.cfg" % kernel)

print("[llamaf-hls] kernel=%s steps=%s" % (kernel, ",".join(steps)), flush=True)
print("[llamaf-hls] workspace=%s" % ws, flush=True)
print("[llamaf-hls] cfg=%s" % cfg, flush=True)

client = vitis.create_client()
client.set_workspace(ws)
comp = client.create_hls_component(name=kernel, cfg_file=cfg)
if "csim" in steps:
    print("[llamaf-hls] ==== C_SIMULATION ====", flush=True)
    comp.run("C_SIMULATION")
    print("[llamaf-hls] ==== C_SIMULATION done ====", flush=True)
if "synth" in steps:
    print("[llamaf-hls] ==== SYNTHESIS ====", flush=True)
    comp.run("SYNTHESIS")
    print("[llamaf-hls] ==== SYNTHESIS done ====", flush=True)
vitis.dispose()
print("LLAMAF_HLS DONE", flush=True)
