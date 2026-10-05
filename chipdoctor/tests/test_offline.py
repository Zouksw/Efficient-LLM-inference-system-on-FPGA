"""ChipDoctor 离线全链路单测：无需模型、无需板卡、纯 Python。

运行：python3 tests/test_offline.py   （期望 9 项全 PASS）
"""
from __future__ import annotations

import os
import sys
import tempfile
import unittest

BASE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(BASE, "..", "agent"))
sys.path.insert(0, os.path.join(BASE, "..", "tools"))

from llm_backend import MockLLM                      # noqa: E402
from tools_registry import (Tool, ToolRegistry,      # noqa: E402
                            ParamError, ConfirmDenied)
import intent as intent_mod                           # noqa: E402
from regio import FakeBackend, RegIO, DevMemBackend   # noqa: E402
import hw_health_map as regs                          # noqa: E402
import hw_snapshot as snap_mod                        # noqa: E402


class TestJsonExtract(unittest.TestCase):
    def test_plain(self):
        self.assertEqual(
            intent_mod._extract_json('{"tool":"help","args":{},"confidence":0.5}'),
            {"tool": "help", "args": {}, "confidence": 0.5})

    def test_fenced(self):
        txt = '好的，结果如下：\n```json\n{"tool":"read_sensors","args":{},"confidence":0.9}\n```'
        self.assertEqual(intent_mod._extract_json(txt)["tool"], "read_sensors")

    def test_garbage(self):
        self.assertIsNone(intent_mod._extract_json("我不会输出 json"))
        self.assertIsNone(intent_mod._extract_json(""))


class TestRoute(unittest.TestCase):
    TOOLS = ["read_sensors", "read_heartbeat", "hw_snapshot",
             "inject_fault", "clear_fault", "reg_read", "reg_write", "help"]

    def test_llm_channel(self):
        m = MockLLM(scripts=['{"tool":"read_heartbeat","args":{},'
                             '"confidence":0.95}'])
        r = intent_mod.route(m, "FPGA 还活着吗", "prompt", self.TOOLS)
        self.assertEqual((r.tool, r.channel), ("read_heartbeat", "llm"))

    def test_llm_low_confidence_falls_to_rule(self):
        m = MockLLM(scripts=['{"tool":"read_sensors","args":{},"confidence":0.2}'])
        r = intent_mod.route(m, "板子温度多少", "prompt", self.TOOLS)
        self.assertEqual((r.tool, r.channel), ("read_sensors", "rule"))

    def test_llm_garbage_falls_to_rule(self):
        m = MockLLM(scripts=["嗯…这个我不太确定呢"])
        r = intent_mod.route(m, "帮我看看心跳", "prompt", self.TOOLS)
        self.assertEqual((r.tool, r.channel), ("read_heartbeat", "rule"))

    def test_rule_zh_and_en(self):
        m = MockLLM()
        r = intent_mod.route(m, "温度怎么样", "p", self.TOOLS)
        self.assertEqual(r.tool, "read_sensors")
        r = intent_mod.route(m, "what is the temperature", "p", self.TOOLS)
        self.assertEqual(r.tool, "read_sensors")
        r = intent_mod.route(m, "模拟一次死机", "p", self.TOOLS)
        self.assertEqual((r.tool, r.args["kind"]), ("inject_fault", "stall"))

    def test_fallback_help(self):
        r = intent_mod.route(MockLLM(), "今天天气如何", "p", self.TOOLS)
        self.assertEqual(r.tool, "help")


class TestRegIO(unittest.TestCase):
    def test_fake_readwrite(self):
        fb = FakeBackend({"hw_health": (0x43C00000, 0x1000)},
                         init={(0x43C00000, regs.REG_ID): regs.ID_VALUE})
        io = RegIO(fb, 0x43C00000)
        self.assertEqual(io.read(regs.REG_ID), regs.ID_VALUE)
        io.write(regs.REG_SCRATCH, 0xDEADBEEF)
        self.assertEqual(io.read(regs.REG_SCRATCH), 0xDEADBEEF)
        self.assertEqual(fb.writes[-1], (0x43C00000, regs.REG_SCRATCH,
                                         0xDEADBEEF))

    def test_whitelist_rejects_unknown_base(self):
        fb = FakeBackend({"hw_health": (0x43C00000, 0x1000)})
        io = RegIO(fb, 0x40000000)                    # 不在白名单
        with self.assertRaises(PermissionError):
            io.read(0x0)

    def test_alignment(self):
        io = RegIO(FakeBackend({"hw_health": (0x43C00000, 0x1000)}),
                   0x43C00000)
        with self.assertRaises(ValueError):
            io.read(0x3)                               # 非 4 字节对齐

    def test_devmem_importable(self):
        # 板上后端至少可导入（构造需要 /dev/mem，不在开发机构造）
        self.assertTrue(hasattr(DevMemBackend, "read32"))


class TestRegistryEndToEnd(unittest.TestCase):
    def _build(self):
        fb = FakeBackend({"hw_health": (0x43C00000, 0x1000)},
                         init={(0x43C00000, regs.REG_ID): regs.ID_VALUE})
        io = RegIO(fb, 0x43C00000)
        reg = ToolRegistry(audit_path=os.path.join(tempfile.gettempdir(),
                                                   "cd_audit_test.jsonl"))

        reg.register(Tool("read_heartbeat",
                          "检查心跳", lambda: {"count": io.read(
                              regs.REG_HEARTBEAT)}))
        reg.register(Tool("reg_write", "写寄存器",
                          lambda offset, value: io.write(offset, value),
                          params={"offset": int, "value": int},
                          required=["offset", "value"], dangerous=True))
        return reg, io

    def test_read_tool(self):
        reg, _ = self._build()
        self.assertEqual(reg.execute("read_heartbeat", {}), {"count": 0})

    def test_unknown_tool_rejected(self):
        reg, _ = self._build()
        with self.assertRaises(ParamError):
            reg.execute("rm_rf", {})

    def test_bad_param_type(self):
        reg, _ = self._build()
        with self.assertRaises(ParamError):
            reg.execute("reg_write", {"offset": "0x14", "value": 5})

    def test_dangerous_needs_confirm(self):
        reg, io = self._build()
        with self.assertRaises(ConfirmDenied):
            reg.execute("reg_write", {"offset": 20, "value": 1})  # 无确认
        reg.execute("reg_write", {"offset": 20, "value": 1},
                    confirm=lambda n, a: True)
        self.assertEqual(io.read(regs.REG_SCRATCH), 1)


class TestSnapshot(unittest.TestCase):
    def test_render(self):
        txt = snap_mod.render_text(snap_mod.snapshot(None))
        self.assertIn("快照", txt)

    def test_decode_status(self):
        d = regs.decode_status(regs.STS_HB_RUNNING | regs.STS_ERR_LATCH)
        self.assertEqual(d, {"heartbeat_running": True,
                             "error_latched": True,
                             "inject_active": False})


if __name__ == "__main__":
    unittest.main(verbosity=2)
