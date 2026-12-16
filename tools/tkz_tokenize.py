#!/usr/bin/env python3
"""Host-side LLaMA2 tokenizer for tkz.bin (llama2.c format), matching zcu102_sdk.c.

The ZCU102 bare-metal app wraps the typed prompt as ``[INST] <prompt> [/INST]``,
calls ``encode(..., bos=1, eos=0)`` (BOS + dummy prefix " " + byte fallback +
greedy highest-score merge), and prints the token count as ``[dbg prompt n=]``.
This script reproduces that encode() exactly so experiment prompts can be
calibrated offline (context budget = 1024 tokens including prompt + generated).

Usage (Windows host, no project env needed):
  uv run --no-project python tools/tkz_tokenize.py --render --text "你好"
  uv run --no-project python tools/tkz_tokenize.py --csv docs/report/experiments/prompts_e2.csv
  uv run --no-project python tools/tkz_tokenize.py --check   # self-test vs board logs

Default tkz.bin: edgellm/zcu102_app/sd/tkz.bin (fallbacks: build/tmp/edgellm/...).
"""

from __future__ import annotations

import argparse
import csv
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_TKZ = ROOT / "edgellm" / "zcu102_app" / "sd" / "tkz.bin"
FALLBACK_TKZ = (
    ROOT / "build" / "tmp" / "edgellm" / "kv260_sd" / "llama_sd_k260" / "tkz.bin"
)


class Tokenizer:
    def __init__(self, path: Path, vocab_size: int = 32000) -> None:
        data = path.read_bytes()
        off = 0
        (max_token_length,) = struct.unpack_from("<i", data, off)
        off += 4
        scores: list[float] = []
        vocab: list[bytes] = []
        for _ in range(vocab_size):
            (score,) = struct.unpack_from("<f", data, off)
            off += 4
            (n,) = struct.unpack_from("<i", data, off)
            off += 4
            vocab.append(data[off : off + n])
            off += n
            scores.append(score)
        if off != len(data):
            raise ValueError(
                f"tkz.bin layout mismatch: parsed {off} of {len(data)} bytes"
            )
        self.vocab_size = len(vocab)
        self.max_token_length = max_token_length
        self.scores = scores
        self.vocab = vocab
        self.lookup = {v: i for i, v in enumerate(vocab)}

    def encode(self, text: bytes, bos: int = 1, eos: int = 0) -> list[int]:
        tokens: list[int] = []
        if bos:
            tokens.append(1)
        if text:
            tokens.append(self.lookup[b" "])  # dummy prefix
        # codepoint split + byte fallback, mirroring encode() in zcu102_sdk.c
        buf = b""
        n = len(text)
        for i, c in enumerate(text):
            if (c & 0xC0) != 0x80:
                buf = b""
            buf += bytes([c])
            nxt = text[i + 1] if i + 1 < n else 0
            if (nxt & 0xC0) == 0x80 and len(buf) < 4:
                continue
            tid = self.lookup.get(buf, -1)
            if tid != -1:
                tokens.append(tid)
            else:
                for b in buf:
                    tokens.append(b + 3)
            buf = b""
        # greedy merge by highest score
        while True:
            best_score = -1e10
            best_id = -1
            best_idx = -1
            for i in range(len(tokens) - 1):
                merged = self.vocab[tokens[i]] + self.vocab[tokens[i + 1]]
                tid = self.lookup.get(merged, -1)
                if tid != -1 and self.scores[tid] > best_score:
                    best_score = self.scores[tid]
                    best_id = tid
                    best_idx = i
            if best_idx == -1:
                break
            tokens[best_idx] = best_id
            del tokens[best_idx + 1]
        if eos:
            tokens.append(2)
        return tokens


def render(prompt: str) -> bytes:
    return f"[INST] {prompt} [/INST]".encode("utf-8")


def find_tkz(explicit: str | None) -> Path:
    if explicit:
        p = Path(explicit)
        if not p.exists():
            sys.exit(f"tkz.bin not found: {p}")
        return p
    for cand in (DEFAULT_TKZ, FALLBACK_TKZ):
        if cand.exists():
            return cand
    sys.exit("tkz.bin not found; pass --tkz <path>")


def cmd_check(tk: Tokenizer) -> int:
    """Validate against token ids printed by the board ([dbg prompt n=])."""
    cases = [
        (
            "你好",
            11,
            [1, 518, 25580, 29962, 29871, 30919, 31076, 518, 29914, 25580, 29962],
        ),
        (
            "你好，介绍一下你自己",
            23,
            [
                1,
                518,
                25580,
                29962,
                29871,
                30919,
                31076,
                30214,
                31633,
                234,
                190,
                144,
                30287,
                30557,
                30919,
                30688,
            ],
        ),
        (
            "在网上搜集有关deepseek的信息",
            24,
            [
                1,
                518,
                25580,
                29962,
                29871,
                30505,
                31222,
                30429,
                233,
                147,
                159,
                30893,
                30417,
                31057,
                24535,
                344,
            ],
        ),
        (
            "你认为deepseek openai claude哪家公司你更喜欢",
            31,
            [
                1,
                518,
                25580,
                29962,
                29871,
                30919,
                31439,
                30573,
                24535,
                344,
                1416,
                1722,
                1794,
                3711,
                1151,
                232,
            ],
        ),
    ]
    ok = True
    for text, n_expect, first16 in cases:
        toks = tk.encode(render(text))
        good = len(toks) == n_expect and toks[:16] == first16
        ok = ok and good
        print(
            f"[{'PASS' if good else 'FAIL'}] n={len(toks)} (expect {n_expect}) :: {text}"
        )
        if not good:
            print(f"  got[:16] = {toks[:16]}")
    print("TKZ_TOKENIZE_CHECK", "PASSED" if ok else "FAILED")
    return 0 if ok else 1


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--tkz", default=None)
    ap.add_argument(
        "--text",
        default=None,
        help="raw prompt text (no [INST] wrapper unless --render)",
    )
    ap.add_argument(
        "--render",
        action="store_true",
        help="wrap as '[INST] <text> [/INST]' like the app",
    )
    ap.add_argument(
        "--csv",
        default=None,
        help="CSV with a 'prompt' column; appends a 'prompt_tokens' column",
    )
    ap.add_argument(
        "--check", action="store_true", help="self-test against known board logs"
    )
    args = ap.parse_args()

    tk = Tokenizer(find_tkz(args.tkz))

    if args.check:
        return cmd_check(tk)

    if args.csv:
        rows = list(csv.DictReader(Path(args.csv).open(encoding="utf-8", newline="")))
        if not rows or "prompt" not in rows[0]:
            sys.exit("CSV needs a header with a 'prompt' column")
        fieldnames = list(rows[0].keys())
        if "prompt_tokens" not in fieldnames:
            fieldnames.append("prompt_tokens")
        for r in rows:
            r["prompt_tokens"] = str(len(tk.encode(render(r["prompt"]))))
        with Path(args.csv).open("w", encoding="utf-8", newline="") as f:
            w = csv.DictWriter(f, fieldnames=fieldnames)
            w.writeheader()
            w.writerows(rows)
        print(f"updated {args.csv}: {len(rows)} rows")
        for r in rows:
            n = int(r["prompt_tokens"])
            flag = "OK" if n <= 512 else "WARN>512"
            print(f"  {r.get('id', ''):>8} n={n:3d} {flag}")
        return 0

    if args.text is None:
        ap.print_help()
        return 2
    text = args.text.encode("utf-8")
    toks = tk.encode(render(args.text) if args.render else text)
    print(f"n_tokens={len(toks)}")
    print("tokens=" + " ".join(str(t) for t in toks))
    return 0


if __name__ == "__main__":
    sys.exit(main())
