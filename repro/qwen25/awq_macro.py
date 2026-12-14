#!/usr/bin/env python3
"""AWQ_MACRO codec for the On-Device Qwen2.5 paper (arXiv:2504.17376v1).

The paper describes a macro as:
  beat 0      : 8 x FP16 scale          (16 B)
  beat 1      : 8 x INT4 zero + 96 pad  (16 B)
  beats 2..   : GS/4 x 128-bit qweight  (16 B each)

Each macro covers 8 output channels x GS input elements.  A 32-bit qweight
word holds eight INT4 values, one per output channel, for one input index.

This script reads an AutoAWQ safetensors checkpoint (group size 128) and writes
a packed macro stream plus a JSON manifest.  With --gs 64 it requantizes each
128-value AWQ group into two 64-value groups (asymmetric, zero point), which is
the group size used in the paper.  With --gs 128 it preserves the original AWQ
values exactly.

It is deliberately dependency-light: Python stdlib + numpy only.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import mmap
import os
import struct
import sys
from dataclasses import dataclass
from typing import Dict, Iterable, List, Optional, Tuple

import numpy as np

MAGIC = b"AWQM"
VERSION = 1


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


def unpack_nibbles(words: np.ndarray, count: int) -> np.ndarray:
    """Unpack 8 little-endian INT4 values per int32 word.

    words: [..., count/8] -> [..., count] uint8
    """
    words = np.asarray(words, dtype=np.uint32)
    shifts = np.arange(8, dtype=np.uint32) * 4
    out = (words[..., None] >> shifts) & 0xF
    out = out.reshape(words.shape[:-1] + (words.shape[-1] * 8,))
    return out[..., :count].astype(np.uint8)


def pack_words(values: np.ndarray) -> int:
    """Pack eight INT4 values (output channels) into one uint32 word."""
    shifts = np.arange(8, dtype=np.uint32) * 4
    return int(np.sum(values.astype(np.uint32) << shifts, dtype=np.uint64))


def pack_macro(q: np.ndarray, scales: np.ndarray, zeros: np.ndarray) -> bytes:
    """Pack one macro. q: [8, GS] uint8; scales: [8] float; zeros: [8] uint8."""
    q = np.asarray(q, dtype=np.uint8)
    if q.ndim != 2 or q.shape[0] != 8:
        raise ValueError(f"q must be [8, GS], got {q.shape}")
    gs = q.shape[1]
    if gs % 4:
        raise ValueError("GS must be a multiple of 4")
    out = bytearray()
    out += np.asarray(scales, dtype="<f2").tobytes()
    out += struct.pack("<I", pack_words(np.asarray(zeros, dtype=np.uint8)))
    out += b"\x00" * 12
    for t in range(gs // 4):
        for w in range(4):
            out += struct.pack("<I", pack_words(q[:, t * 4 + w]))
    return bytes(out)


def unpack_macro(buf: bytes) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Inverse of pack_macro. Returns q[8,GS], scales[8] fp32, zeros[8] uint8."""
    if len(buf) < 32 or (len(buf) - 32) % 16:
        raise ValueError(f"bad macro length {len(buf)}")
    gs = (len(buf) - 32) // 4
    scales = np.frombuffer(buf[:16], dtype="<f2").astype(np.float32)
    zero_word = struct.unpack_from("<I", buf, 16)[0]
    zeros = np.array([(zero_word >> (4 * o)) & 0xF for o in range(8)], dtype=np.uint8)
    words = np.frombuffer(buf[32:], dtype="<u4").reshape(gs // 4, 4)
    q = np.empty((8, gs), dtype=np.uint8)
    for t in range(gs // 4):
        for w in range(4):
            word = int(words[t, w])
            for o in range(8):
                q[o, t * 4 + w] = (word >> (4 * o)) & 0xF
    return q, scales, zeros


def dequant_block(q: np.ndarray, scales: np.ndarray, zeros: np.ndarray) -> np.ndarray:
    """q [8,GS] -> float32 [8,GS]."""
    return (q.astype(np.float32) - zeros.astype(np.float32)[:, None]) * scales[
        :, None
    ].astype(np.float32)


def requantize_g64(
    q128: np.ndarray, scales128: np.ndarray, zeros128: np.ndarray
) -> Tuple[np.ndarray, np.ndarray, np.ndarray, float, float]:
    """Split one 128-value asymmetric AWQ group into two 64-value groups.

    This is RTN on the dequantized values, not the activation-aware AWQ search;
    it reproduces the paper's *format*, not its WNLI accuracy.
    """
    w = dequant_block(q128, scales128, zeros128)  # [8,128]
    q_all = np.empty((8, 128), dtype=np.uint8)
    s_all = np.empty((8, 2), dtype=np.float32)
    z_all = np.empty((8, 2), dtype=np.uint8)
    err_abs = 0.0
    err_sum = 0.0
    for half in range(2):
        ww = w[:, half * 64 : (half + 1) * 64]
        wmin = ww.min(axis=1)
        wmax = ww.max(axis=1)
        scale = (wmax - wmin) / 15.0
        scale = np.where(scale > 0, scale, 1.0).astype(np.float32)
        zero = np.rint(-wmin / scale).clip(0, 15).astype(np.uint8)
        q = np.rint(ww / scale[:, None] + zero[:, None]).clip(0, 15).astype(np.uint8)
        w_hat = (q.astype(np.float32) - zero[:, None]) * scale[:, None]
        err_abs = max(err_abs, float(np.max(np.abs(w_hat - ww))))
        err_sum += float(np.sum(np.abs(w_hat - ww)))
        q_all[:, half * 64 : (half + 1) * 64] = q
        s_all[:, half] = scale
        z_all[:, half] = zero
    mean_abs = err_sum / 1024.0
    return q_all, s_all, z_all, err_abs, mean_abs


@dataclass
class TensorStat:
    name: str
    out_features: int
    in_features: int
    gs: int
    macros: int
    nbytes: int
    max_abs_err: float
    mean_abs_err: float
    offset: int


def find_linear_tensors(st: SafeTensors) -> List[str]:
    bases = []
    for key in st.names():
        if key.endswith(".qweight"):
            bases.append(key[: -len(".qweight")])
    return sorted(bases)


def pack_tensor(
    st: SafeTensors,
    base: str,
    gs: int,
    out_fp,
    offset: int,
    progress: bool = True,
) -> TensorStat:
    qweight = st.get(base + ".qweight", "I32")
    qzeros = st.get(base + ".qzeros", "I32")
    scales = st.get(base + ".scales", "F16")
    # AutoAWQ GEMM format stores qweight as [in_features, out_features/8].
    in_features, out_words = qweight.shape
    out_features = out_words * 8
    orig_gs = in_features // qzeros.shape[0]
    if in_features % gs:
        raise ValueError(f"{base}: in_features {in_features} not divisible by GS {gs}")
    if qzeros.shape[0] * orig_gs != in_features:
        raise ValueError(f"{base}: qzeros rows do not cover in_features")
    if qzeros.shape[1] * 8 != out_features:
        raise ValueError(f"{base}: qzeros columns do not cover out_features")
    if scales.shape != (qzeros.shape[0], out_features):
        raise ValueError(f"{base}: scales shape {scales.shape}")
    if out_features % 8:
        raise ValueError(f"{base}: out_features {out_features} not divisible by 8")
    if orig_gs % gs:
        raise ValueError(f"{base}: orig group {orig_gs} not divisible by GS {gs}")

    # [in, out/8] -> [in, out] -> [out, in]
    q_all = unpack_nibbles(qweight, out_features).T
    zero_all = unpack_nibbles(qzeros, out_features)  # [ngroups, out]
    scale_all = scales.astype(np.float32)

    ngroups = in_features // gs
    macros = (out_features // 8) * ngroups
    max_err = 0.0
    err_sum = 0.0
    err_count = 0
    written = 0
    ratio = orig_gs // gs
    for g in range(ngroups):
        for o0 in range(0, out_features, 8):
            og = g // ratio
            part = g % ratio
            q128 = q_all[o0 : o0 + 8, og * orig_gs : (og + 1) * orig_gs]
            s128 = scale_all[og, o0 : o0 + 8]
            z128 = zero_all[og, o0 : o0 + 8]
            if gs == orig_gs:
                q = q128
                s = s128
                z = z128
                w = dequant_block(q, s, z)
                w_hat = w
            else:
                q_all64, s_all64, z_all64, _, _ = requantize_g64(q128, s128, z128)
                q = q_all64[:, part * gs : (part + 1) * gs]
                s = s_all64[:, part]
                z = z_all64[:, part]
                w = dequant_block(q128[:, part * gs : (part + 1) * gs], s128, z128)
                w_hat = dequant_block(q, s, z)
                max_err = max(max_err, float(np.max(np.abs(w_hat - w))))
            err_sum += float(np.sum(np.abs(w_hat - w)))
            err_count += int(w.size)
            buf = pack_macro(q, s, z)
            out_fp.write(buf)
            written += len(buf)
        if progress and (g + 1) % 8 == 0:
            print(f"  {base}: group {g + 1}/{ngroups}", flush=True)

    mean_err = err_sum / max(1, err_count)
    return TensorStat(
        name=base,
        out_features=out_features,
        in_features=in_features,
        gs=gs,
        macros=macros,
        nbytes=written,
        max_abs_err=max_err,
        mean_abs_err=mean_err,
        offset=offset,
    )


def sha256_file(path: str, chunk: int = 1 << 24) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(chunk), b""):
            h.update(b)
    return h.hexdigest()


def synthetic_check(gs: int) -> None:
    rng = np.random.default_rng(0)
    for trial in range(5):
        q = rng.integers(0, 16, size=(8, gs), dtype=np.uint8)
        s = rng.uniform(1e-4, 0.1, size=8).astype(np.float32)
        z = rng.integers(0, 16, size=8, dtype=np.uint8)
        buf = pack_macro(q, s, z)
        want = 16 + 16 + (gs // 4) * 16
        assert len(buf) == want, (len(buf), want)
        q2, s2, z2 = unpack_macro(buf)
        assert np.array_equal(q, q2), "q mismatch"
        assert np.allclose(s, s2, rtol=2e-3, atol=1e-7), "scale mismatch"
        assert np.array_equal(z, z2), "zero mismatch"
        x = rng.normal(size=gs).astype(np.float32)
        ref = np.sum(dequant_block(q, s, z) * x[None, :], axis=1)
        pe = np.sum(
            (q.astype(np.float32) - z[:, None]) * (x[None, :] * s[:, None]),
            axis=1,
        )
        assert np.allclose(ref, pe, rtol=1e-5, atol=1e-5), (ref, pe)
    print(f"synthetic AWQ_MACRO GS={gs}: PASS (5 trials, pack/unpack + GEMV)")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("safetensors", nargs="?", help="AutoAWQ model.safetensors")
    ap.add_argument("--out", help="output packed macro stream")
    ap.add_argument("--manifest", help="output JSON manifest (default: <out>.json)")
    ap.add_argument("--gs", type=int, default=64, choices=(64, 128))
    ap.add_argument(
        "--tensor", action="append", default=[], help="tensor prefix filter"
    )
    ap.add_argument("--max-tensors", type=int, default=0)
    ap.add_argument("--synthetic", action="store_true")
    ap.add_argument("--sha256", action="store_true")
    args = ap.parse_args()

    if args.synthetic:
        synthetic_check(64)
        synthetic_check(128)
        return 0
    if not args.safetensors or not args.out:
        ap.error("need safetensors and --out (or use --synthetic)")

    st = SafeTensors(args.safetensors)
    try:
        bases = find_linear_tensors(st)
        if args.tensor:
            bases = [
                b for b in bases if any(b == t or b.startswith(t) for t in args.tensor)
            ]
        if args.max_tensors:
            bases = bases[: args.max_tensors]
        if not bases:
            raise SystemExit("no matching linear tensors")

        manifest_path = args.manifest or (args.out + ".json")
        stats: List[TensorStat] = []
        offset = 0
        with open(args.out, "wb") as out_fp:
            for i, base in enumerate(bases, 1):
                print(f"[{i}/{len(bases)}] {base}", flush=True)
                stat = pack_tensor(st, base, args.gs, out_fp, offset)
                stats.append(stat)
                offset += stat.nbytes
        total = sum(s.nbytes for s in stats)
        manifest = {
            "format": "AWQ_MACRO",
            "version": VERSION,
            "gs": args.gs,
            "source": os.path.abspath(args.safetensors),
            "source_sha256": sha256_file(args.safetensors) if args.sha256 else None,
            "macro_bytes": 32 + (args.gs // 4) * 16,
            "total_bytes": total,
            "tensors": [s.__dict__ for s in stats],
        }
        with open(manifest_path, "w", encoding="utf-8") as f:
            json.dump(manifest, f, indent=2)
        # Metadata about the embedding table (kept FP16, not part of the macro stream).
        emb = st.get("model.embed_tokens.weight", "F16")
        manifest["embed_tokens"] = {
            "shape": list(emb.shape),
            "bytes_fp16": int(emb.size * 2),
        }
        with open(manifest_path, "w", encoding="utf-8") as f:
            json.dump(manifest, f, indent=2)
        print(
            f"packed {len(stats)} tensors, {total:,} bytes "
            f"({total * 8 / max(1, sum(s.out_features * s.in_features for s in stats)):.4f} bit/weight)"
        )
        print(f"manifest: {manifest_path}")
        return 0
    finally:
        st.close()


if __name__ == "__main__":
    raise SystemExit(main())
