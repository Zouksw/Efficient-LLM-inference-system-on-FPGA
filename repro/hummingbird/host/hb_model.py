#!/usr/bin/env python3
"""Qwen3-8B host-side W4 layout manifest and per-layer packer.

This is the bridge from the single-tensor M1 proof to a full token loop: it
enumerates every real GGUF tensor, estimates the W4 payload, and can pack one
transformer layer (2-D weights to W4 npz, 1-D norms to npy) for the host model.
It deliberately does not pretend to run the 36-layer loop yet.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np

from hb_format import W4Tensor, pack_w4, unpack_w4
from hb_gguf import GGUFReader, TensorInfo


def w4_payload(shape: tuple[int, ...], group: int) -> tuple[int, int]:
    n = int(np.prod(shape, dtype=np.int64))
    k = shape[-1]
    kp = (k + group - 1) // group * group
    rows = n // k
    qbytes = rows * kp // 2
    sbytes = rows * (kp // group) * 2
    return qbytes, sbytes


def layer_suffixes(r: GGUFReader) -> list[str]:
    return sorted(n[len("blk.0.") :] for n in r.tensors if n.startswith("blk.0."))


def layer_count(r: GGUFReader) -> int:
    ids = []
    for n in r.tensors:
        if n.startswith("blk."):
            ids.append(int(n.split(".", 2)[1]))
    return max(ids) + 1 if ids else 0


def manifest(r: GGUFReader, group: int) -> dict:
    suffixes = layer_suffixes(r)
    layers = layer_count(r)
    globals_ = sorted(n for n in r.tensors if not n.startswith("blk."))
    src = 0
    qb = 0
    sb = 0
    weights = 0
    missing = []
    for i in range(layers):
        for s in suffixes:
            name = f"blk.{i}.{s}"
            if name not in r.tensors:
                missing.append(name)
                continue
            ti = r.tensors[name]
            if len(ti.dims) == 2:
                a, b = w4_payload(tuple(reversed(ti.dims)), group)
                qb += a
                sb += b
                weights += int(np.prod(ti.dims, dtype=np.int64))
                src += ti.nbytes
    embed_fp16 = 0
    for n in globals_:
        ti = r.tensors[n]
        if len(ti.dims) == 2:
            # The paper keeps the embedding table in FP16 on SD; only the
            # transformer and untied lm_head use W4 in this plan.
            if n == "token_embd.weight":
                embed_fp16 += ti.n_elements * 2
                continue
            a, b = w4_payload(tuple(reversed(ti.dims)), group)
            qb += a
            sb += b
            weights += int(np.prod(ti.dims, dtype=np.int64))
            src += ti.nbytes
    bits = 8.0 * (qb + sb) / weights if weights else 0.0
    return {
        "layers": layers,
        "layer_suffixes": suffixes,
        "globals": globals_,
        "tensor_count": len(r.tensors),
        "weight_tensors": int(weights > 0),
        "missing": missing,
        "q8_source_bytes": src,
        "w4_qweight_bytes": qb,
        "w4_scale_bytes": sb,
        "w4_payload_bytes": qb + sb,
        "embed_fp16_bytes": embed_fp16,
        "bits_per_weight": round(bits, 5),
        "group": group,
    }


def pack_layer(r: GGUFReader, layer: int, out_dir: Path, group: int) -> dict:
    out_dir.mkdir(parents=True, exist_ok=True)
    records = []
    src = qb = sb = 0
    for name in sorted(n for n in r.tensors if n.startswith(f"blk.{layer}.")):
        ti = r.tensors[name]
        w = r.read_tensor(name)
        short = name.split(".", 2)[2]
        if len(ti.dims) == 1:
            np.save(out_dir / f"{short}.npy", w.astype(np.float32))
            records.append({"name": name, "kind": "fp32_npy", "shape": list(w.shape)})
            src += ti.nbytes
            continue
        if len(ti.dims) != 2:
            raise SystemExit(f"unsupported rank for {name}: {ti.dims}")
        k = w.shape[1]
        if k % group:
            raise SystemExit(f"{name}: K={k} not divisible by group={group}")
        w4 = W4Tensor.from_float(w, group)
        qbytes = pack_w4(w4.q)
        back = unpack_w4(qbytes, w4.q.shape[0], w4.q.shape[1])
        if not np.array_equal(back, w4.q):
            raise SystemExit(f"{name}: W4 nibble roundtrip failed")
        path = out_dir / f"{short}.w4.npz"
        np.savez_compressed(
            path,
            q=w4.q.astype(np.int8),
            scales=w4.scales.astype(np.float16),
            k=np.int64(w4.k),
            group=np.int64(group),
            source_tensor=np.array(name),
            source_shape=np.array(w.shape, dtype=np.int64),
        )
        a, b = w4.q.nbytes, w4.scales.nbytes
        qb += a
        sb += b
        src += ti.nbytes
        records.append(
            {
                "name": name,
                "kind": "w4_npz",
                "shape": list(w.shape),
                "qweight_bytes": int(a),
                "scale_bytes": int(b),
                "file": str(path),
            }
        )
    summary = {
        "layer": layer,
        "group": group,
        "tensors": len(records),
        "q8_source_bytes": src,
        "w4_qweight_bytes": qb,
        "w4_scale_bytes": sb,
        "w4_payload_bytes": qb + sb,
        "records": records,
    }
    (out_dir / "layer_manifest.json").write_text(
        json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    return summary


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--gguf", required=True)
    ap.add_argument("--group", type=int, default=128)
    ap.add_argument("--manifest", action="store_true")
    ap.add_argument("--pack-layer", type=int)
    ap.add_argument("--out", default="build/repro/hummingbird/m1/layer0")
    args = ap.parse_args()
    r = GGUFReader(args.gguf)
    if args.manifest:
        print(json.dumps(manifest(r, args.group), indent=2, ensure_ascii=False))
        return 0
    if args.pack_layer is not None:
        s = pack_layer(r, args.pack_layer, Path(args.out), args.group)
        print(json.dumps({k: v for k, v in s.items() if k != "records"}, indent=2))
        return 0
    ap.error("--manifest or --pack-layer is required")
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
