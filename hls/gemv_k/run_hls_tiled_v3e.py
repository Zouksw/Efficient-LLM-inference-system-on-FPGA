#!/usr/bin/env python3
"""Vitis HLS 2026.1 批处理驱动（P2 Q2_K tiled GEMM 原型）：C 仿真 + 综合。

用法（cmd 里经 scripts/vitis_env.bat 加载许可后）：
    E:\\Vivado\\2026.1\\Vitis\\bin\\vitis.bat -s hls\\gemv_k\\run_hls_tiled_v3e.py

环境变量：
    TILED3E_STEPS   要跑的步骤，逗号分隔：csim,synth,cosim（默认 csim,synth）
    TILED3E_WS      工作区目录（默认 build/qwen3-8b/hls/ws_p2tiledv3e_<时间戳>）
    TILED3E_TAG     产物目录名与报告后缀（默认 p2tiledv3e）

这个原型只有一个权重流，T 行顺序累加；它的用途是验证 C-sim 正确性和
估算资源/时序，不是最终 4 口数据流，也不代表带宽。
"""

import glob
import os
import shutil
import sys
import time

import vitis

repo = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
src = os.path.join(repo, "hls", "gemv_k")
tag = os.environ.get("TILED3E_TAG", "p2tiledv3e")
steps = [
    s.strip()
    for s in os.environ.get("TILED3E_STEPS", "csim,synth").split(",")
    if s.strip()
]
for s in steps:
    if s not in ("csim", "synth", "cosim"):
        sys.exit("run_hls_tiled_v3e: 不认识的步骤 %r（只有 csim、synth、cosim）" % s)
out = os.path.join(repo, "build", "qwen3-8b", "hls", tag)
os.makedirs(out, exist_ok=True)
ws = os.environ.get("TILED3E_WS") or os.path.join(
    repo, "build", "qwen3-8b", "hls", "ws_p2tiledv3e_" + time.strftime("%Y%m%d_%H%M%S")
)
name = "gemm_tiled_q2k_hls_v3e"
cfg_name = os.environ.get("TILED3E_CFG", "gemm_tiled_q2k_hls_v3e.cfg")


def log(msg):
    print("[run_hls_tiled_v3e] " + msg, flush=True)


def copy_all(pattern, dest, dest_name=None):
    got = []
    for f in sorted(glob.glob(os.path.join(ws, "**", pattern), recursive=True)):
        if out in f:
            continue
        os.makedirs(dest, exist_ok=True)
        to = os.path.join(dest, dest_name or os.path.basename(f))
        shutil.copyfile(f, to)
        got.append(to)
    return got


log("工作区 %s，步骤 %s" % (ws, ",".join(steps)))
client = vitis.create_client()
client.set_workspace(ws)
if os.path.isdir(os.path.join(ws, name)):
    comp = client.get_component(name)
    log("接着已有组件继续")
else:
    comp = client.create_hls_component(name=name, cfg_file=os.path.join(src, cfg_name))
    log("已建组件，配置 %s" % os.path.join(src, cfg_name))

if "csim" in steps:
    log("==== C_SIMULATION ====")
    comp.run("C_SIMULATION")
    log("==== C_SIMULATION 完成 ====")
    logs = copy_all("csim.log", os.path.join(out, "csim"))
    if logs:
        text = open(logs[-1], encoding="utf-8", errors="replace").read()
        if "HLS_TILED_Q2K_V3E PASSED" not in text:
            log("C 仿真日志未包含 HLS_TILED_Q2K_V3E PASSED")
            vitis.dispose()
            sys.exit(1)
        log("C 仿真通过：HLS_TILED_Q2K_V3E PASSED")
    else:
        log("未找到 csim.log；C_SIMULATION 已成功返回，继续")

if "synth" in steps:
    log("==== SYNTHESIS ====")
    comp.run("SYNTHESIS")
    log("==== SYNTHESIS 完成 ====")
    reports = copy_all("csynth.rpt", os.path.join(out, "synth"), "csynth.rpt")
    if not reports:
        log("找不到 syn/report/csynth.rpt")
        vitis.dispose()
        sys.exit(1)
    dest = os.path.join(src, "reports", "csynth_%s.rpt" % tag)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    shutil.copyfile(reports[-1], dest)
    log("综合报告：%s" % dest)
    text = open(dest, encoding="utf-8", errors="replace").read()
    for key in ("Estimated Clock", "Timing", "LUT", "DSP", "BRAM", "URAM"):
        for line in text.splitlines():
            if key in line:
                log(line.strip())
                break

if "cosim" in steps:
    log("==== CO_SIMULATION ====")
    comp.run("CO_SIMULATION")
    log("==== CO_SIMULATION 完成 ====")
    for f in copy_all("cosim.rpt", os.path.join(out, "cosim")):
        log("协同仿真报告：%s" % f)
    copy_all("simulate.log", os.path.join(out, "cosim"))
    copy_all("*axi*log", os.path.join(out, "cosim"))

vitis.dispose()
log("RUN_HLS_TILED_V3E DONE")
