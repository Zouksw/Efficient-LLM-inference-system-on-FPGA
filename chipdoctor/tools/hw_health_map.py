"""hw_health IP 的寄存器映射 —— 必须与 F:\FPGA\rtl\hw_health.v 严格一致。

基地址在 Block Design 集成时分配（计划 0x43C0_0000，AXI LITE 常用区），
仿真/离线测试用 HW_HEALTH_BASE_SIM。

偏移   名称         访问   说明
0x00   ID           RO     固定 0x48574831 ("HWH1")
0x04   CTRL         RW     bit0 心跳使能  bit1 错误清除(W1C)  bit2 LED 使能
0x08   STATUS       RO     bit0 心跳运行  bit1 错误已锁存  bit2 故障注入生效
0x0C   HEARTBEAT    RO     心跳计数器（使能时每 2^HB_DIV 周期 +1）
0x10   ERR_INJECT   RW     bit0 停止心跳(模拟死机)  bit1 强制错误
0x14   SCRATCH      RW     读写测试寄存器
"""
from __future__ import annotations

HW_HEALTH_BASE = 0xA000_0000         # BD 地址编辑器实际分配（M_AXI_HPM0_FPD）
HW_HEALTH_BASE_SIM = HW_HEALTH_BASE  # 兼容旧名称

REG_ID         = 0x00
REG_CTRL       = 0x04
REG_STATUS     = 0x08
REG_HEARTBEAT  = 0x0C
REG_ERR_INJECT = 0x10
REG_SCRATCH    = 0x14

ID_VALUE       = 0x48574831           # "HWH1"

CTRL_HB_EN     = 1 << 0
CTRL_ERR_CLEAR = 1 << 1
CTRL_LED_EN    = 1 << 2

STS_HB_RUNNING = 1 << 0
STS_ERR_LATCH  = 1 << 1
STS_INJECT_ACT = 1 << 2

INJ_STALL_HB   = 1 << 0
INJ_FORCE_ERR  = 1 << 1


def decode_status(sts: int) -> dict:
    return {
        "heartbeat_running": bool(sts & STS_HB_RUNNING),
        "error_latched":     bool(sts & STS_ERR_LATCH),
        "inject_active":     bool(sts & STS_INJECT_ACT),
    }
