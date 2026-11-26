#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""ReAct main loop for ZCU102 — port of the official ysymyth/ReAct protocol.

Ports the HotpotQA / FEVER notebook protocol (hotpotqa.ipynb and FEVER.ipynb,
fetched from ysymyth/ReAct @ master via api.github.com on 2026-10-24; the code
cells are archived under fixtures/official_notebook_code_cells.json) onto a
board-side llama-server (OpenAI-compatible /v1/chat/completions or raw
/completion).

Protocol constants — every one verified against the official sources
(react/data/official-repo/react_wrappers.py + the two notebooks):

* temperature=0.0, max_tokens=100                    — llm() in both notebooks
* main call stop  = ["\\nObservation {i}:"]           — webthink(), both notebooks
* badcall retry stop = ["\\n"]                        — webthink() except branch
* step loop ``for i in range(1, 8)``  -> at most 7 agent steps, BOTH tasks
  (the shared brief said HotpotQA/FEVER limits differ; the official notebooks
  both use range(1, 8) — verified across all 4 commits of hotpotqa.ipynb —
  so 7 is used for both, matching docs/archive/react-zcu102-reproduction-plan-2026.md
  §7 "本方案从仓库，统一 7 步")
* parse failure -> one retry call that regenerates only the action
  (stop=["\\n"]), counted in n_badcalls and n_calls
* action first character lower-cased before env.step  — action[0].lower()+action[1:]
* obs literal "\\n" (backslash+n, 2 chars) removed     — obs.replace('\\n', '')
* over the step cap without finish -> forced step "finish[]" (empty answer, scored 0)
* NO prompt rotation: the official notebooks use one fixed prompt per task
  (instruction + webthink_simple6 for HotpotQA; webthink_simple3 for FEVER).
  The prompt[idx % len(prompt)] rotation mentioned in the shared brief does
  not exist in any commit of the official HotpotQA/FEVER sources — checked
  init..master — so it is intentionally NOT implemented here.
* EM/F1 use wrappers.py normalize_answer / f1_score copied verbatim below.

Only the Python standard library; Python 3.9+ (board PetaLinux).
`env` and `llm` (same directory) are imported lazily so that the protocol
functions in this module stay importable/testable without them.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import string
import sys
import time
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

REACT_ROOT = os.path.dirname(HERE)              # react/
PROMPTS_DIR = os.path.join(HERE, "prompts")
DEFAULT_RUNS_DIR = os.path.join(REACT_ROOT, "runs")
DEFAULT_CACHE_DIR = os.path.join(REACT_ROOT, "data", "wiki_cache")

# ---------------------------------------------------------------------------
# Protocol constants (official sources; see module docstring)
# ---------------------------------------------------------------------------
MAX_STEPS = 7            # for i in range(1, 8) — hotpotqa.ipynb cell 4, FEVER.ipynb cell 4
MAX_TOKENS = 100         # llm(): max_tokens=100
TEMPERATURE = 0.0        # llm(): temperature=0
ENV_STEP_ATTEMPTS = 10   # notebook step(): while attempts < 10 on Timeout
TRANSIENT_ERRORS = (OSError,)  # stdlib equivalent of requests.exceptions.Timeout
# (socket.timeout and urllib.error.URLError are OSError subclasses)

# hotpotqa.ipynb cell 4, verbatim (note the trailing space after "types: ").
HOTPOTQA_INSTRUCTION = (
    "Solve a question answering task with interleaving Thought, Action, "
    "Observation steps. Thought can reason about the current situation, "
    "and Action can be three types: \n"
    "(1) Search[entity], which searches the exact entity on Wikipedia and "
    "returns the first paragraph if it exists. If not, it will return some "
    "similar entities to search.\n"
    "(2) Lookup[keyword], which returns the next sentence containing keyword "
    "in the current passage.\n"
    "(3) Finish[answer], which returns the answer and finishes the task.\n"
    "Here are some examples.\n"
)

TASKS = {
    "hotpotqa": {
        "prompt_file": "prompts_naive.json",
        "prompt_key": "webthink_simple6",
        "instruction": HOTPOTQA_INSTRUCTION,   # notebook: instruction + webthink_examples
        "question_field": "question",
        "answer_field": "answer",
        "question_prefix": "Question: ",       # wrappers.py HotPotQAWrapper.reset
    },
    "fever": {
        "prompt_file": "fever.json",
        "prompt_key": "webthink_simple3",
        "instruction": None,                   # FEVER.ipynb: no instruction prefix
        "question_field": "claim",
        "answer_field": "label",
        "question_prefix": "Claim: ",          # wrappers.py FeverWrapper.reset
    },
}

# ---------------------------------------------------------------------------
# Evaluation — wrappers.py L42-78 copied verbatim (per plan §7 "逐字复刻")
# ---------------------------------------------------------------------------


def normalize_answer(s):
    def remove_articles(text):
        return re.sub(r"\b(a|an|the)\b", " ", text)

    def white_space_fix(text):
        return " ".join(text.split())

    def remove_punc(text):
        exclude = set(string.punctuation)
        return "".join(ch for ch in text if ch not in exclude)

    def lower(text):
        return text.lower()

    return white_space_fix(remove_articles(remove_punc(lower(s))))


def f1_score(prediction, ground_truth):
    normalized_prediction = normalize_answer(prediction)
    normalized_ground_truth = normalize_answer(ground_truth)

    ZERO_METRIC = (0, 0, 0)

    if normalized_prediction in ["yes", "no", "noanswer"] and normalized_prediction != normalized_ground_truth:
        return ZERO_METRIC
    if normalized_ground_truth in ["yes", "no", "noanswer"] and normalized_prediction != normalized_ground_truth:
        return ZERO_METRIC

    prediction_tokens = normalized_prediction.split()
    ground_truth_tokens = normalized_ground_truth.split()
    common = Counter(prediction_tokens) & Counter(ground_truth_tokens)
    num_same = sum(common.values())
    if num_same == 0:
        return ZERO_METRIC
    precision = 1.0 * num_same / len(prediction_tokens)
    recall = 1.0 * num_same / len(ground_truth_tokens)
    f1 = (2 * precision * recall) / (precision + recall)
    return f1, precision, recall


def compute_metrics(task, gt_answer, model_answer):
    """Mirror wrappers.py get_reward/get_metrics (HotPotQAWrapper L109-124,
    FeverWrapper L178-193). Variable naming follows the official code (the
    official `pred` holds the dataset answer, `gt` the model answer)."""
    if model_answer is None:
        return {"reward": 0, "em": 0, "f1": 0}
    if task == "hotpotqa":
        pred = normalize_answer(gt_answer)
        gt = normalize_answer(model_answer)
        em = pred == gt
        f1 = f1_score(pred, gt)[0]
        return {"reward": int(em), "em": em, "f1": f1}
    # fever
    label = normalize_answer(gt_answer)
    pred = normalize_answer(model_answer)
    em = label == pred
    return {"reward": 1 if em else 0, "em": em, "f1": em}


# ---------------------------------------------------------------------------
# Prompt / data loading
# ---------------------------------------------------------------------------


def build_base_prompt(task, prompts_dir=PROMPTS_DIR):
    cfg = TASKS[task]
    with open(os.path.join(prompts_dir, cfg["prompt_file"]), "r", encoding="utf-8") as f:
        prompt_dict = json.load(f)
    examples = prompt_dict[cfg["prompt_key"]]
    if cfg["instruction"] is None:
        return examples
    return cfg["instruction"] + examples


def load_data(task, path):
    """Load a data file keeping the official schema.

    HotpotQA: JSON array of entries with 'question'/'answer' (official
    hotpot_dev_v1_simplified.json schema). FEVER: JSONL lines with
    'label'/'claim' (react_paper_dev.jsonl schema). Both formats are accepted
    for either task; .jsonl/.ndjson are parsed line-wise, .json is parsed as a
    single JSON document first and falls back to line-wise JSONL on decode
    error (the FEVER smoke fixture react/data/fixtures/fever_smoke.json holds
    three official jsonl LINES under a .json name, per the shared contract;
    without the fallback the board smoke command crashed at startup).
    Sampling already happened upstream in prepare_data.py (official
    random.Random(233).shuffle over range(7405))."""
    cfg = TASKS[task]

    def parse_lines(text):
        items = []
        for line in text.splitlines():
            line = line.strip()
            if line:
                items.append(json.loads(line))
        return items

    with open(path, "r", encoding="utf-8") as f:
        if path.endswith(".jsonl") or path.endswith(".ndjson"):
            items = parse_lines(f.read())
        else:
            text = f.read()
            try:
                items = json.loads(text)
            except ValueError as single_doc_error:
                # tolerate JSONL content under a .json name (fever_smoke.json)
                try:
                    items = parse_lines(text)
                except ValueError:
                    raise single_doc_error
    out = []
    for raw in items:
        out.append({
            "question": raw[cfg["question_field"]],
            "answer": raw[cfg["answer_field"]],
            "raw": raw,
        })
    return out


# ---------------------------------------------------------------------------
# Episode loop — the notebook webthink() + wrappers' step()
# ---------------------------------------------------------------------------


def env_step_with_retry(env, action):
    """Notebook step(): retry env.step up to ENV_STEP_ATTEMPTS times.

    Official catches requests.exceptions.Timeout only; the stdlib port of the
    environment surfaces network failures as OSError subclasses
    (urllib.error.URLError, socket.timeout), so those are retried.
    Deterministic errors (replay cache miss, bug) propagate immediately."""
    attempts = 0
    last_exc = None
    while attempts < ENV_STEP_ATTEMPTS:
        try:
            return env.step(action)
        except TRANSIENT_ERRORS as exc:
            attempts += 1
            last_exc = exc
    raise RuntimeError(
        "env.step(%r) failed after %d attempts: %r" % (action, ENV_STEP_ATTEMPTS, last_exc)
    )


def _call_llm(client, prompt, stop):
    """One llm() call with the official constants; returns (result, record)."""
    res = client.complete(prompt, stop=stop, max_tokens=MAX_TOKENS, temperature=TEMPERATURE)
    rec = {
        "prompt": prompt,
        "stop": stop,
        "raw_text": getattr(res, "text", None),
        "prompt_tokens": getattr(res, "prompt_tokens", None),
        "completion_tokens": getattr(res, "completion_tokens", None),
        "latency_ms": getattr(res, "latency_ms", None),
        "finish_reason": getattr(res, "finish_reason", None),
    }
    return res, rec


def run_episode(client, env, task, item, base_prompt, episode_idx, log=None):
    """One question, mirroring webthink() (notebooks) on top of env.WikiEnv.

    Returns (episode_record, step_records). Never raises for model-side
    trouble — an unparsable/empty action reproduces the official code path
    (IndexError on action[0]); we catch it, score the episode 0 and keep
    running (official would crash the whole notebook loop)."""
    t0 = time.time()
    cfg = TASKS[task]
    log = log if log is not None else (lambda *a, **k: None)

    # wrappers.HotPotQAWrapper.reset / FeverWrapper.reset: reset, step(''), reset
    env.reset()
    try:
        env.step("")
    except Exception:
        pass
    env.reset()

    question = item["question"]
    gt_answer = item["answer"]
    init_obs = "%s%s" % (cfg["question_prefix"], question)
    log(episode_idx, init_obs)

    prompt = base_prompt + init_obs + "\n"

    n_calls = 0
    n_badcalls = 0
    done = False
    forced_finish = False
    info = {"steps": 0, "answer": None}
    metrics = {"reward": 0, "em": 0, "f1": 0}
    env_steps = 0
    invalid_actions = 0
    action_kinds = {"search": 0, "lookup": 0, "finish": 0, "think": 0, "invalid": 0}
    step_records = []
    ptok = 0
    ctok = 0
    error = None

    try:
        for i in range(1, MAX_STEPS + 1):
            n_calls += 1
            main_res, main_rec = _call_llm(client, prompt + "Thought %d:" % i,
                                           stop=["\nObservation %d:" % i])
            thought_action = main_res.text
            retry_rec = None
            try:
                thought, action = thought_action.strip().split("\nAction %d: " % i)
            except Exception:
                log("ohh...", thought_action)
                n_badcalls += 1
                n_calls += 1
                thought = thought_action.strip().split("\n")[0]
                retry_res, retry_rec = _call_llm(
                    client, prompt + "Thought %d: %s\nAction %d:" % (i, thought, i),
                    stop=["\n"])
                action = retry_res.text.strip()

            # official: action[0].lower() + action[1:]
            action_sent = action[0].lower() + action[1:]

            kind = _action_kind(action_sent)
            action_kinds[kind] = action_kinds.get(kind, 0) + 1

            raw_obs, _, env_done, env_info = env_step_with_retry(env, action_sent)
            info = env_info if env_info is not None else info
            env_steps = info.get("steps", env_steps + 1)
            obs = raw_obs.replace("\\n", "")  # literal backslash-n, as in the notebook
            if obs.startswith("Invalid action:"):
                invalid_actions += 1

            # wrappers.HotPotQAWrapper.step / FeverWrapper.step
            metrics = compute_metrics(task, gt_answer, info.get("answer"))
            reward = metrics["reward"]
            if env_done:
                done = True
                obs = "Episode finished, reward = %d\n" % reward

            step_str = "Thought %d: %s\nAction %d: %s\nObservation %d: %s\n" % (
                i, thought, i, action, i, obs)
            prompt += step_str
            log(step_str)

            step_records.append({
                "episode": episode_idx,
                "step": i,
                "llm_calls": [main_rec] + ([retry_rec] if retry_rec is not None else []),
                "badcall": retry_rec is not None,
                "thought": thought,
                "action": action,
                "action_sent": action_sent,
                "action_kind": kind,
                "obs": obs,
                "reward": reward,
                "done": done,
            })
            for r in [main_rec] + ([retry_rec] if retry_rec is not None else []):
                ptok += r["prompt_tokens"] or 0
                ctok += r["completion_tokens"] or 0

            if done:
                break

        if not done:
            # notebook: step(env, "finish[]") -> empty answer, scored
            raw_obs, _, env_done, env_info = env_step_with_retry(env, "finish[]")
            info = env_info if env_info is not None else info
            env_steps = info.get("steps", env_steps + 1)
            forced_finish = True
            done = True
            metrics = compute_metrics(task, gt_answer, info.get("answer"))
            obs = "Episode finished, reward = %d\n" % metrics["reward"]
            log(obs)
    except Exception as exc:  # keep the batch running; record honestly
        error = "%s: %s" % (type(exc).__name__, exc)
        metrics = compute_metrics(task, gt_answer, None)
        log("episode error:", error)

    log(info)

    episode = {
        "episode": episode_idx,
        "task": task,
        "question": question,
        "gt_answer": gt_answer,
        "pred_answer": info.get("answer") if info else None,
        "em": bool(metrics["em"]) if metrics["em"] else False,
        "f1": metrics["f1"],
        "reward": metrics["reward"],
        "steps": env_steps,
        "n_calls": n_calls,
        "n_badcalls": n_badcalls,
        "forced_finish": forced_finish,
        "invalid_actions": invalid_actions,
        "action_kinds": action_kinds,
        "prompt_tokens": ptok,
        "completion_tokens": ctok,
        "wall_ms": round((time.time() - t0) * 1000.0, 1),
        "traj": prompt,  # official info['traj'] = accumulated prompt
        "error": error,
    }
    return episode, step_records


def _action_kind(action_sent):
    a = action_sent.strip()
    for k in ("search", "lookup", "finish", "think"):
        if a.startswith(k + "[") and a.endswith("]"):
            return k
    return "invalid"


# ---------------------------------------------------------------------------
# Output: trajectories.jsonl / episodes.jsonl / results.md, with --resume
# ---------------------------------------------------------------------------


class RunRecorder:
    def __init__(self, out_dir, task, resume=False):
        self.out_dir = out_dir
        self.task = task
        self.traj_path = os.path.join(out_dir, "trajectories.jsonl")
        self.eps_path = os.path.join(out_dir, "episodes.jsonl")
        os.makedirs(out_dir, exist_ok=True)
        self.episodes = []
        if resume and os.path.exists(self.eps_path):
            with open(self.eps_path, "r", encoding="utf-8") as f:
                for line in f:
                    line = line.strip()
                    if line:
                        self.episodes.append(json.loads(line))
            self._prune_orphan_steps()
        else:
            for p in (self.traj_path, self.eps_path):
                if os.path.exists(p):
                    os.remove(p)

    def _prune_orphan_steps(self):
        """Drop trajectory lines of episodes without a completed episode
        record (a crashed run leaves partial steps behind)."""
        completed = {e["episode"] for e in self.episodes}
        if not os.path.exists(self.traj_path):
            return 0
        kept, dropped = [], 0
        with open(self.traj_path, "r", encoding="utf-8") as f:
            for line in f:
                try:
                    ep = json.loads(line).get("episode")
                except ValueError:
                    dropped += 1
                    continue
                if ep in completed:
                    kept.append(line if line.endswith("\n") else line + "\n")
                else:
                    dropped += 1
        with open(self.traj_path, "w", encoding="utf-8") as f:
            f.writelines(kept)
        return dropped

    def add_steps(self, step_records):
        with open(self.traj_path, "a", encoding="utf-8") as f:
            for rec in step_records:
                f.write(json.dumps(rec, ensure_ascii=False) + "\n")

    def add_episode(self, episode):
        self.episodes.append(episode)
        with open(self.eps_path, "a", encoding="utf-8") as f:
            f.write(json.dumps(episode, ensure_ascii=False) + "\n")

    def write_results(self, meta):
        eps = self.episodes
        n = len(eps)
        em = sum(1 for e in eps if e["em"])
        f1 = sum(e["f1"] for e in eps)
        lines = []
        lines.append("# ReAct@ZCU102 运行汇总 — %s" % self.task)
        lines.append("")
        lines.append("- 生成时间: %s" % time.strftime("%Y-%m-%d %H:%M:%S"))
        lines.append("- 数据: %s（题目数 %d，--limit=%s）" % (meta.get("data"), n, meta.get("limit")))
        lines.append("- server: %s | model_family: %s | prompt_mode: %s | no_think: %s"
                     % (meta.get("server"), meta.get("model_family"),
                        meta.get("prompt_mode"), meta.get("no_think")))
        lines.append("- 环境: cache_mode=%s proxy=%s" % (meta.get("cache_mode"), meta.get("proxy")))
        lines.append("- 协议常量（官方核对来源 hotpotqa.ipynb/FEVER.ipynb/wrappers.py）: "
                     "temperature=0, max_tokens=100, 步数上限 %d, "
                     "stop=[\"\\nObservation {i}:\"] 主调用 / [\"\\n\"] badcall 补调, "
                     "超限强制 finish[] 空答, EM=官方 normalize_answer" % MAX_STEPS)
        lines.append("")
        lines.append("| 题号 | EM | F1 | 步数 | calls | badcalls | prompt_tok | completion_tok | 墙钟(s) | 强制结束 |")
        lines.append("|---|---|---|---|---|---|---|---|---|---|")
        for e in eps:
            lines.append("| %d | %d | %.4f | %d | %d | %d | %d | %d | %.1f | %s |" % (
                e["episode"], 1 if e["em"] else 0, e["f1"], e["steps"], e["n_calls"],
                e["n_badcalls"], e["prompt_tokens"], e["completion_tokens"],
                e["wall_ms"] / 1000.0, "是" if e["forced_finish"] else "否"))
        if n:
            lines.append("| **汇总 N=%d** | **EM=%.4f** | **F1=%.4f** | 平均 %.2f | Σ %d | Σ %d | Σ %d | Σ %d | Σ %.1f | 强制 %d 题 |" % (
                n, em / n, f1 / n, sum(e["steps"] for e in eps) / n,
                sum(e["n_calls"] for e in eps), sum(e["n_badcalls"] for e in eps),
                sum(e["prompt_tokens"] for e in eps), sum(e["completion_tokens"] for e in eps),
                sum(e["wall_ms"] for e in eps) / 1000.0,
                sum(1 for e in eps if e["forced_finish"])))
        else:
            lines.append("| （无已完成题目） | | | | | | | | | |")
        errs = [e for e in eps if e.get("error")]
        if errs:
            lines.append("")
            lines.append("异常题目: %s" % ", ".join("#%d(%s)" % (e["episode"], e["error"]) for e in errs))
        lines.append("")
        lines.append("> 标注：本表数字均为本次运行实测输出（非官方论文数字）。")
        path = os.path.join(self.out_dir, "results.md")
        with open(path, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        return path


# ---------------------------------------------------------------------------
# Orchestration + CLI
# ---------------------------------------------------------------------------


def run(task, items, client, env, out_dir, resume=False, meta=None, log=None):
    log = log if log is not None else (lambda *a, **k: None)
    recorder = RunRecorder(out_dir, task, resume)
    completed = {e["episode"] for e in recorder.episodes}
    base_prompt = build_base_prompt(task)
    meta = meta or {}
    t_start = time.time()
    done_count = 0
    for idx, item in enumerate(items):
        if idx in completed:
            continue
        episode, steps = run_episode(client, env, task, item, base_prompt, idx, log=log)
        recorder.add_steps(steps)
        recorder.add_episode(episode)
        done_count += 1
        done_all = len(recorder.episodes)
        em_sum = sum(1 for e in recorder.episodes if e["em"])
        log("#%d EM=%s | running EM=%.4f (%d/%d) | %.1fs/题" % (
            idx, episode["em"], em_sum / done_all, em_sum, done_all,
            (time.time() - t_start) / done_count))
        log("-----------")
        recorder.write_results(meta)  # refresh after every question
    return recorder


def parse_args(argv=None):
    p = argparse.ArgumentParser(
        description="ReAct main loop on ZCU102 (HotpotQA/FEVER, official protocol)")
    p.add_argument("--task", required=True, choices=["hotpotqa", "fever"])
    p.add_argument("--data", required=True, help="数据文件（官方 schema：hotpot JSON 数组 / fever jsonl）")
    p.add_argument("--limit", type=int, default=None, help="取采样后列表前 N 条")
    p.add_argument("--server", default="http://127.0.0.1:8080", help="llama-server base URL")
    p.add_argument("--model-family", choices=["qwen3", "qwen2.5", "llama3"], default="qwen3")
    p.add_argument("--prompt-mode", choices=["chat", "raw"], default="chat",
                   help="chat=/v1/chat/completions（默认），raw=/completion 直发原文")
    p.add_argument("--no-think", dest="no_think", action="store_true", default=None,
                   help="用户消息末尾附加 /no_think（qwen3 家族默认开）")
    p.add_argument("--think", dest="no_think", action="store_false",
                   help="关闭 /no_think（覆盖家族默认）")
    p.add_argument("--cache-mode", choices=["live", "replay", "auto"], default="auto",
                   help="WikiEnv 缓存模式（默认 auto）")
    p.add_argument("--proxy", default=None, help="访问 Wikipedia 的 HTTP 代理（仅环境用）")
    p.add_argument("--out", default=None, help="输出目录（默认 react/runs/<task>）")
    p.add_argument("--resume", action="store_true", help="跳过 episodes.jsonl 已完成题目续跑")
    return p.parse_args(argv)


def main(argv=None):
    args = parse_args(argv)

    # console may be GBK on Windows; questions are unicode
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            try:
                stream.reconfigure(encoding="utf-8", errors="replace")
            except Exception:
                pass

    # lazily import the sibling modules so this file stays importable alone
    import env as env_mod
    import llm as llm_mod

    cache_dir = os.environ.get("REACT_WIKI_CACHE", DEFAULT_CACHE_DIR)
    out_dir = args.out or os.path.join(DEFAULT_RUNS_DIR, args.task)

    if args.no_think is None:
        no_think = args.model_family == "qwen3"  # qwen3 家族默认 no_think=True
    else:
        no_think = args.no_think

    client = llm_mod.LlamaClient(base_url=args.server, no_think=no_think,
                                 prompt_mode=args.prompt_mode)
    try:
        healthy = client.health()
    except Exception:
        healthy = False
    if not healthy:
        print("[run_react] WARNING: llama-server health check failed at %s "
              "(继续尝试运行)" % args.server, file=sys.stderr)

    wiki_env = env_mod.WikiEnv(cache_dir=cache_dir, mode=args.cache_mode, proxy=args.proxy)

    items = load_data(args.task, args.data)
    if args.limit is not None:
        items = items[:args.limit]
    if not items:
        print("[run_react] no items to run (data=%s limit=%s)" % (args.data, args.limit),
              file=sys.stderr)
        return 1

    meta = {
        "data": args.data, "limit": args.limit, "server": args.server,
        "model_family": args.model_family, "prompt_mode": args.prompt_mode,
        "no_think": no_think, "cache_mode": args.cache_mode, "proxy": args.proxy,
    }
    print("[run_react] task=%s items=%d out=%s resume=%s" % (
        args.task, len(items), out_dir, args.resume))
    recorder = run(args.task, items, client, wiki_env, out_dir,
                   resume=args.resume, meta=meta)
    recorder.write_results(meta)
    em = sum(1 for e in recorder.episodes if e["em"])
    n = len(recorder.episodes)
    print("[run_react] done: EM=%d/%d=%.4f  results: %s" % (
        em, n, (em / n) if n else 0.0, os.path.join(out_dir, "results.md")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
