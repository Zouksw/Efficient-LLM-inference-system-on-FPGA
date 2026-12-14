#!/usr/bin/env python3
"""Vitis HLS 2026.1 批处理驱动（v5 K-quant GEMV 核）：C 仿真 → 综合 → C/RTL 协同仿真

用法（cmd 里经 scripts/vitis_env.bat 加载许可后）：
    E:\\Vivado\\2026.1\\Vitis\\bin\\vitis.bat -s hls\\gemv_k\\run_hls.py
环境变量：
    GEMV_K_STEPS   要跑的步骤，逗号分隔：csim,synth,cosim（默认全跑）
    GEMV_K_WS      工作区目录（默认 build/qwen3-8b/hls/ws_<时间戳>）。给了已经存在的目录就接着上次的组件继续跑，
                   比如先跑 csim,synth、再单跑 cosim 时不用重新综合
    GEMV_K_TAG     产物目录名与报告后缀（默认 v5）
每一步的日志留在工作区里；综合报告拷成 hls/gemv_k/reports/csynth_<tag>.rpt，工具生成的寄存器表抄成
hls/gemv_k/gemv_k_regs.h，协同仿真的报告与日志拷到 build/qwen3-8b/hls/<tag>/。
不给 GEMV_K_WS 就用新的时间戳工作区：2026.1 的 python API 不认残留的工作区元数据（hls/gemv/RESULTS.md 的教训）。
"""
import glob
import os
import re
import shutil
import sys
import time

import vitis

repo = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
src = os.path.join(repo, "hls", "gemv_k")
tag = os.environ.get("GEMV_K_TAG", "v5")
steps = [s.strip() for s in os.environ.get("GEMV_K_STEPS", "csim,synth,cosim").split(",") if s.strip()]
for s in steps:
    if s not in ("csim", "synth", "cosim"):
        sys.exit("run_hls: 不认识的步骤 %r（只有 csim、synth、cosim）" % s)
out = os.path.join(repo, "build", "qwen3-8b", "hls", tag)
os.makedirs(out, exist_ok=True)
ws = os.environ.get("GEMV_K_WS") or os.path.join(repo, "build", "qwen3-8b", "hls", "ws_" + time.strftime("%Y%m%d_%H%M%S"))
name = "gemv_k"


def log(msg):
    print("[run_hls] " + msg, flush=True)


def copy_all(pattern, dest, dest_name=None):
    """把工作区里匹配 pattern 的文件拷到 dest（dest_name 给了就改名）；返回拷了哪些"""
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
if os.path.isdir(os.path.join(ws, name)) and glob.glob(os.path.join(ws, name, "*", "hls", "syn", "report", "*.rpt")):
    comp = client.get_component(name)
    log("接着已有组件继续")
else:
    comp = client.create_hls_component(name=name, cfg_file=os.path.join(src, "gemv_k.cfg"))
    log("已建组件，配置 %s" % os.path.join(src, "gemv_k.cfg"))

if "csim" in steps:
    log("==== C_SIMULATION ====")
    comp.run("C_SIMULATION")
    log("==== C_SIMULATION 完成 ====")
    logs = copy_all("csim.log", os.path.join(out, "csim"))
    if logs:
        text = open(logs[-1], encoding="utf-8", errors="replace").read()
        if "CSIM PASSED" not in text:
            sys.exit("run_hls: C 仿真日志里没有 CSIM PASSED")
        log("C 仿真日志：%s" % logs[-1])

if "synth" in steps:
    log("==== SYNTHESIS ====")
    comp.run("SYNTHESIS")
    log("==== SYNTHESIS 完成 ====")
    reps = copy_all(os.path.join("syn", "report", "csynth.rpt"), os.path.join(src, "reports"), "csynth_%s.rpt" % tag)
    if not reps:
        sys.exit("run_hls: 综合后找不到 csynth.rpt")
    log("综合报告：%s" % reps[0])
    # 寄存器表：工具给驱动程序生成的头文件（名字带 x 前缀，如 xgemv_k_hw.h）里有每个寄存器与存储的偏移，抄一份进源码目录，
    # 后端与脚本都用它。打包成 IP 驱动的那份在 impl/misc/drivers 下；只跑了综合时只有 .autopilot/db 里那份
    hw = glob.glob(os.path.join(ws, name, name, "hls", "impl", "misc", "drivers", "*_v1_0", "src", "x%s_hw.h" % name)) \
      or glob.glob(os.path.join(ws, name, name, "hls", ".autopilot", "db", "driver", "src", "x%s_hw.h" % name))
    if not hw:
        sys.exit("run_hls: 综合后找不到 x%s_hw.h" % name)
    defines = [l.strip() for l in open(hw[-1], encoding="utf-8", errors="replace") if l.strip().startswith("#define")]
    prefix = re.search(r"#define\s+(\w+)_CONTROL_ADDR_AP_CTRL\b", "\n".join(defines)).group(1)
    now = time.strftime("%Y-%m-%d %H:%M")
    body = []
    body.append("/* gemv_k_regs.h —— Vitis HLS 给 v5 K-quant GEMV 核生成的寄存器表（由 run_hls.py 于 %s 从工作区抄出，不要手改）" % now)
    body.append(" *")
    body.append(" * 寄存器的名字与偏移以工具为准；hls/gemv_k/gemv_k_abi.h 里写的寄存器偏移要跟这里逐项对得上（run_checks.sh 核对）。")
    body.append(" * AXI-Lite 从口 s_axi_control，32 位数据；存储类参数（descs、segments、result_ram）给出基址与末址。")
    body.append(" */")
    body.append("#ifndef GEMV_K_REGS_H")
    body.append("#define GEMV_K_REGS_H")
    body.append("")
    for d in defines:
        body.append(d.replace("#define " + prefix + "_", "#define GEMV_K_HLS_"))
    body.append("")
    body.append("#endif /* GEMV_K_REGS_H */")
    with open(os.path.join(src, "gemv_k_regs.h"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(body) + "\n")
    log("寄存器表已抄到 hls/gemv_k/gemv_k_regs.h")

if "cosim" in steps:
    log("==== CO_SIMULATION ====")
    comp.run("CO_SIMULATION")
    log("==== CO_SIMULATION 完成 ====")
    for f in copy_all("cosim.rpt", os.path.join(out, "cosim")):
        log("协同仿真报告：%s" % f)
    copy_all("simulate.log", os.path.join(out, "cosim"))
    copy_all("*axi*log", os.path.join(out, "cosim"))

vitis.dispose()
log("RUN_HLS DONE")
