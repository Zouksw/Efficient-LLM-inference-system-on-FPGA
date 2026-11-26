#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Protocol fidelity tests for run_react.py against the OFFICIAL sources.

Every assertion here is grounded in either
  * react/data/official-repo/react_wrappers.py (read verbatim), or
  * fixtures/official_notebook_code_cells.json — code cells extracted from
    ysymyth/ReAct master hotpotqa.ipynb / FEVER.ipynb fetched via
    api.github.com (Accept: application/vnd.github.raw) on 2026-10-24.

These tests use only the stdlib and small in-test fakes for env/client that
implement the shared module contract; they do NOT need env.py / llm.py.
"""

import hashlib
import json
import os
import sys
import tempfile
import types
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
PARENT = os.path.dirname(HERE)          # react/zcu102
REACT_ROOT = os.path.dirname(PARENT)    # react/
if PARENT not in sys.path:
    sys.path.insert(0, PARENT)

import run_react  # noqa: E402

OFFICIAL_DIR = os.path.join(REACT_ROOT, "data", "official-repo")
NB_CELLS_PATH = os.path.join(PARENT, "fixtures", "official_notebook_code_cells.json")

# sha256 of the official prompt files as archived in react/data/official-repo/
# (computed there on 2026-10-24 with: sha256sum react_prompts_naive.json react_fever.json)
OFFICIAL_PROMPT_SHA256 = {
    "prompts_naive.json": "f35e8c17bbd620b90857712484c51005f5440641a37cff0b042b82ac7f3d71b5",
    "fever.json": "bfd7793d8766e020a817c8a56b2228f230298fb161f9fa87fa543b4b38d46c03",
}


def nb_source(task):
    with open(NB_CELLS_PATH, "r", encoding="utf-8") as f:
        cells = json.load(f)
    return "\n".join(cells[task]["source"])


# ---------------------------------------------------------------------------
# Fakes implementing the shared contract (env.WikiEnv / llm.LlamaClient)
# ---------------------------------------------------------------------------


class FakeClient:
    """Scripted llm client; records every call for protocol assertions."""

    def __init__(self, script):
        self.script = list(script)
        self.calls = []

    def complete(self, prompt, *, stop, max_tokens=100, temperature=0.0, seed=None):
        self.calls.append({"prompt": prompt, "stop": list(stop),
                           "max_tokens": max_tokens, "temperature": temperature})
        item = self.script.pop(0) if self.script else ""
        text = item if isinstance(item, str) else item["text"]
        # emulate server-side stop-sequence truncation (llama-server behaviour)
        for s in stop:
            cut = text.find(s)
            if cut != -1:
                text = text[:cut]
                break
        return types.SimpleNamespace(text=text, prompt_tokens=17,
                                     completion_tokens=5, latency_ms=1.5,
                                     finish_reason="stop")

    def health(self):
        return True


class FakeEnv:
    """Minimal stand-in mirroring official wikienv.py step semantics."""

    def __init__(self, pages=None, similar=None):
        self.pages = pages or {}
        self.similar = similar or {}
        self._reset_state()

    def _reset_state(self):
        self.steps = 0
        self.answer = None
        self.obs = ("Interact with Wikipedia using search[], lookup[], and "
                    "finish[].\n")

    def reset(self):
        self._reset_state()
        return self.obs

    def step(self, action):
        done = False
        action = action.strip()
        if self.answer is not None:
            return self.obs, 0, True, {"steps": self.steps, "answer": self.answer}
        if action.startswith("search[") and action.endswith("]"):
            entity = action[len("search["):-1]
            if entity in self.pages:
                self.obs = self.pages[entity]
            else:
                titles = self.similar.get(entity, ["Some Other Thing"])
                self.obs = "Could not find %s. Similar: %s." % (entity, titles[:5])
        elif action.startswith("lookup[") and action.endswith("]"):
            self.obs = "No more results.\n"
        elif action.startswith("finish[") and action.endswith("]"):
            self.answer = action[len("finish["):-1]
            done = True
            self.obs = "Episode finished, reward = 0\n"
        elif action.startswith("think[") and action.endswith("]"):
            self.obs = "Nice thought."
        else:
            self.obs = "Invalid action: {}".format(action)
        self.steps += 1
        return self.obs, 0, done, {"steps": self.steps, "answer": self.answer}


# ---------------------------------------------------------------------------
# Prompt files & notebook-verbatim constants
# ---------------------------------------------------------------------------


class TestPromptFidelity(unittest.TestCase):

    def test_prompt_copies_are_byte_identical_to_official(self):
        for fname, sha in OFFICIAL_PROMPT_SHA256.items():
            path = os.path.join(PARENT, "prompts", fname)
            with open(path, "rb") as f:
                got = hashlib.sha256(f.read()).hexdigest()
            self.assertEqual(got, sha, "%s sha256 mismatch" % fname)
            # when the official archive is present, compare bytes directly too
            official_name = "react_fever.json" if fname == "fever.json" else "react_" + fname
            official = os.path.join(OFFICIAL_DIR, official_name)
            if os.path.exists(official):
                with open(path, "rb") as a, open(official, "rb") as b:
                    self.assertEqual(a.read(), b.read())

    def test_instruction_verbatim_from_official_notebook(self):
        src = nb_source("hotpotqa")
        start = src.index('instruction = """') + len('instruction = """')
        end = src.index('"""', start)
        official_instruction = src[start:end]
        self.assertEqual(run_react.HOTPOTQA_INSTRUCTION, official_instruction)
        # the trailing space after "three types: " is part of the official text
        self.assertIn("and Action can be three types: \n", official_instruction)

    def test_protocol_constants_match_official_notebook(self):
        hotpot = nb_source("hotpotqa")
        fever = nb_source("fever")
        for src in (hotpot, fever):
            self.assertIn("temperature=0", src)
            self.assertIn("max_tokens=100", src)
            self.assertIn("for i in range(1, 8):", src)          # 7-step cap, BOTH tasks
            self.assertIn('stop=[f"\\nObservation {i}:"]', src)  # main call stop
            self.assertIn('stop=[f"\\n"]).strip()', src)         # badcall retry stop
            self.assertIn("action[0].lower() + action[1:]", src)
            self.assertIn("obs.replace('\\\\n', '')", src)
            self.assertIn('step(env, "finish[]")', src)          # over-cap fallback
        # prompt selection
        self.assertIn("prompt_dict['webthink_simple6']", hotpot)
        self.assertIn("prompt_file = 'prompts_naive.json'", hotpot)
        self.assertIn("prompt_dict['webthink_simple3']", fever)
        self.assertIn("prompt_file = 'fever.json'", fever)
        # NO prompt rotation anywhere in the official hotpotqa/fever sources
        for src in (hotpot, fever):
            self.assertNotIn("idx % len(prompt)", src)
            self.assertNotIn("prompt[idx % len", src)

    def test_base_prompt_assembly(self):
        hp = run_react.build_base_prompt("hotpotqa")
        with open(os.path.join(PARENT, "prompts", "prompts_naive.json"), encoding="utf-8") as f:
            examples = json.load(f)["webthink_simple6"]
        self.assertEqual(hp, run_react.HOTPOTQA_INSTRUCTION + examples)
        self.assertTrue(hp.endswith("Here are some examples.\n" + examples))

        fv = run_react.build_base_prompt("fever")
        with open(os.path.join(PARENT, "prompts", "fever.json"), encoding="utf-8") as f:
            fever_examples = json.load(f)["webthink_simple3"]
        self.assertEqual(fv, fever_examples)  # no instruction prefix for FEVER

    def test_step_cap_is_seven_for_both_tasks(self):
        self.assertEqual(run_react.MAX_STEPS, 7)
        self.assertEqual(run_react.MAX_TOKENS, 100)
        self.assertEqual(run_react.TEMPERATURE, 0.0)
        self.assertEqual(run_react.ENV_STEP_ATTEMPTS, 10)


# ---------------------------------------------------------------------------
# Evaluation functions (wrappers.py verbatim)
# ---------------------------------------------------------------------------


class TestMetrics(unittest.TestCase):

    def test_normalize_answer_official_cases(self):
        # cases from the official SQuAD-style normalize semantics
        self.assertEqual(run_react.normalize_answer("The Beatles"), "beatles")
        self.assertEqual(run_react.normalize_answer("a  high  range "),
                         "high range")
        self.assertEqual(run_react.normalize_answer("1,800 to 7,000 ft"),
                         "1800 to 7000 ft")
        self.assertEqual(run_react.normalize_answer("High Plains!"),
                         "high plains")
        self.assertEqual(run_react.normalize_answer(""), "")

    def test_f1_score_official_behavior(self):
        self.assertEqual(run_react.f1_score("yes", "no"), (0, 0, 0))
        self.assertEqual(run_react.f1_score("yes", "yes")[0], 1.0)
        z = run_react.f1_score("Denver, Colorado", "Adelaide")
        self.assertEqual(z, (0, 0, 0))
        # "and" is NOT an article: pred tokens = [tom, and, jerry] (3),
        # gt = [tom] (1), num_same=1 -> p=1/3, r=1 -> f1=0.5
        f1, p, r = run_react.f1_score("Tom and Jerry", "Tom")
        self.assertAlmostEqual(f1, 0.5)
        self.assertAlmostEqual(p, 1.0 / 3.0)
        self.assertAlmostEqual(r, 1.0)
        # 2-token vs 1-token: p=1/2, r=1 -> f1=2/3
        f1, _, _ = run_react.f1_score("Tom Jerry", "Tom")
        self.assertAlmostEqual(f1, 2.0 / 3.0)

    def test_compute_metrics_hotpot(self):
        m = run_react.compute_metrics("hotpotqa", "High Plains", "the high plains")
        self.assertEqual(m["em"], True)
        self.assertEqual(m["reward"], 1)
        self.assertEqual(m["f1"], 1.0)
        m = run_react.compute_metrics("hotpotqa", "yes", "no")
        self.assertEqual(m["f1"], 0)
        m = run_react.compute_metrics("hotpotqa", "anything", None)
        self.assertEqual(m, {"reward": 0, "em": 0, "f1": 0})

    def test_compute_metrics_fever(self):
        m = run_react.compute_metrics("fever", "SUPPORTS", "supports")
        self.assertEqual(m["em"], True)
        self.assertEqual(m["f1"], True)  # official FeverWrapper: f1 == reward
        m = run_react.compute_metrics("fever", "REFUTES", "SUPPORTS")
        self.assertEqual(m["reward"], 0)
        m = run_react.compute_metrics("fever", "NOT ENOUGH INFO", "")
        self.assertEqual(m["em"], False)


# ---------------------------------------------------------------------------
# Episode loop (webthink) with fakes
# ---------------------------------------------------------------------------


def hotpot_item():
    return {"question": "What is the highest peak of TestEntity Mountain?",
            "answer": "Test Summit", "raw": {"_id": "smoke-1"}}


TWO_STEP_SCRIPT = [
    "I need to search TestEntity Mountain and find the highest peak.\nAction 1: Search[TestEntity Mountain]",
    "The passage states the highest peak.\nAction 2: Finish[Test Summit]",
]


class TestRunEpisode(unittest.TestCase):

    def test_two_step_finish_em_one(self):
        client = FakeClient(TWO_STEP_SCRIPT)
        env = FakeEnv(pages={"TestEntity Mountain":
                             "TestEntity Mountain is a hill.\\nIts highest peak is Test Summit at 1,234 m."})
        base = run_react.build_base_prompt("hotpotqa")
        logs = []
        ep, steps = run_react.run_episode(client, env, "hotpotqa", hotpot_item(),
                                          base, 0, log=lambda *a: logs.append(a))
        self.assertEqual(ep["em"], True)
        self.assertEqual(ep["f1"], 1.0)
        self.assertEqual(ep["pred_answer"], "Test Summit")
        self.assertEqual(ep["n_calls"], 2)
        self.assertEqual(ep["n_badcalls"], 0)
        self.assertEqual(ep["steps"], 2)
        self.assertFalse(ep["forced_finish"])
        self.assertEqual(len(steps), 2)
        # first call: prompt = base + question + "\n" + "Thought 1:" (notebook)
        self.assertEqual(client.calls[0]["prompt"],
                         base + "Question: What is the highest peak of TestEntity Mountain?\nThought 1:")
        self.assertEqual(client.calls[0]["stop"], ["\nObservation 1:"])
        self.assertEqual(client.calls[0]["max_tokens"], 100)
        self.assertEqual(client.calls[0]["temperature"], 0.0)
        # action first char lower-cased before env.step
        self.assertEqual(steps[0]["action"], "Search[TestEntity Mountain]")
        self.assertEqual(steps[0]["action_sent"], "search[TestEntity Mountain]")
        # literal backslash-n is stripped from obs (notebook obs.replace('\\n',''))
        self.assertNotIn("\\n", steps[0]["obs"])
        self.assertIn("Test Summit at 1,234 m", steps[0]["obs"])
        # finish step obs uses the wrapper reward format
        self.assertEqual(steps[1]["obs"], "Episode finished, reward = 1\n")
        # final traj contains the notebook step_str format
        self.assertIn("Thought 1: I need to search TestEntity Mountain and find the highest peak.\n"
                      "Action 1: Search[TestEntity Mountain]\n", ep["traj"])
        self.assertIn("Action 2: Finish[Test Summit]\nObservation 2: Episode finished, reward = 1\n",
                      ep["traj"])

    def test_badcall_retry_path(self):
        # main call unparseable (no "\nAction 1: " separator) -> retry with stop ["\n"]
        client = FakeClient([
            {"text": "I will look this up directly."},                 # unparseable
            {"text": "Search[TestEntity Mountain]\nextra junk\n"},     # retry (stop=\n truncates)
            "All set.\nAction 2: Finish[Test Summit]",                  # step 2 finishes
        ])
        env = FakeEnv(pages={"TestEntity Mountain": "TestEntity Mountain is a hill."})
        base = run_react.build_base_prompt("hotpotqa")
        ep, steps = run_react.run_episode(client, env, "hotpotqa", hotpot_item(), base, 0)
        self.assertEqual(ep["n_badcalls"], 1)
        self.assertEqual(ep["n_calls"], 3)
        self.assertEqual(ep["em"], True)
        self.assertEqual(steps[0]["badcall"], True)
        self.assertEqual(client.calls[1]["stop"], ["\n"])
        self.assertEqual(client.calls[1]["prompt"].endswith("Thought 1: I will look this up directly.\nAction 1:"), True)
        self.assertEqual(steps[0]["action"], "Search[TestEntity Mountain]")  # .strip()ed

    def test_step_cap_and_forced_finish(self):
        client = FakeClient([
            "Thinking %d.\nAction %d: Think[still thinking]" % (i, i) for i in range(1, 8)
        ])
        env = FakeEnv()
        base = run_react.build_base_prompt("fever")
        item = {"question": "TestEntity Mountain is the highest hill.",
                "answer": "SUPPORTS", "raw": {}}
        ep, steps = run_react.run_episode(client, env, "fever", item, base, 0)
        self.assertEqual(len(steps), 7)              # 7 loop steps
        self.assertEqual(ep["n_calls"], 7)           # one call per step, no badcalls
        self.assertTrue(ep["forced_finish"])         # notebook fallback finish[]
        self.assertEqual(ep["pred_answer"], "")      # empty answer
        self.assertEqual(ep["em"], False)
        self.assertEqual(ep["reward"], 0)
        self.assertEqual(ep["steps"], 8)             # 7 think steps + forced finish[]
        # fever prompt starts with Claim: prefix and the raw webthink_simple3
        self.assertTrue(client.calls[0]["prompt"].startswith(
            run_react.build_base_prompt("fever") + "Claim: TestEntity Mountain is the highest hill.\nThought 1:"))

    def test_empty_action_records_error_not_crash(self):
        client = FakeClient([{"text": ""}])   # unparseable + empty retry -> action ""
        env = FakeEnv()
        base = run_react.build_base_prompt("hotpotqa")
        ep, steps = run_react.run_episode(client, env, "hotpotqa", hotpot_item(), base, 0)
        self.assertIsNotNone(ep["error"])     # official would IndexError; we record & continue
        self.assertEqual(ep["em"], False)
        self.assertEqual(ep["pred_answer"], None)

    def test_invalid_action_observation_counted(self):
        client = FakeClient([
            "I will try an unsupported action.\nAction 1: Jump[high]",
            "That was invalid; finish empty.\nAction 2: Finish[]",
        ])
        env = FakeEnv()
        base = run_react.build_base_prompt("hotpotqa")
        ep, steps = run_react.run_episode(client, env, "hotpotqa", hotpot_item(), base, 0)
        self.assertEqual(steps[0]["obs"], "Invalid action: jump[high]")
        self.assertEqual(ep["invalid_actions"], 1)
        self.assertEqual(ep["action_kinds"]["invalid"], 1)
        self.assertEqual(ep["pred_answer"], "")
        self.assertEqual(ep["em"], False)

    def test_env_transient_error_retried(self):
        class FlakyEnv(FakeEnv):
            def __init__(self):
                super().__init__(pages={"TestEntity Mountain": "A hill."})
                self.failures_left = 2

            def step(self, action):
                if action.startswith("search") and self.failures_left > 0:
                    self.failures_left -= 1
                    raise OSError("simulated timeout")
                return super().step(action)

        client = FakeClient(TWO_STEP_SCRIPT)
        env = FlakyEnv()
        base = run_react.build_base_prompt("hotpotqa")
        ep, steps = run_react.run_episode(client, env, "hotpotqa", hotpot_item(), base, 0)
        self.assertEqual(ep["em"], True)
        self.assertEqual(env.failures_left, 0)  # both transient failures retried away

    def test_env_deterministic_error_not_retried_to_death(self):
        class BrokenEnv(FakeEnv):
            def step(self, action):
                raise KeyError("replay cache miss: TestEntity Mountain")

        client = FakeClient(TWO_STEP_SCRIPT)
        base = run_react.build_base_prompt("hotpotqa")
        ep, steps = run_react.run_episode(client, env=BrokenEnv(), task="hotpotqa",
                                          item=hotpot_item(), base_prompt=base,
                                          episode_idx=0)
        self.assertIsNotNone(ep["error"])
        self.assertIn("replay cache miss", ep["error"])


# ---------------------------------------------------------------------------
# Data loading, recorder, resume, CLI defaults
# ---------------------------------------------------------------------------


class TestLoadersAndRecorder(unittest.TestCase):

    def test_load_data_hotpot_json_and_fever_jsonl(self):
        with tempfile.TemporaryDirectory() as td:
            hp_path = os.path.join(td, "hot.json")
            with open(hp_path, "w", encoding="utf-8") as f:
                json.dump([{"_id": "x1", "question": "Q1?", "answer": "A1"},
                           {"_id": "x2", "question": "Q2?", "answer": "A2"}], f)
            items = run_react.load_data("hotpotqa", hp_path)
            self.assertEqual([i["question"] for i in items], ["Q1?", "Q2?"])
            self.assertEqual(items[0]["raw"]["_id"], "x1")

            fv_path = os.path.join(td, "fev.jsonl")
            with open(fv_path, "w", encoding="utf-8") as f:
                f.write(json.dumps({"id": 1, "label": "SUPPORTS", "claim": "C1."}) + "\n")
                f.write(json.dumps({"id": 2, "label": "REFUTES", "claim": "C2."}) + "\n")
            items = run_react.load_data("fever", fv_path)
            self.assertEqual([i["question"] for i in items], ["C1.", "C2."])
            self.assertEqual([i["answer"] for i in items], ["SUPPORTS", "REFUTES"])

    def test_load_data_jsonl_content_under_dot_json_name(self):
        """Regression: the FEVER smoke fixture holds official jsonl LINES in a
        .json file (contract fixes the name react/data/fixtures/fever_smoke.json;
        prepare_data.write_json_lines writes it). load_data used to dispatch
        purely by extension -> json.load raised
        JSONDecodeError('Extra data: line 2 column 1') and the board smoke
        command (run_on_board.sh:106) crashed at startup."""
        with tempfile.TemporaryDirectory() as td:
            path = os.path.join(td, "fever_smoke.json")
            with open(path, "w", encoding="utf-8") as f:
                f.write(json.dumps({"id": 1, "label": "SUPPORTS", "claim": "C1."}) + "\n")
                f.write(json.dumps({"id": 2, "label": "REFUTES", "claim": "C2."}) + "\n")
                f.write(json.dumps({"id": 3, "label": "NOT ENOUGH INFO", "claim": "C3."}) + "\n")
            items = run_react.load_data("fever", path)
            self.assertEqual([i["answer"] for i in items],
                             ["SUPPORTS", "REFUTES", "NOT ENOUGH INFO"])
            self.assertEqual(items[0]["raw"]["id"], 1)
            # a pretty-printed multi-line JSON array must still load via
            # json.loads (jsonl fallback must not shadow it)
            pretty = os.path.join(td, "pretty.json")
            with open(pretty, "w", encoding="utf-8") as f:
                json.dump([{"question": "Q?", "answer": "A"}], f, indent=1)
            self.assertEqual(run_react.load_data("hotpotqa", pretty)[0]["answer"], "A")
            # genuinely malformed content still raises the json error
            bad = os.path.join(td, "bad.json")
            with open(bad, "w", encoding="utf-8") as f:
                f.write("[not json at all\n")
            with self.assertRaises(ValueError):
                run_react.load_data("hotpotqa", bad)

    def test_load_data_shipped_fever_smoke_fixture(self):
        """The actual shipped board-smoke data file loads end to end."""
        path = os.path.join(REACT_ROOT, "data", "fixtures", "fever_smoke.json")
        if not os.path.exists(path):
            self.skipTest("react/data/fixtures/fever_smoke.json not built yet")
        items = run_react.load_data("fever", path)
        self.assertEqual(len(items), 3)
        for it in items:
            self.assertIn(it["answer"],
                         ("SUPPORTS", "REFUTES", "NOT ENOUGH INFO"))
            self.assertTrue(it["question"].endswith("."))
        hotpot_path = os.path.join(REACT_ROOT, "data", "fixtures", "hotpot_smoke.json")
        if os.path.exists(hotpot_path):
            hp = run_react.load_data("hotpotqa", hotpot_path)
            self.assertEqual(len(hp), 3)
            self.assertEqual([i["raw"] for i in hp],
                             json.load(open(hotpot_path, encoding="utf-8")))

    def test_run_writes_trajectories_episodes_results(self):
        client = FakeClient(TWO_STEP_SCRIPT)
        env = FakeEnv(pages={"TestEntity Mountain": "TestEntity Mountain is a hill. Its peak is Test Summit."})
        with tempfile.TemporaryDirectory() as td:
            out = os.path.join(td, "run1")
            items = [hotpot_item(), dict(hotpot_item(), question="Second?", answer="Other")]
            rec = run_react.run("hotpotqa", items, client, env, out, resume=False,
                                meta={"data": "x", "limit": 2}, log=lambda *a: None)
            self.assertEqual(len(rec.episodes), 2)
            with open(os.path.join(out, "trajectories.jsonl"), encoding="utf-8") as f:
                traj_lines = [json.loads(l) for l in f if l.strip()]
            # episode 0 writes 2 step lines; episode 1's empty LLM reply errors
            # before its step is recorded (official would crash here)
            self.assertEqual(len(traj_lines), 2)
            for t in traj_lines:
                self.assertIn("llm_calls", t)
                self.assertIn("prompt", t["llm_calls"][0])
                self.assertIn("raw_text", t["llm_calls"][0])
                self.assertIn("action", t)
                self.assertIn("obs", t)
                self.assertIn("latency_ms", t["llm_calls"][0])
            with open(os.path.join(out, "episodes.jsonl"), encoding="utf-8") as f:
                eps = [json.loads(l) for l in f if l.strip()]
            self.assertEqual([e["episode"] for e in eps], [0, 1])
            self.assertEqual(eps[0]["em"], True)
            self.assertEqual(eps[1]["em"], False)
            self.assertIsNotNone(eps[1]["error"])
            md = os.path.join(out, "results.md")
            self.assertTrue(os.path.exists(md))
            with open(md, encoding="utf-8") as f:
                content = f.read()
            self.assertIn("题号", content)
            self.assertIn("EM", content)
            self.assertIn("| 0 | 1 |", content)

    def test_resume_skips_completed_and_prunes_orphans(self):
        with tempfile.TemporaryDirectory() as td:
            out = os.path.join(td, "run2")
            client = FakeClient(TWO_STEP_SCRIPT)
            env = FakeEnv(pages={"TestEntity Mountain": "Its peak is Test Summit."})
            items = [hotpot_item()]
            run_react.run("hotpotqa", items, client, env, out, resume=False,
                          meta={}, log=lambda *a: None)
            # simulate a crashed follow-up: orphan step line for episode 1
            with open(os.path.join(out, "trajectories.jsonl"), "a", encoding="utf-8") as f:
                f.write(json.dumps({"episode": 1, "step": 1, "orphan": True}) + "\n")
            # fresh client would fail if re-asked (empty script)
            client2 = FakeClient([])
            rec = run_react.run("hotpotqa", items, client2, env, out, resume=True,
                                meta={}, log=lambda *a: None)
            self.assertEqual(client2.calls, [])      # episode 0 skipped, no LLM calls
            self.assertEqual(len(rec.episodes), 1)
            with open(os.path.join(out, "trajectories.jsonl"), encoding="utf-8") as f:
                lines = [json.loads(l) for l in f if l.strip()]
            self.assertEqual(len(lines), 2)          # orphan pruned
            self.assertFalse(any(l.get("orphan") for l in lines))

    def test_cli_defaults(self):
        args = run_react.parse_args(["--task", "hotpotqa", "--data", "d.json"])
        self.assertEqual(args.model_family, "qwen3")
        self.assertEqual(args.prompt_mode, "chat")
        self.assertEqual(args.cache_mode, "auto")
        self.assertIsNone(args.no_think)  # resolved in main(): qwen3 -> True
        args = run_react.parse_args(["--task", "fever", "--data", "d.jsonl",
                                     "--model-family", "llama3", "--no-think"])
        self.assertTrue(args.no_think)
        args = run_react.parse_args(["--task", "fever", "--data", "d.jsonl",
                                     "--model-family", "qwen3", "--think"])
        self.assertFalse(args.no_think)


if __name__ == "__main__":
    unittest.main()
