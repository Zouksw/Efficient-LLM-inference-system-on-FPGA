"""llama-server 客户端：替换 ReAct 官方 OpenAI Completion 调用。

官方调用语义（事实来源：ysymyth/ReAct master 的 hotpotqa.ipynb 与 FEVER.ipynb
cell 1，2026-10-24 经 api.github.com 逐行核对，两个 notebook 完全一致）::

    def llm(prompt, stop=["\\n"]):
        response = openai.Completion.create(
          model="text-davinci-002",
          prompt=prompt,
          temperature=0,
          max_tokens=100,
          top_p=1,
          frequency_penalty=0.0,
          presence_penalty=0.0,
          stop=stop
        )
        return response["choices"][0]["text"]

官方未传 echo（echo 默认 False，prompt 不回显在补全里），本移植同样不传。

llama-server 接口事实来源：chipdoctor/deploy/src/llama.cpp/tools/server/README.md
- POST /completion（README.md:492-612）：prompt/temperature/n_predict/stop(JSON
  数组)/seed/top_p/frequency_penalty/presence_penalty/cache_prompt/stream；
  响应含 content、stop_type(none|eos|limit|word)、tokens_evaluated、timings。
- POST /v1/chat/completions（README.md:1434-1559）：OpenAI 兼容；choices[0].
  message.content、choices[0].finish_reason、usage.prompt_tokens/
  completion_tokens（可缺省）、timings.{prompt_n,cache_n,predicted_n,prompt_ms}。
- GET /health（README.md:479-487）：200 = {"status":"ok"}；503 = 模型加载中。

板上已验证的参考实现：chipdoctor/agent/llm_backend.py（LlamaCppServer 用
urllib.request POST /v1/chat/completions，取 choices[0].message.content）。

运行环境硬约束：仅 Python 标准库，3.9+ 语法（板卡 PetaLinux 无 pip 第三方库）。
"""

import json
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from typing import Any, Dict, List, Optional

__all__ = ["LLMResult", "LLMError", "LlamaClient"]

# ---- 官方协议常量（hotpotqa.ipynb / FEVER.ipynb cell 1 逐字核对） ----
DEFAULT_STOP = ["\n"]  # 官方 llm() 的 stop 形参默认值
OFFICIAL_TOP_P = 1.0
OFFICIAL_FREQUENCY_PENALTY = 0.0
OFFICIAL_PRESENCE_PENALTY = 0.0

# 停止原因归一化：/completion 的 stop_type -> OpenAI 风格 finish_reason
_STOP_TYPE_MAP = {
    "eos": "stop",
    "word": "stop",  # 命中 stop 数组中的停止串，等价于 OpenAI 的 "stop"
    "limit": "length",  # 达到 n_predict 上限，等价于 OpenAI 的 "length"
    "none": None,
}

PROMPT_MODES = ("chat", "raw")


@dataclass
class LLMResult:
    """一次 complete() 的结果。

    text           模型输出文本（chat 模式为 message.content，raw 模式为 content，
                   均不含停止串本身——与官方 choices[0]["text"] 语义一致）。
    prompt_tokens  服务器报告的 prompt token 数，缺省为 None（契约允许缺省）。
    completion_tokens 生成 token 数，缺省为 None（契约允许缺省）。
    latency_ms     客户端测得的整次 HTTP 请求墙钟（毫秒，始终有值）。
    finish_reason  归一化停止原因："stop" | "length" | None（未知/流式中）。
    first_token_ms 首个 token 前的服务器耗时估算（timings.prompt_ms，非流式下
                   prompt 处理完成即产出首 token），服务器未报告则为 None。
    """

    text: str
    prompt_tokens: Optional[int] = None
    completion_tokens: Optional[int] = None
    latency_ms: float = 0.0
    finish_reason: Optional[str] = None
    first_token_ms: Optional[float] = None


class LLMError(RuntimeError):
    """complete()/health() 之外的调用在重试耗尽或不可重试失败后抛出。"""


class LlamaClient:
    """llama-server（llama.cpp）客户端，官方 OpenAI Completion 的替代。

    prompt_mode="chat"：POST /v1/chat/completions，服务器套模型自带 chat 模板
    （适合 Qwen3 等 instruct 模型）；
    prompt_mode="raw"：POST /completion，原文提示词直发（最贴近官方 PaLM/
    text-davinci-002 补全行为）。

    no_think=True 时关闭 Qwen3 系列的思考模式（仅 chat 模式生效，经
    chat_template_kwargs enable_thinking=False，模板级、prompt 零污染）。raw
    模式不做任何注入：实测（PORT_NOTES §8）裸 raw 补全不触发思考前缀，而字面
    " /no_think" 拼接会污染官方协议的续写点（"...Thought 2: /no_think"）。
    """

    def __init__(
        self,
        base_url: str = "http://127.0.0.1:8080",
        timeout_s: float = 600.0,
        no_think: bool = False,
        prompt_mode: str = "chat",
        model: str = "local",
        max_retries: int = 3,
        retry_backoff_s: float = 1.0,
    ):
        if prompt_mode not in PROMPT_MODES:
            raise ValueError(
                "prompt_mode 必须是 %r 之一，收到 %r" % (PROMPT_MODES, prompt_mode)
            )
        if max_retries < 3:
            # 契约：网络错误/5xx/超时至少重试 3 次。
            raise ValueError("max_retries 至少为 3（契约要求至少重试 3 次）")
        self.base_url = base_url.rstrip("/")
        self.timeout_s = timeout_s
        self.no_think = no_think
        self.prompt_mode = prompt_mode
        self.model = model
        self.max_retries = max_retries
        self.retry_backoff_s = retry_backoff_s

    # ------------------------------------------------------------------
    # 公开 API
    # ------------------------------------------------------------------

    def complete(
        self,
        prompt: str,
        *,
        stop: Optional[List[str]] = None,
        max_tokens: int = 100,
        temperature: float = 0.0,
        seed: Optional[int] = None,
    ) -> LLMResult:
        """生成一次补全。

        stop 传 None 时用官方默认 ["\\n"]（对齐官方 llm(prompt, stop=["\\n"])）。
        max_tokens/temperature 默认值即官方常量 100/0。
        seed=None 时不向服务器发送 seed 字段（llama-server 默认 -1 随机；
        temperature=0 贪心解码下输出本就确定）。
        """
        stop = list(stop) if stop is not None else list(DEFAULT_STOP)
        if self.prompt_mode == "chat":
            path, payload = self._build_chat_request(
                prompt, stop, max_tokens, temperature, seed
            )
        else:
            path, payload = self._build_raw_request(
                prompt, stop, max_tokens, temperature, seed
            )

        started = time.monotonic()
        data = self._request_with_retry(path, payload)
        latency_ms = (time.monotonic() - started) * 1000.0

        if self.prompt_mode == "chat":
            return self._parse_chat_response(data, latency_ms)
        return self._parse_raw_response(data, latency_ms)

    def health(self) -> bool:
        """探活：GET /health。200 -> True；503（模型加载中）或网络异常 -> False。

        不重试、不抛异常（README.md:479-487）。
        """
        timeout = min(self.timeout_s, 10.0)
        req = urllib.request.Request(
            self.base_url + "/health", method="GET"
        )
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                return 200 <= resp.status < 300
        except urllib.error.HTTPError:
            return False
        except (urllib.error.URLError, OSError):
            return False

    # ------------------------------------------------------------------
    # 请求构造
    # ------------------------------------------------------------------

    def _build_chat_request(
        self,
        prompt: str,
        stop: List[str],
        max_tokens: int,
        temperature: float,
        seed: Optional[int],
    ):
        payload: Dict[str, Any] = {
            "model": self.model,
            "messages": [{"role": "user", "content": prompt}],
            "temperature": temperature,
            "max_tokens": max_tokens,
            "top_p": OFFICIAL_TOP_P,
            "frequency_penalty": OFFICIAL_FREQUENCY_PENALTY,
            "presence_penalty": OFFICIAL_PRESENCE_PENALTY,
            "stop": stop,
            "stream": False,
            "cache_prompt": True,
        }
        if seed is not None:
            payload["seed"] = seed
        if self.no_think:
            # Qwen3 模板变量：enable_thinking=False 时模板给 assistant 前缀预置
            # 空 <think></think>，思考关闭且 prompt 保持逐字节官方口径。
            # 板上实测（llama.cpp f5027fb）：kwarg 生效、裸 prompt 会思考烧满
            # max_tokens（PORT_NOTES §8，2026-11-12）。
            payload["chat_template_kwargs"] = {"enable_thinking": False}
        return "/v1/chat/completions", payload

    def _build_raw_request(
        self,
        prompt: str,
        stop: List[str],
        max_tokens: int,
        temperature: float,
        seed: Optional[int],
    ):
        # /completion 用 n_predict 表达生成上限（README.md:532），其余采样参数
        # 与官方 openai.Completion.create 一一对应。
        payload: Dict[str, Any] = {
            "prompt": prompt,
            "temperature": temperature,
            "n_predict": max_tokens,
            "top_p": OFFICIAL_TOP_P,
            "frequency_penalty": OFFICIAL_FREQUENCY_PENALTY,
            "presence_penalty": OFFICIAL_PRESENCE_PENALTY,
            "stop": stop,
            "stream": False,
            "cache_prompt": True,
        }
        if seed is not None:
            payload["seed"] = seed
        return "/completion", payload

    # ------------------------------------------------------------------
    # 响应解析
    # ------------------------------------------------------------------

    @staticmethod
    def _first_token_ms(timings: Optional[Dict[str, Any]]) -> Optional[float]:
        # 非流式下 prompt 处理完成即产出首 token，prompt_ms 是首 token 延迟的
        # 服务器侧估算（timings 字段定义见 README.md:1527-1537）。
        if isinstance(timings, dict):
            value = timings.get("prompt_ms")
            if isinstance(value, (int, float)):
                return float(value)
        return None

    @classmethod
    def _prompt_tokens_from_timings(cls, timings: Optional[Dict[str, Any]]) -> Optional[int]:
        # chat 响应的 usage 只有 prompt_tokens（不含 cache 复用）；timings 里
        # prompt_n + cache_n 才是完整 prompt 长度（README.md:1543）。
        if isinstance(timings, dict):
            prompt_n = timings.get("prompt_n")
            cache_n = timings.get("cache_n", 0)
            if isinstance(prompt_n, int):
                cache = cache_n if isinstance(cache_n, int) else 0
                return prompt_n + cache
        return None

    @staticmethod
    def _predicted_tokens_from_timings(timings: Optional[Dict[str, Any]]) -> Optional[int]:
        if isinstance(timings, dict):
            value = timings.get("predicted_n")
            if isinstance(value, int):
                return value
        return None

    @staticmethod
    def _usage_int(usage: Optional[Dict[str, Any]], key: str) -> Optional[int]:
        if isinstance(usage, dict):
            value = usage.get(key)
            if isinstance(value, int):
                return value
        return None

    def _parse_chat_response(self, data: Dict[str, Any], latency_ms: float) -> LLMResult:
        choices = data.get("choices")
        if not isinstance(choices, list) or not choices:
            raise LLMError("/v1/chat/completions 响应缺少 choices: %r" % (data,))
        choice = choices[0] or {}
        message = choice.get("message") or {}
        content = message.get("content")
        if content is None:
            content = ""
        if not isinstance(content, str):
            raise LLMError("message.content 不是字符串: %r" % (content,))
        usage = data.get("usage")
        timings = data.get("timings")
        prompt_tokens = self._usage_int(usage, "prompt_tokens")
        if prompt_tokens is None:
            prompt_tokens = self._prompt_tokens_from_timings(timings)
        completion_tokens = self._usage_int(usage, "completion_tokens")
        if completion_tokens is None:
            completion_tokens = self._predicted_tokens_from_timings(timings)
        return LLMResult(
            text=content,
            prompt_tokens=prompt_tokens,
            completion_tokens=completion_tokens,
            latency_ms=latency_ms,
            finish_reason=choice.get("finish_reason"),
            first_token_ms=self._first_token_ms(timings),
        )

    def _parse_raw_response(self, data: Dict[str, Any], latency_ms: float) -> LLMResult:
        content = data.get("content")
        if not isinstance(content, str):
            raise LLMError("/completion 响应缺少字符串 content 字段: %r" % (data,))
        usage = data.get("usage")  # 新版 llama-server 才带；缺省走 tokens_evaluated
        timings = data.get("timings")
        prompt_tokens = self._usage_int(usage, "prompt_tokens")
        if prompt_tokens is None:
            tokens_evaluated = data.get("tokens_evaluated")
            if isinstance(tokens_evaluated, int):
                prompt_tokens = tokens_evaluated
            else:
                prompt_tokens = self._prompt_tokens_from_timings(timings)
        completion_tokens = self._usage_int(usage, "completion_tokens")
        if completion_tokens is None:
            completion_tokens = self._predicted_tokens_from_timings(timings)
        finish_reason = _STOP_TYPE_MAP.get(data.get("stop_type"))
        return LLMResult(
            text=content,
            prompt_tokens=prompt_tokens,
            completion_tokens=completion_tokens,
            latency_ms=latency_ms,
            finish_reason=finish_reason,
            first_token_ms=self._first_token_ms(timings),
        )

    # ------------------------------------------------------------------
    # 传输与重试
    # ------------------------------------------------------------------

    def _request_with_retry(self, path: str, payload: Dict[str, Any]) -> Dict[str, Any]:
        """带重试的 POST。可重试：网络错误/超时/5xx/429/响应体非法 JSON。

        重试次数 max_retries（默认 3，即首试失败后至少再试 3 次，共至多 4 次
        请求），指数退避 retry_backoff_s * 2**i。不可重试的 4xx 立即抛
        LLMError。全部失败抛 LLMError，串起最后一次底层异常。
        """
        url = self.base_url + path
        body = json.dumps(payload).encode("utf-8")
        attempts_allowed = 1 + self.max_retries
        last_error: Optional[BaseException] = None
        last_detail = ""
        for attempt in range(attempts_allowed):
            if attempt > 0:
                time.sleep(self.retry_backoff_s * (2 ** (attempt - 1)))
            try:
                req = urllib.request.Request(
                    url,
                    data=body,
                    headers={"Content-Type": "application/json"},
                    method="POST",
                )
                with urllib.request.urlopen(req, timeout=self.timeout_s) as resp:
                    raw = resp.read()
                return json.loads(raw.decode("utf-8"))
            except urllib.error.HTTPError as exc:
                # HTTPError 是 URLError 子类，须先于 URLError 捕获。
                detail = self._read_error_body(exc)
                last_error = exc
                last_detail = "HTTP %s %s" % (exc.code, detail)
                if exc.code >= 500 or exc.code == 429:
                    continue  # 服务器侧/限流故障 -> 重试
                raise LLMError(
                    "%s 调用失败（不可重试）: %s" % (path, last_detail)
                ) from exc
            except (
                urllib.error.URLError,
                OSError,
                json.JSONDecodeError,
                UnicodeDecodeError,
            ) as exc:
                # URLError 覆盖 ConnectionRefused/DNS 等；OSError 覆盖
                # socket.timeout（TimeoutError）；JSONDecodeError/UnicodeDecodeError
                # 覆盖被截断或非 JSON 的 200 响应体。
                last_error = exc
                last_detail = "%s: %s" % (type(exc).__name__, exc)
                continue
        raise LLMError(
            "%s 重试 %d 次后仍失败: %s"
            % (path, self.max_retries, last_detail)
        ) from last_error

    @staticmethod
    def _read_error_body(exc: urllib.error.HTTPError) -> str:
        """尽力读出错误响应体（llama-server 报 {"error":{...}}，见 README
        错误码一节）；读不出就只剩状态码。"""
        try:
            raw = exc.read()
            text = raw.decode("utf-8", errors="replace")
            return text[:300]
        except Exception:  # noqa: BLE001 - 诊断信息尽力而为
            return ""
