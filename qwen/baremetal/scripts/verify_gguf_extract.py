#!/usr/bin/env python3
"""Verify the generated Qwen3-8B bare-metal assets against the source GGUF."""

from __future__ import annotations

import csv
import hashlib
import re
import struct
import sys
from pathlib import Path


def repo_root() -> Path:
    return Path(__file__).resolve().parents[3]


def load_gguf_reader():
    root = repo_root()
    gguf_py = root / "build" / "third_party" / "llama.cpp-fpga" / "gguf-py"
    sys.path.insert(0, str(gguf_py))
    from gguf import GGUFReader  # type: ignore

    return GGUFReader


def field(reader, key):
    return reader.fields[key].contents()


def scalar(reader, key):
    v = field(reader, key)
    if isinstance(v, (list, tuple)):
        v = v[0]
    return v


def parse_config(path: Path) -> dict[str, int]:
    text = path.read_text(encoding="utf-8")
    out = {}
    for m in re.finditer(r"^#define\s+(\w+)\s+([0-9]+)", text, re.M):
        out[m.group(1)] = int(m.group(2))
    return out


def parse_tokenizer(path: Path):
    data = path.read_bytes()
    magic, n_tokens, n_merges, chat_len, _reserved = struct.unpack_from(
        "<8sIIII", data, 0
    )
    if magic != b"QWTK0001":
        raise SystemExit("bad tokenizer magic %r" % (magic,))
    off = 24
    toff = list(struct.unpack_from("<%dI" % (n_tokens + 1), data, off))
    off += 4 * (n_tokens + 1)
    moff = list(struct.unpack_from("<%dI" % (n_merges + 1), data, off))
    off += 4 * (n_merges + 1)
    types = list(data[off : off + n_tokens])
    off += n_tokens
    token_blob = data[off : off + toff[-1]]
    off += toff[-1]
    merge_blob = data[off : off + moff[-1]]
    off += moff[-1]
    chat = data[off : off + chat_len]
    off += chat_len
    if off != len(data):
        raise SystemExit("tokenizer trailing bytes %d != %d" % (off, len(data)))
    tokens = [token_blob[toff[i] : toff[i + 1]] for i in range(n_tokens)]
    merges = [merge_blob[moff[i] : moff[i + 1]] for i in range(n_merges)]
    return n_tokens, n_merges, tokens, types, merges, chat


def main() -> int:
    root = repo_root()
    gen = root / "qwen" / "baremetal" / "gen" / "qwen3_8b"
    model = root / "build" / "qwen3-8b" / "dl" / "q2_k" / "Qwen3-8B-Q2_K.gguf"
    if not model.is_file():
        print("MODEL_MISSING", model)
        return 1

    GGUFReader = load_gguf_reader()
    r = GGUFReader(str(model))

    cfg = parse_config(gen / "qwen3_8b_config.h")
    expected = {
        "QWEN3_8B_N_LAYER": int(scalar(r, "qwen3.block_count")),
        "QWEN3_8B_CTX_LEN": int(scalar(r, "qwen3.context_length")),
        "QWEN3_8B_EMBEDDING_LEN": int(scalar(r, "qwen3.embedding_length")),
        "QWEN3_8B_FFN_LEN": int(scalar(r, "qwen3.feed_forward_length")),
        "QWEN3_8B_N_HEAD": int(scalar(r, "qwen3.attention.head_count")),
        "QWEN3_8B_N_HEAD_KV": int(scalar(r, "qwen3.attention.head_count_kv")),
        "QWEN3_8B_HEAD_DIM": int(scalar(r, "qwen3.attention.key_length")),
        "QWEN3_8B_TENSOR_COUNT": len(r.tensors),
    }
    for k, v in expected.items():
        if cfg.get(k) != v:
            print("CONFIG_MISMATCH", k, cfg.get(k), v)
            return 1

    rows = list(csv.DictReader((gen / "qwen3_8b_tensors.csv").open(encoding="utf-8")))
    if len(rows) != len(r.tensors):
        print("TENSOR_ROW_COUNT", len(rows), len(r.tensors))
        return 1
    for row, t in zip(rows, r.tensors):
        shape = [int(x) for x in t.shape]
        checks = {
            "name": (row["name"], t.name),
            "type": (int(row["type"]), int(t.tensor_type)),
            "shape": (row["shape"], "x".join(str(x) for x in shape)),
            "offset": (int(row["offset"]), int(t.data_offset)),
            "n_bytes": (int(row["n_bytes"]), int(t.n_bytes)),
        }
        for field_name, (got, want) in checks.items():
            if got != want:
                print("TENSOR_MISMATCH", t.name, field_name, got, want)
                return 1

    n_tokens, n_merges, tokens, types, merges, chat = parse_tokenizer(
        gen / "tokenizer.bin"
    )
    src_tokens = [str(x).encode("utf-8") for x in field(r, "tokenizer.ggml.tokens")]
    src_types = [int(x) & 0xFF for x in field(r, "tokenizer.ggml.token_type")]
    src_merges = [str(x).encode("utf-8") for x in field(r, "tokenizer.ggml.merges")]
    src_chat = str(scalar(r, "tokenizer.chat_template")).encode("utf-8")

    if n_tokens != len(src_tokens) or tokens != src_tokens:
        print("TOKENS_MISMATCH", n_tokens, len(src_tokens))
        return 1
    if n_merges != len(src_merges) or merges != src_merges:
        print("MERGES_MISMATCH", n_merges, len(src_merges))
        return 1
    if types != src_types:
        print("TOKEN_TYPES_MISMATCH")
        return 1
    if chat != src_chat:
        print("CHAT_MISMATCH", len(chat), len(src_chat))
        return 1

    # Header must be syntactically usable: exact entry count and a balanced brace.
    hdr = (gen / "qwen3_8b_tensors.h").read_text(encoding="utf-8")
    if hdr.count("qwen_tensor_desc_t") < 2 or hdr.count("\n    {") != len(rows):
        print("HEADER_ENTRY_COUNT", hdr.count("\n    {"), len(rows))
        return 1

    for name in ("tokenizer.bin", "qwen3_8b_tensors.h", "qwen3_8b_config.h"):
        h = hashlib.sha256((gen / name).read_bytes()).hexdigest()
        print("SHA256 %s %s" % (h, name))

    print("QWEN_GGUF_VERIFY_OK")
    print(
        "tensors=%d tokens=%d merges=%d chat_chars=%d"
        % (len(rows), n_tokens, n_merges, len(chat))
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
