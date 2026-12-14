#!/usr/bin/env python3
"""Dequantise the Qwen3-8B token embedding table to a flat fp16 image.

The EdgeLLM DDR image (``qwen_core{0,1}.bin``) deliberately does **not** hold
``token_embd.weight``: 151936 x 4096 fp16 is 1.24 GB and would not fit next to
the 4.07 GB of packed weights.  Instead each core keeps a 4096 B staging buffer
at its image base (``mmap.vocabTable_addr`` = 0; 2048 fp16 = one core-local half
of the 4096-wide row) that the PS overwrites with the current token's row before
the datapath consumes it.

This script produces the host-side table the PS streams from:

    row-major, fp16 (little endian), 151936 rows x 4096 cols
    = 1,244,659,712 B

and the versioned manifest ``embed_manifest.json`` next to
``pack_manifest.json``.

Everything is derived from the GGUF with ``gguf.quants.dequantize`` -- the same
call ``exec_packed_numeric.py::embed_row`` uses -- never from the packed image.

Usage:
    uv run --no-project --with gguf --with numpy python \
        qwen/edgellm/scripts/pack_embed.py

    # verify only, no rewrite
    ... --verify-only

Exit codes: 0 ok, 2 failure.  The last stdout line is
``QWEN_EMBED_OK bytes=1244659712 rows=151936`` on success or
``QWEN_EMBED_FAIL reason=...`` on failure.
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
import sys
import time

import gguf
import numpy as np
from gguf.quants import dequantize

VOCAB = 151936
DIM = 4096
ROW_ELEMS = DIM
ROW_BYTES = DIM * 2
TOTAL_BYTES = VOCAB * ROW_BYTES  # 1,244,659,712
TENSOR = "token_embd.weight"

# Q2_K: 256-element blocks, 84 B per block (2 B d + 2 B dmin + 16 B scales
# + 64 B 2-bit low + 16 B 4-bit high).  4096 / 256 = 16 blocks per row.
BLOCK_ELEMS = 256
BLOCK_BYTES = 84

DEFAULT_GGUF = r"F:\FPGA\build\sd_candidate\pl\Qwen3-8B-Q2_K.gguf"
DEFAULT_OUT = r"F:\FPGA\build\qwen3-8b\pack"

HERE = os.path.dirname(os.path.abspath(__file__))


def die(msg: str) -> None:
    print(f"QWEN_EMBED_FAIL reason={msg}", flush=True)
    sys.exit(2)


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        while True:
            b = fh.read(1 << 20)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def load_exec_helper():
    """Import exec_packed_numeric.py (definitions only; it has a __main__ guard)."""
    path = os.path.join(HERE, "exec_packed_numeric.py")
    if not os.path.isfile(path):
        die(f"missing_crosscheck_helper:{path}")
    spec = importlib.util.spec_from_file_location("_qwen_exec_numeric", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def dequant_rows(t, flat: np.ndarray, r0: int, r1: int, row_bytes: int) -> np.ndarray:
    n = r1 - r0
    raw = np.ascontiguousarray(flat[r0 * row_bytes : r1 * row_bytes])
    raw = raw.reshape(n, row_bytes // BLOCK_BYTES, BLOCK_BYTES)
    out = np.asarray(dequantize(raw, t.tensor_type), dtype=np.float32)
    if out.size != n * DIM:
        die(f"dequant_size_mismatch:{out.size}_!=_{n * DIM}")
    return out.reshape(n, DIM)


def prove(
    t,
    flat,
    row_bytes: int,
    out_path: str,
    reader_tensors,
    rows_verify: int,
    rows_cross: int,
    seed: int,
) -> dict:
    rng = np.random.default_rng(seed)
    picks = rng.choice(VOCAB, size=max(rows_verify, rows_cross), replace=False)
    picks = [int(v) for v in picks]
    verify = picks[:rows_verify]
    cross = picks[:rows_cross]

    bad = []
    for r in verify:
        got = np.fromfile(out_path, dtype="<f2", count=DIM, offset=r * ROW_BYTES)
        if got.size != DIM:
            die(f"short_read_row:{r}")
        exp = dequant_rows(t, flat, r, r + 1, row_bytes)
        exp16 = np.asarray(exp, dtype=np.float16).reshape(DIM)
        if not np.array_equal(got.view(np.uint16), exp16.view(np.uint16)):
            n_diff = int(np.count_nonzero(got.view(np.uint16) != exp16.view(np.uint16)))
            bad.append((r, n_diff))
    if bad:
        die("bit_exact_failed:" + ",".join(f"{r}:{n}" for r, n in bad))

    mod = load_exec_helper()
    xbad = []
    for r in cross:
        got = np.fromfile(out_path, dtype="<f2", count=DIM, offset=r * ROW_BYTES)
        ref = np.asarray(mod.embed_row(reader_tensors, r), dtype=np.float32)
        ref16 = np.asarray(ref, dtype=np.float16).reshape(DIM)
        if not np.array_equal(got.view(np.uint16), ref16.view(np.uint16)):
            n_diff = int(np.count_nonzero(got.view(np.uint16) != ref16.view(np.uint16)))
            xbad.append((r, n_diff))
    if xbad:
        die("exec_path_mismatch:" + ",".join(f"{r}:{n}" for r, n in xbad))

    print(
        f"verify rows={len(verify)} bit_exact=ok "
        f"exec_packed_numeric_rows={len(cross)} match=ok seed={seed}",
        flush=True,
    )
    return {
        "rng": f"numpy.default_rng({seed}).choice({VOCAB}, replace=False)",
        "rows_rechecked": len(verify),
        "rows_bit_exact": len(verify),
        "exec_packed_numeric_rows": len(cross),
        "exec_packed_numeric_match": len(cross),
        "rows": verify,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--gguf", default=DEFAULT_GGUF)
    ap.add_argument("--out", default=DEFAULT_OUT)
    ap.add_argument("--verify-rows", type=int, default=16)
    ap.add_argument("--check-rows", type=int, default=8)
    ap.add_argument("--chunk-rows", type=int, default=4096)
    ap.add_argument("--seed", type=int, default=20261211)
    ap.add_argument("--verify-only", action="store_true")
    args = ap.parse_args()

    if not os.path.isfile(args.gguf):
        die(f"missing_gguf:{args.gguf}")

    reader = gguf.GGUFReader(args.gguf)
    reader_tensors = {x.name: x for x in reader.tensors}
    if TENSOR not in reader_tensors:
        die(f"missing_tensor:{TENSOR}")
    t = reader_tensors[TENSOR]

    flat = np.asarray(t.data).reshape(-1)
    if flat.size % VOCAB:
        die(f"data_bytes_{flat.size}_not_divisible_by_{VOCAB}")
    row_bytes = flat.size // VOCAB
    if row_bytes != (DIM // BLOCK_ELEMS) * BLOCK_BYTES:
        die(f"unexpected_row_bytes:{row_bytes}")
    tname = getattr(t.tensor_type, "name", str(t.tensor_type))
    if "Q2_K" not in tname:
        die(f"unexpected_tensor_type:{tname}")

    os.makedirs(args.out, exist_ok=True)
    out_path = os.path.join(args.out, "qwen_embed_fp16.bin")
    man_path = os.path.join(args.out, "embed_manifest.json")

    if not args.verify_only:
        print(
            f"pack {TENSOR} type={tname} rows={VOCAB} cols={DIM} "
            f"row_bytes={row_bytes} out_bytes={TOTAL_BYTES}",
            flush=True,
        )
        t0 = time.time()
        written = 0
        with open(out_path, "wb", buffering=1 << 22) as fh:
            for r0 in range(0, VOCAB, args.chunk_rows):
                r1 = min(r0 + args.chunk_rows, VOCAB)
                deq = dequant_rows(t, flat, r0, r1, row_bytes)
                fh.write(np.asarray(deq, dtype="<f2").tobytes())
                written += (r1 - r0) * ROW_BYTES
                if (r0 // args.chunk_rows) % 8 == 0 or r1 == VOCAB:
                    print(
                        f"  rows {r1}/{VOCAB} ({written}/{TOTAL_BYTES} B) "
                        f"{time.time() - t0:.1f}s",
                        flush=True,
                    )
        if written != TOTAL_BYTES:
            die(f"short_write:{written}_!=_{TOTAL_BYTES}")
    else:
        if not os.path.isfile(out_path):
            die(f"missing_output:{out_path}")
        t0 = time.time()

    actual = os.path.getsize(out_path)
    if actual != TOTAL_BYTES:
        die(f"size_mismatch:{actual}_!=_{TOTAL_BYTES}")

    ver = prove(
        t,
        flat,
        row_bytes,
        out_path,
        reader_tensors,
        args.verify_rows,
        args.check_rows,
        args.seed,
    )
    digest = sha256_file(out_path)
    print(f"sha256 {digest} ({time.time() - t0:.1f}s)", flush=True)

    manifest = {
        "schema": "qwen3-8b-embed/v1",
        "generated_by": "qwen/edgellm/scripts/pack_embed.py",
        "source": {
            "gguf": os.path.abspath(args.gguf),
            "gguf_bytes": os.path.getsize(args.gguf),
            "tensor": TENSOR,
            "ggml_type": tname,
            "block_elements": BLOCK_ELEMS,
            "block_bytes": BLOCK_BYTES,
            "row_bytes": row_bytes,
        },
        "output": {
            "file": "qwen_embed_fp16.bin",
            "dtype": "float16",
            "byte_order": "little",
            "layout": "row-major",
            "rows": VOCAB,
            "cols": DIM,
            "row_stride_bytes": ROW_BYTES,
            "bytes": TOTAL_BYTES,
            "sha256": digest,
        },
        "verification": ver,
        "ps_usage": {
            "row_offset": "token * 8192",
            "core0_staging_ddr": "0x00000000",
            "core1_staging_ddr": "0x80000000",
            "core1_staging_note": "PL view of the high-bank image; the PS writes the same slot at physical 0x8_0000_0000",
            "core0_slice": "[0:4096) of the row",
            "core1_slice": "[4096:8192) of the row",
            "note": "each core owns 2048 of the 4096 fp16 columns",
        },
    }
    with open(man_path, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2)
        fh.write("\n")
    print(f"manifest {man_path}", flush=True)

    print(f"QWEN_EMBED_OK bytes={TOTAL_BYTES} rows={VOCAB}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
