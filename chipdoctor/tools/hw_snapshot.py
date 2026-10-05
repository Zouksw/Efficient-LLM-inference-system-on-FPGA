"""整机健康快照：XADC 温度电压（PS 侧 sysfs）+ hw_health 心跳/状态。

板上（PetaLinux）从 /sys/class/hwmon 读 Zynq US+ 的 PMBus/XADC 传感器；
非 Linux 或无硬件时返回占位数据（离线演示用），并通过 `simulated` 标记。
"""
from __future__ import annotations

import os
import platform
import time
from typing import Dict, Optional

import sys
sys.path.insert(0, os.path.join(os.path.dirname(__file__)))

from regio import RegIO                      # noqa: E402
import hw_health_map as regs                 # noqa: E402


def read_sensors_sysfs() -> Optional[Dict[str, float]]:
    """扫描 hwmon，返回 {名字: 摄氏度/毫伏}；无则 None。"""
    if not platform.system().startswith("Linux"):
        return None
    out: Dict[str, float] = {}
    base = "/sys/class/hwmon"
    if not os.path.isdir(base):
        return None
    try:
        for h in sorted(os.listdir(base)):
            name_f = os.path.join(base, h, "name")
            if not os.path.isfile(name_f):
                continue
            name = open(name_f).read().strip()
            for f in sorted(os.listdir(os.path.join(base, h))):
                if not (f.startswith("in") and f.endswith("_input")) \
                        and not (f.startswith("temp") and f.endswith("_input")):
                    continue
                path = os.path.join(base, h, f)
                try:
                    v = int(open(path).read().strip())
                except (OSError, ValueError):
                    continue
                if f.startswith("temp"):
                    out[f"{name}/{f}"] = v / 1000.0        # 毫摄氏度 → ℃
                else:
                    out[f"{name}/{f}"] = v / 1000.0        # 毫伏 → V
    except OSError:
        return None
    return out or None


def heartbeat_alive(regio: RegIO, polls: int = 2,
                    interval: float = 0.3) -> Dict:
    """连续读两次心跳计数：增加则认为硬件在正常运行。"""
    samples = []
    for _ in range(polls):
        samples.append(regio.read(regs.REG_HEARTBEAT))
        if polls > 1:
            time.sleep(interval)
    return {
        "count": samples[-1],
        "advancing": (len(samples) > 1 and samples[-1] != samples[0]),
        "samples": samples,
    }


def snapshot(regio: Optional[RegIO] = None) -> Dict:
    """整机健康快照（阶段1 核心交付）。"""
    snap: Dict = {"ts": time.time()}

    sensors = read_sensors_sysfs()
    snap["sensors"] = sensors if sensors is not None else {"simulated": "37.5C"}
    snap["sensors_simulated"] = sensors is None

    if regio is not None:
        snap["id_ok"] = (regio.read(regs.REG_ID) == regs.ID_VALUE)
        snap["status"] = regs.decode_status(regio.read(regs.REG_STATUS))
        snap["heartbeat"] = heartbeat_alive(regio)
    else:
        snap["id_ok"] = None
        snap["status"] = {"simulated": True}
        snap["heartbeat"] = {"simulated": True}
    return snap


def render_text(snap: Dict) -> str:
    """把快照渲染成给人看的文本（也是喂给 LLM 汇报的素材）。"""
    lines = ["== ChipDoctor 硬件快照 =="]
    s = snap.get("sensors", {})
    if snap.get("sensors_simulated"):
        lines.append("传感器: (模拟数据) 37.5 C")
    else:
        for k, v in s.items():
            lines.append(f"传感器 {k}: {v:.1f}")
    if snap.get("id_ok") is None:
        lines.append("hw_health: (未连接, 模拟)")
    else:
        lines.append(f"hw_health ID 校验: {'通过' if snap['id_ok'] else '失败'}")
        st = snap.get("status", {})
        lines.append(f"  心跳运行: {st.get('heartbeat_running')}")
        lines.append(f"  错误锁存: {st.get('error_latched')}")
        hb = snap.get("heartbeat", {})
        lines.append(f"  心跳计数: {hb.get('count')} "
                     f"({'推进中' if hb.get('advancing') else '停滞!'})")
    return "\n".join(lines)


if __name__ == "__main__":
    print(render_text(snapshot()))
