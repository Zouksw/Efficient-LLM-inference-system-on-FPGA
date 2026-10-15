"""板端控制面框架离线单测：无需模型、无需板卡、纯 Python。

运行：python3 tests/test_offline.py   （期望 16 项全 PASS）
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

# 通用测试用白名单区间（模拟 M1 加速器控制寄存器段）
BASE_ADDR = 0x40000000
REG_ID, REG_SCRATCH = 0x00, 0x14


class TestJsonExtract(unittest.TestCase):
    def test_plain(self):
        self.assertEqual(
            intent_mod._extract_json('{"tool":"help","args":{},"confidence":0.5}'),
            {"tool": "help", "args": {}, "confidence": 0.5})

    def test_fenced(self):
        txt = '好的，结果如下：\n```json\n{"tool":"reg_read","args":{},"confidence":0.9}\n```'
        self.assertEqual(intent_mod._extract_json(txt)["tool"], "reg_read")

    def test_garbage(self):
        self.assertIsNone(intent_mod._extract_json("我不会输出 json"))
        self.assertIsNone(intent_mod._extract_json(""))


class TestRoute(unittest.TestCase):
    TOOLS = ["reg_read", "reg_write", "help"]

    def test_llm_channel(self):
        m = MockLLM(scripts=['{"tool":"reg_read","args":{"offset":20},'
                             '"confidence":0.95}'])
        r = intent_mod.route(m, "读一下 0x14 寄存器", "prompt", self.TOOLS)
        self.assertEqual((r.tool, r.channel), ("reg_read", "llm"))
        self.assertEqual(r.args["offset"], 20)

    def test_llm_low_confidence_falls_to_rule(self):
        m = MockLLM(scripts=['{"tool":"reg_read","args":{},"confidence":0.2}'])
        r = intent_mod.route(m, "读取寄存器 0x10", "prompt", self.TOOLS)
        self.assertEqual((r.tool, r.channel), ("reg_read", "rule"))
        self.assertEqual(r.args["offset"], 16)

    def test_llm_garbage_falls_to_rule(self):
        m = MockLLM(scripts=["嗯…这个我不太确定呢"])
        r = intent_mod.route(m, "看看 0x20 寄存器", "prompt", self.TOOLS)
        self.assertEqual((r.tool, r.channel), ("reg_read", "rule"))

    def test_rule_zh_and_en(self):
        m = MockLLM()
        r = intent_mod.route(m, "读取寄存器 0x14", "p", self.TOOLS)
        self.assertEqual(r.tool, "reg_read")
        r = intent_mod.route(m, "read register 0x14", "p", self.TOOLS)
        self.assertEqual(r.tool, "reg_read")
        r = intent_mod.route(m, "把 0x14 寄存器写成 3", "p", self.TOOLS)
        self.assertEqual((r.tool, r.args["offset"], r.args["value"]),
                         ("reg_write", 20, 3))

    def test_fallback_help(self):
        r = intent_mod.route(MockLLM(), "今天天气如何", "p", self.TOOLS)
        self.assertEqual(r.tool, "help")


class TestRegIO(unittest.TestCase):
    def test_fake_readwrite(self):
        fb = FakeBackend({"accel": (BASE_ADDR, 0x1000)},
                         init={(BASE_ADDR, REG_ID): 0x2026A001})
        io = RegIO(fb, BASE_ADDR)
        self.assertEqual(io.read(REG_ID), 0x2026A001)
        io.write(REG_SCRATCH, 0xDEADBEEF)
        self.assertEqual(io.read(REG_SCRATCH), 0xDEADBEEF)
        self.assertEqual(fb.writes[-1], (BASE_ADDR, REG_SCRATCH, 0xDEADBEEF))

    def test_whitelist_rejects_unknown_base(self):
        fb = FakeBackend({"accel": (BASE_ADDR, 0x1000)})
        io = RegIO(fb, 0x43C00000)                    # 不在白名单
        with self.assertRaises(PermissionError):
            io.read(0x0)

    def test_alignment(self):
        io = RegIO(FakeBackend({"accel": (BASE_ADDR, 0x1000)}), BASE_ADDR)
        with self.assertRaises(ValueError):
            io.read(0x3)                               # 非 4 字节对齐

    def test_devmem_importable(self):
        # 板上后端至少可导入（构造需要 /dev/mem，不在开发机构造）
        self.assertTrue(hasattr(DevMemBackend, "read32"))


class TestRegistryEndToEnd(unittest.TestCase):
    def _build(self):
        fb = FakeBackend({"accel": (BASE_ADDR, 0x1000)},
                         init={(BASE_ADDR, REG_ID): 0x2026A001})
        io = RegIO(fb, BASE_ADDR)
        reg = ToolRegistry(audit_path=os.path.join(tempfile.gettempdir(),
                                                   "cd_audit_test.jsonl"))

        reg.register(Tool("reg_read",
                          "读控制寄存器", lambda offset: io.read(offset),
                          params={"offset": int}, required=["offset"]))
        reg.register(Tool("reg_write", "写控制寄存器",
                          lambda offset, value: io.write(offset, value),
                          params={"offset": int, "value": int},
                          required=["offset", "value"], dangerous=True))
        return reg, io

    def test_read_tool(self):
        reg, _ = self._build()
        self.assertEqual(reg.execute("reg_read", {"offset": REG_ID}),
                         0x2026A001)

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
            reg.execute("reg_write", {"offset": REG_SCRATCH, "value": 1})  # 无确认
        reg.execute("reg_write", {"offset": REG_SCRATCH, "value": 1},
                    confirm=lambda n, a: True)
        self.assertEqual(io.read(REG_SCRATCH), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
