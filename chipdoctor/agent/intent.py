"""意图路由：把用户话语映射为 {tool, args, confidence}。

双通道设计（0.6B 小模型可靠性核心）：
  1. LLM 通道：few-shot 提示词要求输出严格 JSON（含 confidence）；
     解析失败 / confidence < 阈值 时走 2；
  2. 规则通道：中英文关键词匹配 + 少量参数抽取（板卡号/数值）。
两条通道产物统一为 RouteResult；都失败则路由到 help（安全默认）。
"""
from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from typing import Dict, Any, List, Optional

from llm_backend import LLMBackend

SYSTEM_PROMPT = (
    "你是 FPGA 板载运维助手的意图分类器。根据用户话语从工具白名单中选择一个工具，"
    "只输出一个 JSON 对象，不要输出任何其他文字。格式：\n"
    '{"tool": "工具名", "args": {参数字典}, "confidence": 0到1的小数}\n'
    "没有合适工具时输出：\n"
    '{"tool": "help", "args": {}, "confidence": 0.5}'
)

FEWSHOT = [
    {"role": "user", "content": "板子现在温度多少？"},
    {"role": "assistant",
     "content": '{"tool": "read_sensors", "args": {}, "confidence": 0.95}'},
    {"role": "user", "content": "FPGA 还活着吗？"},
    {"role": "assistant",
     "content": '{"tool": "read_heartbeat", "args": {}, "confidence": 0.95}'},
    {"role": "user", "content": "帮我读一下 0x14 地址的寄存器"},
    {"role": "assistant",
     "content": '{"tool": "reg_read", "args": {"offset": 20}, "confidence": 0.9}'},
    {"role": "user", "content": "把心跳停掉模拟一次死机"},
    {"role": "assistant",
     "content": '{"tool": "inject_fault", "args": {"kind": "stall"}, "confidence": 0.9}'},
]

CONFIDENCE_THRESHOLD = 0.6


@dataclass
class RouteResult:
    tool: str
    args: Dict[str, Any] = field(default_factory=dict)
    confidence: float = 0.0
    channel: str = "unknown"            # llm / rule / fallback


# ---------------------------------------------------------------- LLM 通道
def _extract_json(text: str) -> Optional[dict]:
    """从模型输出中提取首个完整 JSON 对象（容忍 ```json 围栏和前后废话）。

    用括号配平扫描而非简单正则，以正确处理嵌套的 {"args":{...}}。
    """
    text = text.strip()
    if text.startswith("```"):
        text = text.strip("`")                      # 去掉围栏残留
        text = text.split("json", 1)[-1]
    start = text.find("{")
    if start < 0:
        return None
    depth = 0
    for i in range(start, len(text)):
        c = text[i]
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                try:
                    obj = json.loads(text[start:i + 1])
                except json.JSONDecodeError:
                    return None
                if isinstance(obj, dict) and "tool" in obj:
                    return obj
                return None
    return None


def route_llm(backend: LLMBackend, utterance: str,
              registry_prompt: str) -> Optional[RouteResult]:
    messages = [{"role": "system",
                 "content": SYSTEM_PROMPT + "\n工具白名单：\n" + registry_prompt}]
    messages += FEWSHOT
    messages.append({"role": "user", "content": utterance})
    raw = backend.chat(messages, temperature=0.0, max_tokens=64)
    obj = _extract_json(raw)
    if obj is None:
        return None
    conf = obj.get("confidence", 0.0)
    try:
        conf = float(conf)
    except (TypeError, ValueError):
        return None
    if conf < CONFIDENCE_THRESHOLD:
        return None
    args = obj.get("args", {})
    if not isinstance(args, dict):
        args = {}
    return RouteResult(tool=str(obj["tool"]), args=args,
                       confidence=conf, channel="llm")


# ---------------------------------------------------------------- 规则通道
_RULES: List = [
    # (正则, 工具名, 参数提取函数)
    (r"(温度|电压|功耗|传感器|temp(erature)?|volt|power|sensor)", "read_sensors",
     lambda m: {}),
    (r"(活着|心跳|健康|卡死|挂了|alive|heartbeat|health|hang)", "read_heartbeat",
     lambda m: {}),
    (r"(快照|全部状态|整体状态|snapshot|overview)", "hw_snapshot",
     lambda m: {}),
    (r"(故障注入|注入故障|模拟.*死机|simulate.*(fault|hang)|inject)", "inject_fault",
     lambda m: {"kind": "stall"} if re.search(r"死机|hang|stall|停", m.string)
               else {"kind": "error"}),
    (r"(恢复|清除错误|清除故障|修复|clear|recover|fix)", "clear_fault",
     lambda m: {}),
]

_ADDR_RE = re.compile(r"0x([0-9a-fA-F]+)")


def route_rule(utterance: str, known_tools: List[str]) -> Optional[RouteResult]:
    for pat, tool, argf in _RULES:
        m = re.search(pat, utterance, re.I)
        if m and tool in known_tools:
            return RouteResult(tool=tool, args=argf(m),
                               confidence=0.7, channel="rule")
    return None


# ---------------------------------------------------------------- 总入口
def route(backend: LLMBackend, utterance: str,
          registry_prompt: str, known_tools: List[str]) -> RouteResult:
    r = route_llm(backend, utterance, registry_prompt)
    if r is not None:
        return r
    r = route_rule(utterance, known_tools)
    if r is not None:
        return r
    return RouteResult(tool="help", args={"utterance": utterance},
                       confidence=0.0, channel="fallback")
