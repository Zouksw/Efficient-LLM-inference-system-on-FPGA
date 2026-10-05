"""工具白名单注册表：参数校验、危险动作确认、审计日志。

设计原则（见项目 README）：
- LLM 只能"点菜"，不能"进厨房"——可调用的工具全部显式注册；
- 每个工具声明参数 schema（类型 + 取值），执行前校验；
- dangerous=True 的工具（写硬件）默认需要 confirm 回调放行；
- 所有调用（无论成败）写入 JSONL 审计日志。
"""
from __future__ import annotations

import json
import time
from dataclasses import dataclass, field
from typing import Callable, Dict, Any, List, Optional


@dataclass
class Tool:
    name: str
    description: str                      # 会拼进意图路由的提示词
    handler: Callable[[Dict[str, Any]], Any]
    params: Dict[str, type] = field(default_factory=dict)
    required: List[str] = field(default_factory=list)
    dangerous: bool = False               # True 则执行前需要确认

    def schema_line(self) -> str:
        ps = ", ".join(f"{n}:{t.__name__}" for n, t in self.params.items())
        req = ",".join(self.required) if self.required else "无"
        tag = " [危险:需确认]" if self.dangerous else ""
        return f"- {self.name}({ps}) 必填:{req}{tag} —— {self.description}"


class ParamError(Exception):
    pass


class ConfirmDenied(Exception):
    pass


class ToolRegistry:
    def __init__(self, audit_path: str = "/tmp/chipdoctor_audit.jsonl"):
        self._tools: Dict[str, Tool] = {}
        self.audit_path = audit_path

    # ---- 注册 ----
    def register(self, tool: Tool):
        if tool.name in self._tools:
            raise ValueError(f"工具重名: {tool.name}")
        self._tools[tool.name] = tool
        return tool

    def names(self):
        return list(self._tools)

    def prompt_lines(self) -> str:
        return "\n".join(t.schema_line() for t in self._tools.values())

    # ---- 执行 ----
    def validate(self, name: str, args: Dict[str, Any]):
        tool = self._tools.get(name)
        if tool is None:
            raise ParamError(f"未知工具: {name}（不在白名单）")
        for k, v in args.items():
            if k not in tool.params:
                raise ParamError(f"工具 {name} 不接受参数 {k}")
            if not isinstance(v, tool.params[k]):
                raise ParamError(
                    f"参数 {k} 类型应为 {tool.params[k].__name__}")
        for r in tool.required:
            if r not in args:
                raise ParamError(f"缺少必填参数 {r}")

    def execute(self, name: str, args: Dict[str, Any],
                confirm: Optional[Callable[[str, Dict], bool]] = None):
        self.validate(name, args)
        tool = self._tools[name]
        if tool.dangerous:
            if confirm is None or not confirm(name, args):
                self._audit(name, args, "DENIED")
                raise ConfirmDenied(f"危险工具 {name} 未获确认，已拒绝")
        try:
            result = tool.handler(**args)
        except Exception as e:                     # noqa: BLE001
            self._audit(name, args, f"ERROR: {e}")
            raise
        self._audit(name, args, "OK")
        return result

    # ---- 审计 ----
    def _audit(self, name, args, status):
        rec = {"ts": time.time(), "tool": name, "args": args,
               "status": status}
        try:
            with open(self.audit_path, "a", encoding="utf-8") as f:
                f.write(json.dumps(rec, ensure_ascii=False) + "\n")
        except OSError:
            pass                                  # 审计失败不阻断主流程
