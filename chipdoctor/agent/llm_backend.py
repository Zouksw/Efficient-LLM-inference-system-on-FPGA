"""LLM 后端抽象：llama.cpp server（板上）与 Mock（离线测试）。

板上使用 llama.cpp 的 llama-server（OpenAI 兼容 /v1/chat/completions 接口），
开发机上用 MockLLM 按脚本回放响应，无需模型即可跑通全链路。
"""
from __future__ import annotations

import json
import urllib.request
from typing import List, Dict, Optional


class LLMBackend:
    """统一接口：输入消息列表，返回模型文本。"""

    def chat(self, messages: List[Dict[str, str]],
             temperature: float = 0.1, max_tokens: int = 128) -> str:
        raise NotImplementedError


class LlamaCppServer(LLMBackend):
    """对接 llama.cpp llama-server 的 OpenAI 兼容接口。"""

    def __init__(self, base_url: str = "http://127.0.0.1:8080",
                 timeout: float = 60.0, model: str = "default"):
        self.base_url = base_url.rstrip("/")
        self.timeout = timeout
        self.model = model

    def chat(self, messages, temperature=0.1, max_tokens=128):
        payload = {
            "model": self.model,
            "messages": messages,
            "temperature": temperature,
            "max_tokens": max_tokens,
            "stream": False,
        }
        req = urllib.request.Request(
            self.base_url + "/v1/chat/completions",
            data=json.dumps(payload).encode("utf-8"),
            headers={"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=self.timeout) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        return data["choices"][0]["message"]["content"]


class MockLLM(LLMBackend):
    """离线测试后端：按预设脚本依次回放，脚本报 KeyError 时返回固定兜底文本。

    scripts: List[str] —— 每次 chat() 弹出一个作为"模型输出"。
    """

    DEFAULT_FALLBACK = "抱歉，我没有理解。"

    def __init__(self, scripts: Optional[List[str]] = None):
        self.scripts = list(scripts or [])
        self.calls: List[Dict] = []          # 记录请求便于断言
        self.fallback = self.DEFAULT_FALLBACK

    def chat(self, messages, temperature=0.1, max_tokens=128):
        self.calls.append({"messages": messages,
                           "temperature": temperature,
                           "max_tokens": max_tokens})
        if self.scripts:
            return self.scripts.pop(0)
        return self.fallback
