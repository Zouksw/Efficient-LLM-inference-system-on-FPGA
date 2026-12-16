#!/usr/bin/env python3
"""Parse ZCU102 EdgeLLM serial logs into per-turn CSV rows.

Reads a PuTTY/serial_capture log from the timing-split BOOT (app prints a
`[timing] ...` line per turn) and emits one CSV row per `Turn:` block.

Usage:
  uv run --no-project python tools/parse_timing_log.py logs/run1.log --out docs/report/experiments/results_e2.csv
  uv run --no-project python tools/parse_timing_log.py --selftest

The parser is tolerant of older BOOTs without `[timing]` (rows get empty timing
fields and flag `no_timing`) and of truncated logs (flag `incomplete`).
"""

from __future__ import annotations

import argparse
import csv
import re
import sys
from pathlib import Path

FIELDS = [
    "turn",
    "prompt",
    "prompt_tokens",
    "gen_tokens",
    "decode_steps",
    "encode_us",
    "prefill_us",
    "decode_us",
    "prefill_tps",
    "decode_tps",
    "total_us",
    "coarse_tps",
    "eos",
    "flag",
]

TURN_RE = re.compile(r"Turn:\s*(\d+),\s*User Prompt:\s*\r?\n([^\r\n]*)")
ENC_RE = re.compile(r"Encoding Process Elapsed\s+(\d+)\s*us")
DBG_PROMPT_RE = re.compile(r"\[dbg prompt n=(\d+)\]")
DBG_FIRST_RE = re.compile(r"\[dbg first reg04=0x([0-9a-fA-F]+).*?decodeTk=(\d+)\]")
ELAPSED_RE = re.compile(
    r"Elapsed PS\s+(\d+)\s*us,\s*tps\s+([0-9.]+),\s*total token:\s*(\d+)"
)
TIMING_RE = re.compile(r"\[timing\]\s*(.*)")
KV_RE = re.compile(r"(\w+)=([-0-9.eE+]+|\S+)")


def parse_block(block: str, turn: str, prompt: str) -> dict:
    row = {k: "" for k in FIELDS}
    row["turn"] = turn
    row["prompt"] = prompt.strip()
    flags: list[str] = []

    if e := ENC_RE.search(block):
        row["encode_us"] = e.group(1)
    if d := DBG_PROMPT_RE.search(block):
        row["prompt_tokens"] = d.group(1)
    if t := TIMING_RE.search(block):
        kv = dict(KV_RE.findall(t.group(1)))
        row["encode_us"] = kv.get("encode_us", row["encode_us"])
        row["prefill_us"] = kv.get("prefill_us", "")
        row["decode_us"] = kv.get("decode_us", "")
        row["prefill_tps"] = kv.get("prefill_tps", "")
        row["decode_tps"] = kv.get("decode_tps", "")
        row["gen_tokens"] = kv.get("gen_tokens", "")
        row["decode_steps"] = kv.get("decode_steps", "")
        if not row["prompt_tokens"]:
            row["prompt_tokens"] = kv.get("prompt_tokens", "")
    elif ELAPSED_RE.search(block):
        flags.append("no_timing")

    if el := ELAPSED_RE.search(block):
        row["total_us"] = el.group(1)
        row["coarse_tps"] = el.group(2)
    if "Finish Decoding!" in block:
        row["eos"] = "1" if "</s>" in block else "0"
    else:
        flags.append("incomplete")
    if row["gen_tokens"] == "1000":
        flags.append("hit_max_decode")

    row["flag"] = ";".join(flags) if flags else "ok"
    return row


def parse_log(text: str) -> list[dict]:
    matches = list(TURN_RE.finditer(text))
    rows: list[dict] = []
    # A benchmark harness may attach after the board already printed
    # `Turn: N, User Prompt:`, so the first turn's block starts right at the
    # echoed prompt and has no Turn header.  Parse it when it looks like a
    # completed/started turn block.
    lead_end = matches[0].start() if matches else len(text)
    lead = text[:lead_end]
    if ENC_RE.search(lead) and (TIMING_RE.search(lead) or ELAPSED_RE.search(lead)):
        cut = ENC_RE.search(lead).start()
        pre = [ln.strip() for ln in lead[:cut].splitlines() if ln.strip()]
        rows.append(parse_block(lead, "", pre[-1] if pre else ""))
    for idx, m in enumerate(matches):
        start = m.start()
        end = matches[idx + 1].start() if idx + 1 < len(matches) else len(text)
        block = text[start:end]
        rows.append(parse_block(block, m.group(1), m.group(2)))
    return rows


def write_csv(rows: list[dict], out: Path) -> None:
    new_file = not out.exists()
    with out.open("a", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=FIELDS)
        if new_file:
            w.writeheader()
        w.writerows(rows)


SELFTEST_LOG = """Turn: 0, User Prompt:
你好，介绍一下你自己
Encoding Process Elapsed 363 us
LLM Response:
[dbg prompt n=23] 1 518 25580 29962 29871 30919 31076 30214 31633 234 190 144 30287 30557 30919 30688
[dbg first reg04=0xf4af0017 layerCnt=0 maxLayer=31 prefill=0 decodeTk=29871]
[dbg logits 0000 0000 0000 0000 argmax=0000]
  Hello! I'm LLaMA, an AI assistant.
</s>

Elapsed PS 59653423 us, tps 4.492617, total token: 268
[timing] encode_us=363 prefill_us=4867148 decode_us=54786275 prompt_tokens=23 gen_tokens=245 decode_steps=244 prefill_tps=4.726 decode_tps=4.454
Finish Decoding!
Turn: 1, User Prompt:
在网上搜集有关deepseek的信息
Encoding Process Elapsed 630 us
LLM Response:
[dbg prompt n=24] 1 518 25580 29962
[dbg first reg04=0xf4af0018 layerCnt=0 maxLayer=31 prefill=0 decodeTk=29871]
"""


def selftest() -> int:
    rows = parse_log(SELFTEST_LOG)
    assert len(rows) == 2, rows
    r0, r1 = rows
    ok = (
        r0["turn"] == "0"
        and r0["prompt_tokens"] == "23"
        and r0["gen_tokens"] == "245"
        and r0["decode_steps"] == "244"
        and r0["encode_us"] == "363"
        and r0["prefill_us"] == "4867148"
        and r0["decode_us"] == "54786275"
        and r0["decode_tps"] == "4.454"
        and r0["eos"] == "1"
        and r0["flag"] == "ok"
        and r1["turn"] == "1"
        and r1["flag"] == "incomplete"
    )
    # Harness attached after the Turn header was printed: leading block has
    # no `Turn:` line but still must be parsed (observed on 2026-12-15 E1).
    lead_log = (
        "Summarize: The quick brown fox.\r\n"
        "Encoding Process Elapsed 3590 us\r\n"
        "LLM Response:\r\n"
        "[dbg prompt n=25] 1 518\r\n"
        "  Sure! A summary.\r\n"
        "</s>\r\n"
        "Elapsed PS 32833224 us, tps 4.538086, total token: 149\r\n"
        "[timing] encode_us=3590 prefill_us=5301111 decode_us=27532112 "
        "prompt_tokens=25 gen_tokens=124 decode_steps=123 "
        "prefill_tps=4.716 decode_tps=4.468\r\n"
        "Finish Decoding!\r\n"
    )
    lead = parse_log(lead_log)
    ok = (
        ok
        and len(lead) == 1
        and (
            lead[0]["turn"] == ""
            and lead[0]["prompt"] == "Summarize: The quick brown fox."
            and lead[0]["prompt_tokens"] == "25"
            and lead[0]["decode_tps"] == "4.468"
            and lead[0]["eos"] == "1"
            and lead[0]["flag"] == "ok"
        )
    )
    print("PARSE_TIMING_LOG_SELFTEST", "PASSED" if ok else "FAILED")
    if not ok:
        for r in rows:
            print(r)
    return 0 if ok else 1


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("log", nargs="?", help="serial log file")
    ap.add_argument("--out", default=None, help="append CSV rows to this file")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if args.selftest:
        return selftest()
    if not args.log:
        ap.print_help()
        return 2
    text = Path(args.log).read_text(encoding="utf-8", errors="replace")
    rows = parse_log(text)
    if args.out:
        write_csv(rows, Path(args.out))
        print(f"appended {len(rows)} rows -> {args.out}")
    else:
        w = csv.DictWriter(sys.stdout, fieldnames=FIELDS)
        w.writeheader()
        w.writerows(rows)
    return 0


if __name__ == "__main__":
    sys.exit(main())
