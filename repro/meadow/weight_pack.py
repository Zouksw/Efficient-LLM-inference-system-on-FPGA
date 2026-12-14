#!/usr/bin/env python3
"""MEADOW-style lossless weight-chunk packing (L1 reproduction).

The paper (arXiv:2503.11663) splits a quantized weight matrix along the inner
dimension into chunks of C elements, replaces each chunk with an ID into a
deduplicated Unique Matrix, and encodes IDs with packet-specific bit widths.
The paper does not state C, so this tool sweeps it and reports measured ratios.

This is the *mechanism* reproduction, not a claim that the paper's 2.63x number
will be reproduced.  Run it on the same tensor shapes and compare the trend.

Usage:
  python weight_pack.py --synthetic
  python weight_pack.py --safetensors model.safetensors \
      --tensor model.layers.0.mlp.gate_proj.weight --sweep 8,16,32,64,128,256
  python weight_pack.py --npy matrix.npy --sweep 8,16,32,64,128,256

Only stdlib + numpy are required.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import mmap
import os
import struct
import sys
from collections import Counter
from typing import Dict, List, Optional, Tuple

import numpy as np

# Packet mode -> ID width in bits.  Mode 0 is reserved for 1 bit.  The paper
# uses a small set of precisions plus mode bits; the exact set is not given.
WIDTHS = (1, 2, 4, 8, 11, 16, 24, 32)


class SafeTensors:
    """Minimal read-only safetensors reader (no torch)."""

    def __init__(self, path: str):
        self.path = path
        self.fp = open(path, "rb")
        self.mm = mmap.mmap(self.fp.fileno(), 0, access=mmap.ACCESS_READ)
        n = struct.unpack_from("<Q", self.mm, 0)[0]
        self.header = json.loads(self.mm[8 : 8 + n].decode("utf-8"))
        self.header.pop("__metadata__", None)
        self.data_start = 8 + n

    def names(self) -> List[str]:
        return list(self.header)

    def get(self, name: str, dtype: Optional[str] = None) -> np.ndarray:
        info = self.header[name]
        if dtype is not None and info["dtype"] != dtype:
            raise TypeError(f"{name}: dtype {info['dtype']} != {dtype}")
        begin, end = info["data_offsets"]
        raw = self.mm[self.data_start + begin : self.data_start + end]
        np_dtype = {
            "F16": "<f2",
            "F32": "<f4",
            "I32": "<i4",
            "I64": "<i8",
            "U8": "u1",
            "I8": "i1",
        }[info["dtype"]]
        arr = np.frombuffer(raw, dtype=np_dtype)
        shape = tuple(info["shape"])
        if arr.size != int(np.prod(shape)):
            raise ValueError(f"{name}: shape {shape} vs {arr.size} values")
        return arr.reshape(shape)

    def close(self) -> None:
        self.mm.close()
        self.fp.close()


def quantize_w8a8(w: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    """Per-output-row symmetric int8, the W8A8 form MEADOW starts from."""
    w = np.asarray(w, dtype=np.float32)
    if w.ndim != 2:
        raise ValueError(f"expected a 2-D matrix, got {w.shape}")
    wmax = np.max(np.abs(w), axis=1)
    scale = np.where(wmax > 0, wmax / 127.0, 1.0).astype(np.float32)
    q = np.rint(w / scale[:, None]).clip(-127, 127).astype(np.int8)
    return q, scale


def chunk_matrix(q: np.ndarray, c: int) -> np.ndarray:
    """[N, M] -> [N, M/C, C], preserving each row's inner-dimension order."""
    n, m = q.shape
    if m % c:
        raise ValueError(f"inner dimension {m} is not divisible by C={c}")
    return q.reshape(n, m // c, c)


def dedup_chunks(
    chunks: np.ndarray, reindex: bool
) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Return (unique [U,C], ids [N,K] uint32, counts [U])."""
    flat = np.ascontiguousarray(chunks.reshape(-1, chunks.shape[-1]))
    key_to_id: Dict[bytes, int] = {}
    unique: List[np.ndarray] = []
    ids = np.empty(flat.shape[0], dtype=np.uint32)
    for i, row in enumerate(flat):
        key = row.tobytes()
        idx = key_to_id.get(key)
        if idx is None:
            idx = len(unique)
            key_to_id[key] = idx
            unique.append(row.copy())
        ids[i] = idx

    uniq = (
        np.stack(unique) if unique else np.empty((0, chunks.shape[-1]), dtype=np.int8)
    )
    counts = np.bincount(ids, minlength=len(unique)).astype(np.int64)

    if reindex:
        # Frequency-aware: most frequent chunk gets ID 0 (smallest width).
        order = np.argsort(-counts, kind="stable")
        remap = np.empty(len(unique), dtype=np.uint32)
        remap[order] = np.arange(len(unique), dtype=np.uint32)
        ids = remap[ids]
        uniq = uniq[order]
        counts = counts[order]

    return uniq, ids.reshape(chunks.shape[0], chunks.shape[1]), counts


def choose_width(max_id: int) -> int:
    for w in WIDTHS:
        if (1 << w) > max_id:
            return w
    raise ValueError(f"ID {max_id} does not fit any configured width")


def _put_bits(buf: bytearray, bitpos: int, value: int, width: int) -> int:
    """LSB-first bit writer; returns the next bit position."""
    for b in range(width):
        byte = bitpos >> 3
        while len(buf) <= byte:
            buf.append(0)
        if (value >> b) & 1:
            buf[byte] |= 1 << (bitpos & 7)
        bitpos += 1
    return bitpos


def pack_ids(ids: np.ndarray, packet: int) -> Tuple[bytes, List[int], List[int]]:
    """Packet-specific widths: [3-bit mode][IDs at that width], byte-aligned."""
    flat = np.asarray(ids, dtype=np.uint32).reshape(-1)
    buf = bytearray()
    bitpos = 0
    widths: List[int] = []
    modes: List[int] = []
    for start in range(0, flat.size, packet):
        part = flat[start : start + packet]
        w = choose_width(int(part.max()))
        mode = WIDTHS.index(w)
        widths.append(w)
        modes.append(mode)
        bitpos = _put_bits(buf, bitpos, mode, 3)
        for v in part:
            bitpos = _put_bits(buf, bitpos, int(v), w)
        # Byte-align each packet; the real WILU can also concatenate packets,
        # but byte alignment keeps this format simple and auditable.
        if bitpos & 7:
            bitpos += 8 - (bitpos & 7)
        while len(buf) < (bitpos >> 3):
            buf.append(0)
    return bytes(buf), widths, modes


def pack_ids_naive(ids: np.ndarray) -> Tuple[bytes, int]:
    flat = np.asarray(ids, dtype=np.uint32).reshape(-1)
    width = max(1, int(math.ceil(math.log2(max(1, int(flat.max()) + 1)))))
    buf = bytearray()
    bitpos = 0
    for v in flat:
        bitpos = _put_bits(buf, bitpos, int(v), width)
    while len(buf) < ((bitpos + 7) >> 3):
        buf.append(0)
    return bytes(buf), width


def unpack_ids(data: bytes, count: int, packet: int, widths: List[int]) -> np.ndarray:
    out = np.empty(count, dtype=np.uint32)
    bitpos = 0
    p = 0
    for start in range(0, count, packet):
        n = min(packet, count - start)
        mode = 0
        for b in range(3):
            if (data[bitpos >> 3] >> (bitpos & 7)) & 1:
                mode |= 1 << b
            bitpos += 1
        w = WIDTHS[mode]
        if widths and widths[p] != w:
            raise ValueError(f"packet {p}: width {w} != recorded {widths[p]}")
        for i in range(n):
            v = 0
            for b in range(w):
                if (data[bitpos >> 3] >> (bitpos & 7)) & 1:
                    v |= 1 << b
                bitpos += 1
            out[start + i] = v
        if bitpos & 7:
            bitpos += 8 - (bitpos & 7)
        p += 1
    return out


def analyze(q: np.ndarray, c: int, packet: int, reindex: bool) -> dict:
    chunks = chunk_matrix(q, c)
    uniq, ids, counts = dedup_chunks(chunks, reindex=reindex)
    encoded, widths, modes = pack_ids(ids, packet)
    naive, naive_w = pack_ids_naive(ids)

    original = q.nbytes
    unique_bytes = int(uniq.nbytes)
    compressed = unique_bytes + len(encoded)
    naive_total = unique_bytes + len(naive)

    # Exact round-trip: both the bit-packed stream and the ID matrix.
    dec = unpack_ids(encoded, ids.size, packet, widths)
    if not np.array_equal(dec, ids.reshape(-1)):
        raise AssertionError("bit-packed ID round-trip failed")
    rec = uniq[ids]
    if not np.array_equal(rec, chunks):
        raise AssertionError("unique/ID reconstruction failed")

    return {
        "C": c,
        "N": int(q.shape[0]),
        "M": int(q.shape[1]),
        "chunks": int(ids.size),
        "unique_chunks": int(uniq.shape[0]),
        "unique_ratio": float(ids.size / max(1, uniq.shape[0])),
        "id_bits_naive": naive_w,
        "id_bytes_packet": len(encoded),
        "unique_bytes": unique_bytes,
        "original_bytes": original,
        "compressed_bytes": compressed,
        "ratio_packet": original / compressed,
        "ratio_naive_global_width": original / naive_total,
        "packets": len(widths),
        "width_histogram": {str(w): widths.count(w) for w in sorted(set(widths))},
        "mode_bits": 3,
        "packet_ids": packet,
        "reindex": reindex,
        "unique": uniq,
        "ids": ids,
        "encoded": encoded,
        "widths": widths,
    }


def dump(result: dict, out_dir: str, tag: str) -> None:
    os.makedirs(out_dir, exist_ok=True)
    base = os.path.join(out_dir, f"{tag}_c{result['C']}")
    result["unique"].tofile(base + "_unique_i8.bin")
    np.asarray(result["ids"], dtype=np.uint32).tofile(base + "_ids_u32.bin")
    with open(base + "_packets.bin", "wb") as f:
        f.write(result["encoded"])
    manifest = {
        k: v for k, v in result.items() if k not in ("unique", "ids", "encoded")
    }
    manifest["files"] = {
        "unique_i8": base + "_unique_i8.bin",
        "ids_u32": base + "_ids_u32.bin",
        "packets": base + "_packets.bin",
    }
    with open(base + "_manifest.json", "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2, ensure_ascii=False)


def synthetic_check() -> None:
    rng = np.random.default_rng(0)
    n, m, c = 64, 256, 32
    base = rng.integers(-127, 128, size=(8, c), dtype=np.int8)
    chunks = rng.choice(np.arange(8), size=(n, m // c))
    q = np.empty((n, m), dtype=np.int8)
    for i in range(n):
        for k in range(m // c):
            q[i, k * c : (k + 1) * c] = base[chunks[i, k]]
    for reindex in (False, True):
        r = analyze(q, c, packet=16, reindex=reindex)
        assert r["unique_chunks"] == 8, r["unique_chunks"]
        assert r["ratio_packet"] > 1.0
    print(
        "SYNTHETIC PASSED: 8 unique chunks, round-trip exact, packet ratios",
        round(analyze(q, c, 16, True)["ratio_packet"], 3),
    )


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--safetensors")
    ap.add_argument("--tensor")
    ap.add_argument("--npy")
    ap.add_argument("--sweep", default="8,16,32,64,128,256")
    ap.add_argument("--packet", type=int, default=32)
    ap.add_argument("--out-dir", default=None)
    ap.add_argument("--tag", default="tensor")
    ap.add_argument(
        "--dump-c",
        type=int,
        default=None,
        help="write unique/ids/packets for this C (default: none)",
    )
    ap.add_argument("--synthetic", action="store_true")
    ap.add_argument("--sha256", action="store_true")
    args = ap.parse_args()

    if args.synthetic:
        synthetic_check()
        return 0

    if args.npy:
        w = np.load(args.npy)
        source = os.path.abspath(args.npy)
    elif args.safetensors:
        if not args.tensor:
            ap.error("--safetensors requires --tensor")
        st = SafeTensors(args.safetensors)
        w = st.get(args.tensor).astype(np.float32)
        source = f"{os.path.abspath(args.safetensors)}:{args.tensor}"
        st.close()
    else:
        ap.error("give --synthetic, --npy, or --safetensors + --tensor")

    if w.dtype == np.int8:
        # Already-quantized W8A8 checkpoint (e.g. SmoothQuant): do not touch it.
        q = w
        scales = np.ones(w.shape[0], dtype=np.float32)
    else:
        q, scales = quantize_w8a8(w)
    sweep = [int(x) for x in args.sweep.split(",") if x.strip()]
    rows = []
    for c in sweep:
        if q.shape[1] % c:
            print(f"skip C={c}: inner dim {q.shape[1]} not divisible", file=sys.stderr)
            continue
        r = analyze(q, c, args.packet, reindex=True)
        rows.append(r)
        print(
            f"C={c:4d} chunks={r['chunks']:8d} unique={r['unique_chunks']:7d} "
            f"uniq_ratio={r['unique_ratio']:6.2f} id_bits={r['id_bits_naive']:2d} "
            f"packet_bytes={r['id_bytes_packet']:9d} total={r['compressed_bytes']:10d} "
            f"ratio={r['ratio_packet']:6.2f}x widths={r['width_histogram']}"
        )
        if args.dump_c == c:
            out = args.out_dir or "."
            dump(r, out, args.tag)
            print(f"  wrote {out}/{args.tag}_c{c}_*.bin")

    if not rows:
        ap.error("no valid C in sweep")

    if args.out_dir:
        os.makedirs(args.out_dir, exist_ok=True)
        manifest = {
            "source": source,
            "sha256": hashlib.sha256(open(args.safetensors, "rb").read()).hexdigest()
            if args.sha256 and args.safetensors
            else None,
            "shape": list(q.shape),
            "quantization": "per-output-row symmetric int8",
            "packet_ids": args.packet,
            "mode_bits": 3,
            "widths": list(WIDTHS),
            "rows": [
                {k: v for k, v in r.items() if k not in ("unique", "ids", "encoded")}
                for r in rows
            ],
        }
        path = os.path.join(args.out_dir, args.tag + "_sweep.json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump(manifest, f, indent=2, ensure_ascii=False)
        print("wrote", path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
