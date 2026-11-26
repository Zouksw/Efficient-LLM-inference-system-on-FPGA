#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""End-to-end offline test: run_react CLI + real llm client + real replay env
against a stub llama-server (stdlib http.server in a thread).

What it exercises (the ask's acceptance for the main-loop module):
  * a stub HTTP server speaking the llama.cpp response format documented in
    chipdoctor/deploy/src/llama.cpp/tools/server/README.md —
    POST /v1/chat/completions (choices[0].message.content + usage + timings)
    and POST /completion ({content, timings}) — scripted to emit a two-step
    action sequence (Search[] then Finish[]) for one HotpotQA smoke question;
  * the REAL sibling modules `llm` (LlamaClient against the stub) and `env`
    (WikiEnv in replay mode over a pre-recorded cache);
  * run_react.main() over the real CLI, then asserts the trajectory JSONL,
    episode record (EM=1) and results.md.

Skips (loudly) when env.py / llm.py are not yet delivered — they are built in
parallel; integration MUST re-run this file after all modules exist.
The replay cache fixture is recorded once from live Wikipedia via the real
env module in "auto" mode (host side, proxy aware); if it cannot be recorded
the test skips with instructions.
"""

import json
import os
import shutil
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
PARENT = os.path.dirname(HERE)
REACT_ROOT = os.path.dirname(PARENT)
if PARENT not in sys.path:
    sys.path.insert(0, PARENT)

SMOKE_DATA = os.path.join(REACT_ROOT, "data", "fixtures", "hotpot_smoke.json")
CACHE_FIXTURE_DIR = os.path.join(PARENT, "fixtures", "wiki_cache_smoke")
SEARCH_ENTITY = "Colorado orogeny"   # entity used by the scripted first action

# self-provided smoke question in the official HotpotQA schema (the ask allows
# this when the data module's hotpot_smoke.json is not present yet)
FALLBACK_SMOKE = [{
    "_id": "e2e-smoke-1",
    "question": "What is the elevation range for the area that the eastern "
                "sector of the Colorado orogeny extends into?",
    "answer": "high plains",
    "type": "bridge",
    "supporting_facts": {"title": [], "sent_id": []},
    "context": [["title", ["sentence", "…"]]],
}]

# scripted LLM responses: step 1 search, step 2 finish with the gold answer.
# The finish text is completed per-question in _script_for().
SCRIPT_STEP1 = ("I need to search {entity} and find the answer.\n"
                "Action 1: Search[{entity}]")
SCRIPT_STEP2 = ("I found the relevant passage.\n"
                "Action 2: Finish[{answer}]")


class _StubHandler(BaseHTTPRequestHandler):
    """llama-server lookalike. Response fields follow
    chipdoctor/deploy/src/llama.cpp/tools/server/README.md (chat completions:
    choices[].message.content + usage + timings; /completion: content)."""

    # class-level state shared with the test
    script = []        # list of completion texts, popped per generation call
    requests = []      # every parsed request body

    def log_message(self, fmt, *args):  # silence
        pass

    def _send_json(self, obj, code=200):
        body = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health":
            self._send_json({"status": "ok",
                             "model": "stub-model", "slots": []})
        else:
            self._send_json({"error": {"code": 404, "message": "not found"}}, 404)

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length else b"{}"
        try:
            req = json.loads(raw.decode("utf-8"))
        except ValueError:
            self._send_json({"error": {"code": 400, "message": "bad json"}}, 400)
            return
        _StubHandler.requests.append({"path": self.path, "body": req})
        if not self.script:
            self._send_json({"error": {"code": 500, "message": "script exhausted"}}, 500)
            return
        text = self.script.pop(0)
        # emulate server-side stop-sequence truncation
        stop = req.get("stop") or []
        if isinstance(stop, str):
            stop = [stop]
        for s in stop:
            cut = text.find(s)
            if cut != -1:
                text = text[:cut]
                break
        ptok = 100 + len(_StubHandler.requests)
        ctok = max(1, len(text.split()))
        if self.path.endswith("/v1/chat/completions"):
            self._send_json({
                "choices": [{"finish_reason": "stop", "index": 0,
                             "message": {"content": text, "role": "assistant"}}],
                "created": 1700000000,
                "id": "chatcmpl-stub-%d" % len(_StubHandler.requests),
                "model": req.get("model", "stub-model"),
                "object": "chat.completion",
                "timings": {"prompt_n": ptok, "prompt_ms": 1.0,
                            "predicted_n": ctok, "predicted_ms": 2.0},
                "usage": {"completion_tokens": ctok, "prompt_tokens": ptok,
                          "total_tokens": ptok + ctok},
            })
        elif self.path == "/completion":
            self._send_json({
                "content": text,
                "model": req.get("model", "stub-model"),
                "object": "text_completion",
                "stop_type": "stop",
                "stopping_word": "",
                "timings": {"prompt_n": ptok, "prompt_ms": 1.0,
                            "predicted_n": ctok, "predicted_ms": 2.0},
                "usage": {"completion_tokens": ctok, "prompt_tokens": ptok,
                          "total_tokens": ptok + ctok},
            })
        else:
            self._send_json({"error": {"code": 404, "message": "unknown"}}, 404)


class StubLlamaServer:
    def __init__(self):
        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), _StubHandler)
        self.port = self.httpd.server_address[1]
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()

    @property
    def url(self):
        return "http://127.0.0.1:%d" % self.port

    def close(self):
        self.httpd.shutdown()
        self.httpd.server_close()
        self.thread.join(timeout=5)


def _load_smoke_items():
    """First smoke question from the data module fixture, else self-provided."""
    if os.path.exists(SMOKE_DATA):
        with open(SMOKE_DATA, "r", encoding="utf-8") as f:
            data = json.load(f)
        if isinstance(data, list) and data:
            return data[0], "react/data/fixtures/hotpot_smoke.json"
        if isinstance(data, dict) and data.get("question"):
            return data, "react/data/fixtures/hotpot_smoke.json"
    return dict(FALLBACK_SMOKE[0]), "tests/test_e2e_offline.py 自备例题"


def _ensure_replay_cache(env_module):
    """Record the wiki cache fixture once using the REAL env module in auto
    mode (live Wikipedia, host-side, proxy aware). Returns True if the cache
    is ready for replay."""
    if os.path.isdir(CACHE_FIXTURE_DIR) and os.listdir(CACHE_FIXTURE_DIR):
        return True
    if os.environ.get("REACT_E2E_OFFLINE_ONLY", "") == "1":
        return False
    proxy = os.environ.get("REACT_TEST_PROXY", "http://127.0.0.1:7897")
    os.makedirs(CACHE_FIXTURE_DIR, exist_ok=True)
    try:
        wiki = env_module.WikiEnv(cache_dir=CACHE_FIXTURE_DIR, mode="auto",
                                  proxy=proxy)
        wiki.reset()
        wiki.step("search[%s]" % SEARCH_ENTITY)
        return True
    except Exception:
        shutil.rmtree(CACHE_FIXTURE_DIR, ignore_errors=True)
        return False


class TestEndToEndOffline(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        try:
            import env as env_module   # the real sibling module
            import llm as llm_module
        except ImportError as exc:
            raise unittest.SkipTest(
                "env.py / llm.py 尚未交付（并行构建中）：%s —— 集成阶段必须复跑本测试" % exc)
        cls.env_module = env_module
        cls.llm_module = llm_module
        if not _ensure_replay_cache(env_module):
            raise unittest.SkipTest(
                "replay 缓存夹具 %s 不存在且无法联网录制（设 REACT_TEST_PROXY 指向可用代理后重试）"
                % CACHE_FIXTURE_DIR)
        cls.item, item_src = _load_smoke_items()
        cls.item_src = item_src
        cls.tmp = tempfile.mkdtemp(prefix="react_e2e_")
        # smoke data file for the CLI (list wrapper for schema compatibility)
        cls.data_path = os.path.join(cls.tmp, "smoke_hotpot.json")
        with open(cls.data_path, "w", encoding="utf-8") as f:
            json.dump([cls.item], f, ensure_ascii=False)
        cls.server = StubLlamaServer()
        _StubHandler.script = [
            SCRIPT_STEP1.format(entity=SEARCH_ENTITY),
            SCRIPT_STEP2.format(answer=cls.item["answer"]),
        ]
        _StubHandler.requests = []

    @classmethod
    def tearDownClass(cls):
        if hasattr(cls, "server"):
            cls.server.close()
        if hasattr(cls, "tmp"):
            shutil.rmtree(cls.tmp, ignore_errors=True)

    def test_01_chat_mode_full_cli_run(self):
        import run_react
        out_dir = os.path.join(self.tmp, "out_chat")
        old_cache = os.environ.get("REACT_WIKI_CACHE")
        os.environ["REACT_WIKI_CACHE"] = CACHE_FIXTURE_DIR
        try:
            rc = run_react.main([
                "--task", "hotpotqa",
                "--data", self.data_path,
                "--limit", "1",
                "--server", self.server.url,
                "--model-family", "qwen3",
                "--prompt-mode", "chat",
                "--cache-mode", "replay",
                "--out", out_dir,
            ])
        finally:
            if old_cache is None:
                os.environ.pop("REACT_WIKI_CACHE", None)
            else:
                os.environ["REACT_WIKI_CACHE"] = old_cache
        self.assertEqual(rc, 0)

        posts = [r for r in _StubHandler.requests
                 if r["path"].endswith("/v1/chat/completions")]
        self.assertEqual(len(posts), 2, "expected exactly 2 LLM calls")
        # official protocol params reached the server
        self.assertEqual(posts[0]["body"]["stop"], ["\nObservation 1:"])
        self.assertEqual(posts[0]["body"]["temperature"], 0.0)
        self.assertEqual(posts[0]["body"]["max_tokens"], 100)
        self.assertEqual(posts[1]["body"]["stop"], ["\nObservation 2:"])

        with open(os.path.join(out_dir, "episodes.jsonl"), encoding="utf-8") as f:
            eps = [json.loads(l) for l in f if l.strip()]
        self.assertEqual(len(eps), 1)
        ep = eps[0]
        self.assertEqual(ep["n_calls"], 2)
        self.assertEqual(ep["n_badcalls"], 0)
        self.assertEqual(ep["steps"], 2)
        self.assertFalse(ep["forced_finish"])
        # scripted finish returns the gold answer -> EM=1, F1=1
        self.assertTrue(ep["em"], "EM should be 1 (scripted gold finish)")
        self.assertEqual(ep["f1"], 1.0)
        self.assertEqual(run_react.normalize_answer(ep["pred_answer"]),
                         run_react.normalize_answer(self.item["answer"]))

        with open(os.path.join(out_dir, "trajectories.jsonl"), encoding="utf-8") as f:
            steps = [json.loads(l) for l in f if l.strip()]
        self.assertEqual(len(steps), 2)
        self.assertEqual(steps[0]["action_sent"], "search[%s]" % SEARCH_ENTITY)
        self.assertEqual(steps[0]["action_kind"], "search")
        self.assertEqual(steps[1]["action_kind"], "finish")
        self.assertEqual(steps[1]["obs"], "Episode finished, reward = 1\n")
        # per-step records carry the full prompt + raw reply + token/latency stats
        for s in steps:
            self.assertIn("Thought 1:", steps[0]["llm_calls"][0]["prompt"])
            self.assertIsNotNone(s["llm_calls"][0]["raw_text"])
            self.assertIsNotNone(s["llm_calls"][0]["latency_ms"])
        # the full official few-shot prompt is in the first call
        base = run_react.build_base_prompt("hotpotqa")
        self.assertTrue(steps[0]["llm_calls"][0]["prompt"].startswith(base))

        self.assertTrue(os.path.exists(os.path.join(out_dir, "results.md")))
        with open(os.path.join(out_dir, "results.md"), encoding="utf-8") as f:
            md = f.read()
        self.assertIn("| 0 | 1 |", md)

    def test_02_raw_mode_completion_endpoint(self):
        import run_react
        out_dir = os.path.join(self.tmp, "out_raw")
        _StubHandler.script = [
            SCRIPT_STEP1.format(entity=SEARCH_ENTITY),
            SCRIPT_STEP2.format(answer=self.item["answer"]),
        ]
        old_cache = os.environ.get("REACT_WIKI_CACHE")
        os.environ["REACT_WIKI_CACHE"] = CACHE_FIXTURE_DIR
        try:
            rc = run_react.main([
                "--task", "hotpotqa",
                "--data", self.data_path,
                "--limit", "1",
                "--server", self.server.url,
                "--model-family", "llama3",
                "--prompt-mode", "raw",
                "--cache-mode", "replay",
                "--out", out_dir,
            ])
        finally:
            if old_cache is None:
                os.environ.pop("REACT_WIKI_CACHE", None)
            else:
                os.environ["REACT_WIKI_CACHE"] = old_cache
        self.assertEqual(rc, 0)
        posts = [r for r in _StubHandler.requests if r["path"] == "/completion"]
        self.assertEqual(len(posts), 2, "raw mode must hit /completion")
        with open(os.path.join(out_dir, "episodes.jsonl"), encoding="utf-8") as f:
            eps = [json.loads(l) for l in f if l.strip()]
        self.assertTrue(eps[0]["em"])

    def test_03_resume_skips_done_episode(self):
        import run_react
        out_dir = os.path.join(self.tmp, "out_chat")
        _StubHandler.requests = []
        _StubHandler.script = []  # no responses left: any new call would fail
        old_cache = os.environ.get("REACT_WIKI_CACHE")
        os.environ["REACT_WIKI_CACHE"] = CACHE_FIXTURE_DIR
        try:
            rc = run_react.main([
                "--task", "hotpotqa",
                "--data", self.data_path,
                "--limit", "1",
                "--server", self.server.url,
                "--cache-mode", "replay",
                "--out", out_dir,
                "--resume",
            ])
        finally:
            if old_cache is None:
                os.environ.pop("REACT_WIKI_CACHE", None)
            else:
                os.environ["REACT_WIKI_CACHE"] = old_cache
        self.assertEqual(rc, 0)
        self.assertEqual(_StubHandler.requests, [], "resume must not call the LLM again")
        with open(os.path.join(out_dir, "episodes.jsonl"), encoding="utf-8") as f:
            eps = [json.loads(l) for l in f if l.strip()]
        self.assertEqual(len(eps), 1)
        self.assertTrue(eps[0]["em"])


if __name__ == "__main__":
    unittest.main()
