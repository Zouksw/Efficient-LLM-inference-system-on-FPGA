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
    "你是 FPGA 加速器控制助手的意图分类器。根据用户话语从工具白名单中选择一个工具，"
    "只输出一个 JSON 对象，不要输出任何其他文字。格式：\n"
    '{"tool": "工具名", "args": {参数字典}, "confidence": 0到1的小数}\n'
    "没有合适工具时输出：\n"
    '{"tool": "help", "args": {}, "confidence": 0.5}'
)

FEWSHOT = [
    {"role": "user", "content": "帮我读一下 0x14 地址的寄存器"},
    {"role": "assistant",
     "content": '{"tool": "reg_read", "args": {"offset": 20}, "confidence": 0.9}'},
    {"role": "user", "content": "把 0x14 寄存器写成 3"},
    {"role": "assistant",
     "content": '{"tool": "reg_write", "args": {"offset": 20, "value": 3}, "confidence": 0.9}'},
    {"role": "user", "content": "加速器现在忙不忙？"},
    {"role": "assistant",
     "content": '{"tool": "reg_read", "args": {"offset": 0}, "confidence": 0.8}'},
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
_ADDR_RE = re.compile(r"0x([0-9a-fA-F]+)")
_VAL_RE = re.compile(r"(?:=|写成?|设为?|置为?|value)\s*(\d+)")


def _args_offset(m) -> Dict[str, int]:
    a = _ADDR_RE.search(m.string)
    return {"offset": int(a.group(1), 16)} if a else {"offset": 0}


def _args_offset_value(m) -> Dict[str, int]:
    a = _ADDR_RE.search(m.string)
    v = _VAL_RE.search(m.string)
    return {"offset": int(a.group(1), 16) if a else 0,
            "value": int(v.group(1)) if v else 0}


_RULES: List = [
    # (正则, 工具名, 参数提取函数)
    (r"(读|读取|看看|查询).*(寄存器|0x[0-9a-fA-F]+)|read.*(reg|0x)", "reg_read",
     _args_offset),
    (r"(?=.*(写|写入|设置|write))(?=.*(寄存器|0x[0-9a-fA-F]+|reg)).*",
     "reg_write", _args_offset_value),
    (r"(帮助|怎么用|用法|help|usage)", "help",
     lambda m: {}),
]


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
