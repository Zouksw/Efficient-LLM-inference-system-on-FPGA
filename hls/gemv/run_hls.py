#!/usr/bin/env python3
"""Vitis HLS 2026.1 批处理驱动：C 仿真 → 综合 → 报告摘要

注意：每次运行使用时间戳工作区（Vitis 工作区元数据不可复用/不可残留），
     这是 2026.1 python API 的实际行为，勿改回固定路径。
"""
import glob
import os
import time
import vitis

SRC = r"F:\FPGA\hls\gemv"
WS  = r"F:\FPGA\build\hls_ws_" + time.strftime("%H%M%S")

client = vitis.create_client()
client.set_workspace(WS)

comp = client.create_hls_component(
    name="gemv", cfg_file=os.path.join(SRC, "gemv.cfg"))

print("==== C_SIMULATION ====", flush=True)
comp.run("C_SIMULATION")

print("==== SYNTHESIS ====", flush=True)
comp.run("SYNTHESIS")

# 打印综合报告关键段
for rpt in glob.glob(os.path.join(WS, "**", "syn", "report", "*.rpt"),
                     recursive=True):
    print(f"\n===== {os.path.basename(rpt)} =====", flush=True)
    with open(rpt, encoding="utf-8", errors="ignore") as f:
        print(f.read(), flush=True)

vitis.dispose()
