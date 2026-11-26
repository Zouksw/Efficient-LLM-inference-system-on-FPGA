"""react/zcu102/llm.py 的离线单元测试（仅标准库）。

用 threading + http.server 起桩服务器，桩按 llama.cpp 文档
（chipdoctor/deploy/src/llama.cpp/tools/server/README.md）的真实响应格式回 JSON：
- /v1/chat/completions 响应含 choices[].message.content、finish_reason、
  usage.{prompt_tokens,completion_tokens}、timings（README.md:1490-1559）；
- /completion 响应含 content、stop_type、tokens_evaluated、timings
  （README.md:492-612、674-682）；
- /health：200 {"status":"ok"} / 503 模型加载中（README.md:479-487）。

运行：react/zcu102 目录下
    python -m unittest discover -s tests -t . -v
"""

import json
import socket
import sys
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from llm import DEFAULT_STOP, LLMError, LLMResult, LlamaClient  # noqa: E402

# ---------------------------------------------------------------------------
# 桩服务器
# ---------------------------------------------------------------------------


def start_stub(responder):
    """起一个后台桩服务器。

    responder(method, path, body) -> (status, payload)
      payload 为 dict 时按 JSON 返回，为 bytes 时原样返回。
    返回 (base_url, requests, server)；requests 记录每个请求的 method/path/body。
    调用方应 addCleanup(server.shutdown) 与 addCleanup(server.server_close)。
    """
    requests = []

    class Handler(BaseHTTPRequestHandler):
        def _handle(self):
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(length) if length else b""
            try:
                body = json.loads(raw.decode("utf-8")) if raw else None
            except json.JSONDecodeError:
                body = raw.decode("utf-8", "replace")
            requests.append(
                {"method": self.command, "path": self.path, "body": body}
            )
            status, payload = responder(self.command, self.path, body)
            data = (
                payload
                if isinstance(payload, bytes)
                else json.dumps(payload).encode("utf-8")
            )
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        do_GET = _handle
        do_POST = _handle

        def log_message(self, *args):  # 静音默认请求日志
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    server.daemon_threads = True
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return "http://127.0.0.1:%d" % server.server_address[1], requests, server


def scripted(responses):
    """按序弹出 (status, payload)；耗尽后重复最后一个。"""
    state = {"i": 0}

    def responder(method, path, body):
        idx = min(state["i"], len(responses) - 1)
        state["i"] += 1
        return responses[idx]

    return responder


class StubServerTestCase(unittest.TestCase):
    """所有用桩服务器的测试的基类：自动注册清理。"""

    def make_server(self, responder):
        base, requests, server = start_stub(responder)
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return base, requests


# ---------------------------------------------------------------------------
# 桩响应夹具：逐字段对照 llama.cpp server 文档的真实格式
# ---------------------------------------------------------------------------

CHAT_OK = {
    "choices": [
        {
            "finish_reason": "stop",
            "index": 0,
            "message": {
                "content": "Thought 1: I need to find who wrote both.\nAction 1: search[Ding Junhui]",
                "role": "assistant",
            },
        }
    ],
    "created": 1757141666,
    "id": "chatcmpl-ecQULm0WqPrftUqjPZO1CFYeDjGZNbDu",
    "model": "Qwen3-0.6B-Q4_K_M",
    "object": "chat.completion",
    "timings": {
        "cache_n": 236,
        "prompt_n": 1,
        "prompt_ms": 30.958,
        "predicted_n": 35,
        "predicted_ms": 661.064,
    },
    "usage": {"completion_tokens": 48, "prompt_tokens": 44, "total_tokens": 92},
}

CHAT_NO_USAGE = {
    "choices": [
        {
            "finish_reason": "length",
            "index": 0,
            "message": {"content": "partial", "role": "assistant"},
        }
    ],
    "model": "Qwen3-0.6B-Q4_K_M",
    "object": "chat.completion",
}

RAW_OK = {
    "content": "Thought 1: It is the capital of France.",
    "model": "Qwen3-0.6B-Q4_K_M",
    "stop_type": "eos",
    "stopping_word": "",
    "timings": {
        "cache_n": 20,
        "prompt_n": 103,
        "prompt_ms": 31.0,
        "predicted_n": 12,
        "predicted_ms": 220.5,
    },
    "tokens_cached": 20,
    "tokens_evaluated": 123,
}

ERR_503 = {"error": {"code": 503, "message": "Loading model", "type": "unavailable_error"}}
ERR_400 = {"error": {"code": 400, "message": "invalid request", "type": "invalid_request_error"}}


class LlamaClientChatModeTest(StubServerTestCase):
    def test_chat_mode_request_fields_and_response_parsing(self):
        base, requests = self.make_server(scripted([(200, CHAT_OK)]))
        client = LlamaClient(
            base_url=base, no_think=True, prompt_mode="chat", retry_backoff_s=0.01
        )
        prompt = "Solve a question answering task with interleaving Thought."
        result = client.complete(
            prompt, stop=["\nObservation 1:"], max_tokens=100,
            temperature=0.0, seed=42,
        )

        self.assertEqual(len(requests), 1)
        req = requests[0]
        self.assertEqual(req["method"], "POST")
        self.assertEqual(req["path"], "/v1/chat/completions")
        body = req["body"]
        # no_think=True：思考关闭走模板级 kwarg，用户消息保持逐字节官方口径
        # （不拼 " /no_think" 字面量——那会污染续写点，PORT_NOTES §8）
        self.assertEqual(body["messages"], [{"role": "user", "content": prompt}])
        self.assertEqual(
            body["chat_template_kwargs"], {"enable_thinking": False}
        )
        # 官方协议常量逐项透传
        self.assertEqual(body["stop"], ["\nObservation 1:"])
        self.assertEqual(body["max_tokens"], 100)
        self.assertEqual(body["temperature"], 0.0)
        self.assertEqual(body["seed"], 42)
        self.assertEqual(body["top_p"], 1.0)
        self.assertEqual(body["frequency_penalty"], 0.0)
        self.assertEqual(body["presence_penalty"], 0.0)
        self.assertIs(body["stream"], False)

        self.assertIsInstance(result, LLMResult)
        self.assertEqual(result.text, CHAT_OK["choices"][0]["message"]["content"])
        self.assertEqual(result.prompt_tokens, 44)
        self.assertEqual(result.completion_tokens, 48)
        self.assertEqual(result.finish_reason, "stop")
        self.assertEqual(result.first_token_ms, 30.958)
        self.assertGreaterEqual(result.latency_ms, 0.0)

    def test_chat_mode_no_think_flag_off_sends_raw_prompt(self):
        base, requests = self.make_server(scripted([(200, CHAT_OK)]))
        client = LlamaClient(base_url=base, no_think=False, prompt_mode="chat")
        prompt = "Question 1: who?"
        client.complete(prompt, stop=["\n"])
        self.assertEqual(
            requests[0]["body"]["messages"],
            [{"role": "user", "content": prompt}],
        )
        # no_think=False：不得携带 chat_template_kwargs（保留模型默认思考行为）
        self.assertNotIn("chat_template_kwargs", requests[0]["body"])

    def test_chat_mode_usage_and_timings_missing_tolerated(self):
        base, _ = self.make_server(scripted([(200, CHAT_NO_USAGE)]))
        client = LlamaClient(base_url=base, prompt_mode="chat")
        result = client.complete("q", stop=["\n"])
        self.assertEqual(result.text, "partial")
        self.assertIsNone(result.prompt_tokens)
        self.assertIsNone(result.completion_tokens)
        self.assertIsNone(result.first_token_ms)
        self.assertEqual(result.finish_reason, "length")

    def test_chat_mode_stop_defaults_to_official_newline(self):
        base, requests = self.make_server(scripted([(200, CHAT_OK)]))
        client = LlamaClient(base_url=base, prompt_mode="chat")
        client.complete("q")  # 不传 stop -> 官方默认 ["\n"]
        self.assertEqual(requests[0]["body"]["stop"], DEFAULT_STOP)
        self.assertEqual(requests[0]["body"]["stop"], ["\n"])


class LlamaClientRawModeTest(StubServerTestCase):
    def test_raw_mode_request_fields_and_response_parsing(self):
        base, requests = self.make_server(scripted([(200, RAW_OK)]))
        client = LlamaClient(base_url=base, prompt_mode="raw", retry_backoff_s=0.01)
        prompt = "Solve a question answering task.\nQuestion 1: ... Thought 1:"
        result = client.complete(
            prompt, stop=["\n"], max_tokens=100, temperature=0.0
        )

        self.assertEqual(len(requests), 1)
        req = requests[0]
        self.assertEqual(req["method"], "POST")
        self.assertEqual(req["path"], "/completion")
        body = req["body"]
        self.assertEqual(body["prompt"], prompt)  # 原文直发，无任何包装
        self.assertEqual(body["n_predict"], 100)  # /completion 的生成上限字段
        self.assertEqual(body["temperature"], 0.0)
        self.assertEqual(body["stop"], ["\n"])
        self.assertNotIn("seed", body)  # seed=None 不发送
        self.assertEqual(body["top_p"], 1.0)
        self.assertIs(body["stream"], False)

        self.assertEqual(result.text, RAW_OK["content"])
        # 无 usage 字段时：tokens_evaluated / timings.predicted_n 兜底
        self.assertEqual(result.prompt_tokens, 123)
        self.assertEqual(result.completion_tokens, 12)
        self.assertEqual(result.finish_reason, "stop")  # stop_type=eos -> stop
        self.assertEqual(result.first_token_ms, 31.0)

    def test_raw_mode_stop_type_mapping(self):
        for stop_type, expected in [
            ("limit", "length"),
            ("word", "stop"),
            ("none", None),
        ]:
            with self.subTest(stop_type=stop_type):
                payload = dict(RAW_OK, stop_type=stop_type)
                base, _ = self.make_server(scripted([(200, payload)]))
                client = LlamaClient(base_url=base, prompt_mode="raw")
                result = client.complete("q", stop=["\n"])
                self.assertEqual(result.finish_reason, expected)

    def test_raw_mode_no_think_does_not_touch_prompt(self):
        # 2026-11-12 行为反转：raw 模式不再拼接 " /no_think"——裸 raw 补全实测
        # 不触发思考前缀，字面拼接反而污染官方协议续写点（PORT_NOTES §8）
        base, requests = self.make_server(scripted([(200, RAW_OK)]))
        client = LlamaClient(base_url=base, prompt_mode="raw", no_think=True)
        client.complete("Thought 1:", stop=["\n"])
        self.assertEqual(requests[0]["body"]["prompt"], "Thought 1:")


class LlamaClientRetryTest(StubServerTestCase):
    def test_5xx_then_success_retries(self):
        base, requests = self.make_server(
            scripted([(503, ERR_503), (500, ERR_503), (200, CHAT_OK)])
        )
        client = LlamaClient(base_url=base, prompt_mode="chat", retry_backoff_s=0.01)
        result = client.complete("q", stop=["\n"])
        self.assertEqual(len(requests), 3)  # 2 次失败 + 第 3 次成功
        self.assertEqual(result.text, CHAT_OK["choices"][0]["message"]["content"])

    def test_retry_exhausted_raises_llm_error(self):
        base, requests = self.make_server(scripted([(503, ERR_503)]))
        client = LlamaClient(base_url=base, prompt_mode="chat", retry_backoff_s=0.01)
        with self.assertRaises(LLMError) as ctx:
            client.complete("q", stop=["\n"])
        # 首试 + 3 次重试 = 4 次请求（契约：至少重试 3 次）
        self.assertEqual(len(requests), 4)
        self.assertIn("重试 3 次后仍失败", str(ctx.exception))
        self.assertIn("503", str(ctx.exception))

    def test_connection_error_retries_then_llm_error(self):
        # 绑定后立即释放一个端口，保证无人监听（连接被拒 = 网络错误）
        sock = socket.socket()
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        sock.close()
        client = LlamaClient(
            base_url="http://127.0.0.1:%d" % port,
            prompt_mode="chat",
            retry_backoff_s=0.001,
        )
        with self.assertRaises(LLMError):
            client.complete("q", stop=["\n"])

    def test_4xx_not_retried(self):
        base, requests = self.make_server(scripted([(400, ERR_400)]))
        client = LlamaClient(base_url=base, prompt_mode="chat", retry_backoff_s=0.01)
        with self.assertRaises(LLMError):
            client.complete("q", stop=["\n"])
        self.assertEqual(len(requests), 1)  # 客户端请求错误：立即失败不重试


class LlamaClientHealthTest(StubServerTestCase):
    def test_health_ok(self):
        base, _ = self.make_server(
            lambda m, p, b: (200, {"status": "ok"})
            if p == "/health"
            else (404, {})
        )
        client = LlamaClient(base_url=base)
        self.assertIs(client.health(), True)

    def test_health_model_loading_returns_false(self):
        base, _ = self.make_server(scripted([(503, ERR_503)]))
        client = LlamaClient(base_url=base)
        self.assertIs(client.health(), False)

    def test_health_connection_refused_returns_false(self):
        sock = socket.socket()
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        sock.close()
        client = LlamaClient(base_url="http://127.0.0.1:%d" % port)
        self.assertIs(client.health(), False)


class LlamaClientContractTest(unittest.TestCase):
    def test_invalid_prompt_mode_rejected(self):
        with self.assertRaises(ValueError):
            LlamaClient(prompt_mode="bogus")

    def test_max_retries_floor_enforced(self):
        with self.assertRaises(ValueError):
            LlamaClient(max_retries=2)

    def test_result_dataclass_contract_fields(self):
        result = LLMResult(text="x")
        self.assertEqual(
            list(result.__dataclass_fields__)[:5],
            ["text", "prompt_tokens", "completion_tokens", "latency_ms", "finish_reason"],
        )
        self.assertIsNone(result.prompt_tokens)
        self.assertIsNone(result.completion_tokens)
        self.assertIsNone(result.finish_reason)


if __name__ == "__main__":
    unittest.main()
