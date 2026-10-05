"""ChipDoctor 主程序：交互问答 + 定时巡检。

用法：
  python3 doctor.py --mock                     # 离线自测（Mock LLM + Fake 寄存器）
  python3 doctor.py --backend server \
          --server-url http://127.0.0.1:8080    # 板上：对接 llama-server
  python3 doctor.py --mock --patrol 5          # 每 5 秒巡检一次（阶段3 预览）
"""
from __future__ import annotations

import argparse
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                "..", "tools"))

from llm_backend import LlamaCppServer, MockLLM          # noqa: E402
from tools_registry import (Tool, ToolRegistry,          # noqa: E402
                            ParamError, ConfirmDenied)
import intent as intent_mod                               # noqa: E402
from regio import FakeBackend, RegIO                      # noqa: E402
import hw_health_map as regs                              # noqa: E402
import hw_snapshot as snap_mod                            # noqa: E402

try:    # 板上真实后端在非 Linux 上不可用，延迟导入
    from regio import DevMemBackend
    _HAS_DEVMEM = True
except Exception:                                          # noqa: BLE001
    _HAS_DEVMEM = False


# ---------------------------------------------------------------- 硬件绑定
def make_regio(args):
    if args.mock or not _HAS_DEVMEM or not sys.platform.startswith("linux"):
        fb = FakeBackend(
            {"hw_health": (regs.HW_HEALTH_BASE_SIM, 0x1000)},
            init={(regs.HW_HEALTH_BASE_SIM, regs.REG_ID): regs.ID_VALUE},
        )
        # 模拟一块"活着"的硬件：预置心跳运行
        regio = RegIO(fb, regs.HW_HEALTH_BASE_SIM)
        regio.write(regs.REG_CTRL, regs.CTRL_HB_EN)
        # Fake 后端没有真实计数器，用一个小线程模拟心跳推进
        import threading

        def _tick():
            cnt = 0
            while True:
                time.sleep(0.2)
                cnt += 1
                fb.mem[regs.HW_HEALTH_BASE_SIM + regs.REG_HEARTBEAT] = cnt
                stalled = fb.mem.get(
                    regs.HW_HEALTH_BASE_SIM + regs.REG_ERR_INJECT, 0) & 1
                if not stalled:
                    fb.mem[regs.HW_HEALTH_BASE_SIM + regs.REG_STATUS] = 1
        threading.Thread(target=_tick, daemon=True).start()
        return regio
    else:
        backend = DevMemBackend(
            {"hw_health": (regs.HW_HEALTH_BASE_SIM, 0x1000)})
        return RegIO(backend, regs.HW_HEALTH_BASE_SIM)


def build_registry(regio, auto_confirm: bool):
    reg = ToolRegistry()

    def read_sensors():
        s = snap_mod.read_sensors_sysfs()
        return s if s is not None else {"simulated": "37.5C"}

    def read_heartbeat():
        return snap_mod.heartbeat_alive(regio)

    def do_snapshot():
        return snap_mod.render_text(snap_mod.snapshot(regio))

    def inject_fault(kind: str):
        cur = regio.read(regs.REG_ERR_INJECT)
        if kind == "stall":
            regio.write(regs.REG_ERR_INJECT, cur | regs.INJ_STALL_HB)
        elif kind == "error":
            regio.write(regs.REG_ERR_INJECT, cur | regs.INJ_FORCE_ERR)
        else:
            raise ValueError(f"未知故障类型: {kind}")
        return {"injected": kind}

    def clear_fault():
        regio.write(regs.REG_ERR_INJECT, 0)
        regio.write(regs.REG_CTRL, regs.CTRL_HB_EN | regs.CTRL_ERR_CLEAR)
        regio.write(regs.REG_CTRL, regs.CTRL_HB_EN)   # 清除 W1C 位
        return {"cleared": True}

    def reg_read(offset: int):
        return {"offset": hex(offset),
                "value": hex(regio.read(offset))}

    def reg_write(offset: int, value: int):
        regio.write(offset, value)
        return {"offset": hex(offset), "written": hex(value)}

    def help(utterance: str = ""):
        return {"hint": "可以问我：温度/心跳/快照/注入故障/恢复/读写寄存器",
                "utterance": utterance}

    reg.register(Tool("read_sensors", "读取板上温度/电压传感器", read_sensors))
    reg.register(Tool("read_heartbeat", "检查 FPGA 心跳是否在推进",
                      read_heartbeat))
    reg.register(Tool("hw_snapshot", "输出整机健康快照", do_snapshot))
    reg.register(Tool("inject_fault", "注入演示故障",
                      inject_fault,
                      params={"kind": str}, required=["kind"],
                      dangerous=True))
    reg.register(Tool("clear_fault", "清除故障并恢复硬件", clear_fault,
                      dangerous=True))
    reg.register(Tool("reg_read", "读 hw_health 寄存器",
                      reg_read, params={"offset": int}, required=["offset"]))
    reg.register(Tool("reg_write", "写 hw_health 寄存器（危险）",
                      reg_write, params={"offset": int, "value": int},
                      required=["offset", "value"], dangerous=True))
    reg.register(Tool("help", "使用帮助", help,
                      params={"utterance": str}, required=["utterance"]))
    return reg


# ---------------------------------------------------------------- 汇报
REPORT_PROMPT = (
    "你是 FPGA 板载运维助手。请根据工具执行结果，用一两句简洁中文向用户汇报。"
    "结果：\n{result}\n用户原话：{utterance}"
)


def report(backend, utterance: str, result) -> str:
    print(f"[结果] {result}")
    try:
        txt = str(result)
        msgs = [{"role": "system", "content": REPORT_PROMPT.format(
            result=txt, utterance=utterance)}]
        return backend.chat(msgs, temperature=0.3, max_tokens=96)
    except Exception:                                       # noqa: BLE001
        return f"[结果] {result}"


def handle_utterance(backend, reg, regio, utterance, auto_confirm):
    r = intent_mod.route(backend, utterance, reg.prompt_lines(), reg.names())
    print(f"[路由] tool={r.tool} args={r.args} "
          f"conf={r.confidence:.2f} via={r.channel}")
    confirm = (lambda n, a: True) if auto_confirm else None
    try:
        result = reg.execute(r.tool, dict(r.args), confirm=confirm)
    except ParamError as e:
        result = f"参数错误: {e}"
    except ConfirmDenied as e:
        result = f"已拦截: {e}"
    print(report(backend, utterance, result))
    return r.tool, result


# ---------------------------------------------------------------- 巡检（阶段3 预览）
def patrol_once(reg, regio) -> str:
    snap = snap_mod.snapshot(regio)
    verdict = "OK"
    hb = snap.get("heartbeat", {})
    if hb.get("advancing") is False:
        verdict = "ALERT: 心跳停滞"
    elif snap.get("status", {}).get("error_latched"):
        verdict = "ALERT: 错误锁存"
    return f"[巡检 {time.strftime('%H:%M:%S')}] {verdict}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mock", action="store_true")
    ap.add_argument("--backend", choices=["mock", "server"], default="mock")
    ap.add_argument("--server-url", default="http://127.0.0.1:8080")
    ap.add_argument("--patrol", type=int, default=0,
                    help=">0 时每 N 秒巡检一次")
    ap.add_argument("--auto-confirm", action="store_true",
                    help="危险动作自动确认（仅测试）")
    args = ap.parse_args()
    if args.mock:
        args.backend = "mock"

    backend = (MockLLM() if args.backend == "mock"
               else LlamaCppServer(args.server_url))
    regio = make_regio(args)
    reg = build_registry(regio, args.auto_confirm)

    print("ChipDoctor 板载硬件医生  (输入 quit 退出)")
    if args.patrol > 0:
        import threading

        def _loop():
            while True:
                time.sleep(args.patrol)
                print(patrol_once(reg, regio))
        threading.Thread(target=_loop, daemon=True).start()

    while True:
        try:
            line = input("你> ").strip()
        except (EOFError, KeyboardInterrupt):
            break
        if not line:
            continue
        if line.lower() in ("quit", "exit", "q"):
            break
        handle_utterance(backend, reg, regio, line, args.auto_confirm)
    print("bye")


if __name__ == "__main__":
    main()
