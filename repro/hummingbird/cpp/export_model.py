#!/usr/bin/env python3
"""Export the Hummingbird 8B W4 host model into the raw format read by hb_cpp.

Everything here reuses the existing host modules:

  * layer tensors come from `build/repro/hummingbird/m2/layerN/*.w4.npz`
    (already the `W4Tensor.from_float` q/scales produced by hb_model.py),
  * the lm_head is `output.weight` quantized once with
    `W4Tensor.from_float(..., 128)` in row chunks so the host never needs
    more than a few hundred MB,
  * the token embeddings and final norm are read from the Q8_0 GGUF through
    hb_gguf.GGUFReader, exactly like hb_full.run does,
  * the Python reference is one real `token_loop.run_decode` call.

Raw layout (little endian) is documented in README.md and written to
`format.json` next to the payload files.
"""

from __future__ import annotations

import argparse
import json
import struct
import sys
import time
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(ROOT / "repro" / "hummingbird" / "host"))
sys.path.insert(0, str(ROOT / "repro" / "hummingbird" / "baremetal"))

from hb_format import GROUP, W4Tensor, pack_w4, qwen3_8b  # noqa: E402
from hb_gguf import GGUFReader  # noqa: E402
from token_loop import run_decode  # noqa: E402

LAYER_MAGIC = b"HBW4L01\0"
LM_MAGIC = b"HBW4LM1\0"
EMB_MAGIC = b"HBW4EMB\0"
VERSION = 1

# Fixed tensor order: must match hb_cpp.cpp.
LAYER_ORDER = (
    "attn_q",
    "attn_k",
    "attn_v",
    "attn_output",
    "ffn_gate",
    "ffn_up",
    "ffn_down",
)
NORM_ORDER = ("attn_norm", "ffn_norm", "attn_q_norm", "attn_k_norm")

TOKENS = (151643, 151644)
LM_GROUP = GROUP
LM_CHUNK = 2048


def log(msg: str) -> None:
    print(msg, file=sys.stderr, flush=True)


def expected_layer_bytes(cfg) -> int:
    """Payload size of one layer file, used for `--reuse-layers`."""
    shapes = {
        "attn_q": (cfg.q_dim, cfg.hidden),
        "attn_k": (cfg.kv_dim, cfg.hidden),
        "attn_v": (cfg.kv_dim, cfg.hidden),
        "attn_output": (cfg.hidden, cfg.q_dim),
        "ffn_gate": (cfg.intermediate, cfg.hidden),
        "ffn_up": (cfg.intermediate, cfg.hidden),
        "ffn_down": (cfg.hidden, cfg.intermediate),
    }
    size = (
        8 + 7 * 4
    )  # magic + version/ntensors/hidden/head_dim/q_heads/kv_heads/reserved
    for name in LAYER_ORDER:
        n, k = shapes[name]
        kp = (k + GROUP - 1) // GROUP * GROUP
        size += 32  # per-tensor header
        size += n * kp // 2
        size += n * (kp // GROUP) * 2
    size += cfg.hidden * 4 * 2 + cfg.head_dim * 4 * 2
    return size


def write_layer(layer_dir: Path, out_path: Path, cfg) -> dict:
    t0 = time.perf_counter()
    nbytes = 0
    rows = []
    with out_path.open("wb") as f:
        f.write(LAYER_MAGIC)
        f.write(
            struct.pack(
                "<IIIIIII",
                VERSION,
                len(LAYER_ORDER),
                cfg.hidden,
                cfg.head_dim,
                cfg.q_heads,
                cfg.kv_heads,
                0,
            )
        )
        nbytes += 8 + 7 * 4
        for name in LAYER_ORDER:
            z = np.load(layer_dir / f"{name}.weight.w4.npz")
            q = z["q"]
            scales = z["scales"]
            k = int(z["k"])
            group = int(z["group"])
            n, kp = q.shape
            if group != GROUP or kp != (k + GROUP - 1) // GROUP * GROUP:
                raise SystemExit(f"{layer_dir}/{name}: unexpected k/kp/group")
            qb = pack_w4(q)
            sb = np.ascontiguousarray(scales, dtype="<f2").tobytes()
            f.write(struct.pack("<iiiiQQ", n, k, kp, group, len(qb), len(sb)))
            f.write(qb)
            f.write(sb)
            nbytes += 32 + len(qb) + len(sb)
            rows.append({"name": name, "n": n, "k": k, "kp": kp, "group": group})
            del q, scales, qb, sb
        for name in NORM_ORDER:
            w = np.load(layer_dir / f"{name}.weight.npy").astype("<f4")
            f.write(w.tobytes())
            nbytes += w.nbytes
            rows.append({"name": name, "n": int(w.size), "dtype": "f32"})
    return {
        "file": out_path.name,
        "bytes": nbytes,
        "seconds": round(time.perf_counter() - t0, 3),
        "tensors": rows,
    }


def export_lm_head(reader: GGUFReader, out_path: Path, cfg) -> dict:
    t0 = time.perf_counter()
    ti = reader.info("output.weight")
    n = int(ti.dims[1])
    k = int(ti.dims[0])
    kp = (k + LM_GROUP - 1) // LM_GROUP * LM_GROUP
    qbytes = n * kp // 2
    sbytes = n * (kp // LM_GROUP) * 2
    with out_path.open("wb") as f:
        f.write(LM_MAGIC)
        f.write(struct.pack("<IIIIIQQ", VERSION, n, k, kp, LM_GROUP, qbytes, sbytes))
        header_bytes = 8 + 20 + 16
        q_start = header_bytes
        s_start = q_start + qbytes
        row_q = kp // 2
        row_s = (kp // LM_GROUP) * 2
        # All packed nibbles first, then all scales (matches README/format.json).
        f.seek(s_start + sbytes - 1)
        f.write(b"\0")
        for start in range(0, n, LM_CHUNK):
            cnt = min(LM_CHUNK, n - start)
            w = reader.read_rows("output.weight", start, cnt)
            wt = W4Tensor.from_float(w, LM_GROUP)
            f.seek(q_start + start * row_q)
            f.write(pack_w4(wt.q))
            f.seek(s_start + start * row_s)
            f.write(np.ascontiguousarray(wt.scales, dtype="<f2").tobytes())
            del w, wt
            if (start // LM_CHUNK) % 10 == 0:
                log(f"  lm_head rows {start + cnt}/{n}")
    return {
        "file": out_path.name,
        "n": n,
        "k": k,
        "kp": kp,
        "group": LM_GROUP,
        "qbytes": qbytes,
        "sbytes": sbytes,
        "bytes": out_path.stat().st_size,
        "seconds": round(time.perf_counter() - t0, 3),
    }


def export_embeddings_and_norm(reader: GGUFReader, out_dir: Path, tokens) -> dict:
    t0 = time.perf_counter()
    rows = np.stack(
        [reader.read_row("token_embd.weight", int(t)).astype("<f4") for t in tokens]
    )
    emb_path = out_dir / "embed_tokens.bin"
    with emb_path.open("wb") as f:
        f.write(EMB_MAGIC)
        f.write(struct.pack("<II", len(tokens), rows.shape[1]))
        f.write(np.asarray(tokens, dtype="<i4").tobytes())
        f.write(rows.tobytes())
    final = reader.read_tensor("output_norm.weight").astype("<f4")
    (out_dir / "final_norm.f32").write_bytes(final.tobytes())
    return {
        "tokens": [int(t) for t in tokens],
        "hidden": int(rows.shape[1]),
        "embed_file": emb_path.name,
        "embed_bytes": emb_path.stat().st_size,
        "final_norm_file": "final_norm.f32",
        "final_norm_bytes": int(final.nbytes),
        "seconds": round(time.perf_counter() - t0, 3),
    }


def run_python_ref(
    layer_root: Path, reader: GGUFReader, cfg, out_dir: Path, tokens, ctx, layers
) -> dict:
    t0 = time.perf_counter()
    logits, cache, events = run_decode(
        layer_root, reader, tokens, cfg, ctx=ctx, layers=layers, lm_mode="w4"
    )
    seconds = time.perf_counter() - t0
    logits32 = np.ascontiguousarray(logits, dtype="<f4")
    np.savez(
        out_dir / "python_ref.npz",
        logits=logits32,
        tokens=np.asarray(tokens, dtype=np.int64),
        events_pos=np.asarray([e["pos"] for e in events], dtype=np.int32),
        events_layer=np.asarray([e["layer"] for e in events], dtype=np.int32),
        events_x_norm=np.asarray([e["x_norm"] for e in events], dtype=np.float64),
        events_kv_len=np.asarray([e["kv_len"] for e in events], dtype=np.int32),
        events_kv_appended=np.asarray(
            [e["kv_appended"] for e in events], dtype=np.int32
        ),
    )
    (out_dir / "python_ref_logits.bin").write_bytes(logits32.tobytes())

    def top5(v):
        idx = np.argsort(v)[-5:][::-1]
        return [[int(i), float(v[i])] for i in idx]

    report = {
        "layers": layers,
        "tokens": [int(t) for t in tokens],
        "ctx": ctx,
        "lm_head": "w4",
        "seconds": round(seconds, 3),
        "kv_len": int(cache.length),
        "kv_bytes": int(cache.nbytes()),
        "logits_finite": bool(np.isfinite(logits32).all()),
        "top5": [top5(v) for v in logits32],
        "checksum": [round(float(np.sum(v, dtype=np.float64)), 4) for v in logits32],
        "events": events,
    }
    (out_dir / "python_ref.json").write_text(
        json.dumps(report, indent=2), encoding="utf-8"
    )
    return report


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--m2", default=str(ROOT / "build/repro/hummingbird/m2"))
    ap.add_argument(
        "--gguf",
        default=str(ROOT / "build/qwen3-8b/dl/q8_0/Qwen3-8B-Q8_0.gguf"),
    )
    ap.add_argument(
        "--data", default=str(HERE.parents[2] / "build/repro/hummingbird/cpp/data")
    )
    ap.add_argument("--layers", type=int, default=36)
    ap.add_argument("--ctx", type=int, default=8)
    ap.add_argument("--tokens", default=",".join(str(t) for t in TOKENS))
    ap.add_argument("--reuse-layers", action="store_true")
    ap.add_argument("--skip-ref", action="store_true")
    ap.add_argument("--skip-lm", action="store_true")
    args = ap.parse_args()

    cfg = qwen3_8b()
    if args.layers != cfg.layers:
        raise SystemExit(f"this export is fixed at 36 layers, got {args.layers}")
    tokens = [int(t) for t in args.tokens.split(",") if t.strip()]
    m2 = Path(args.m2)
    data = Path(args.data)
    data.mkdir(parents=True, exist_ok=True)
    log(f"export -> {data}")

    t_all = time.perf_counter()
    exp_layer = expected_layer_bytes(cfg)
    layer_reports = []
    for li in range(args.layers):
        out_path = data / f"layer{li:02d}.bin"
        if (
            args.reuse_layers
            and out_path.exists()
            and out_path.stat().st_size == exp_layer
        ):
            log(f"layer {li:02d}: reuse {out_path.stat().st_size} bytes")
            layer_reports.append(
                {"file": out_path.name, "bytes": exp_layer, "reused": True}
            )
            continue
        rep = write_layer(m2 / f"layer{li}", out_path, cfg)
        if rep["bytes"] != exp_layer:
            raise SystemExit(
                f"layer {li}: wrote {rep['bytes']} bytes, expected {exp_layer}"
            )
        log(f"layer {li:02d}: {rep['bytes']} bytes in {rep['seconds']}s")
        layer_reports.append(rep)

    reader = GGUFReader(args.gguf)
    lm = None
    if not args.skip_lm:
        log("export lm_head (151936 rows, W4 g128)")
        lm = export_lm_head(reader, data / "lm_head.bin", cfg)
        log(f"lm_head: {lm['bytes']} bytes in {lm['seconds']}s")
    else:
        lm = {"file": "lm_head.bin", "bytes": (data / "lm_head.bin").stat().st_size}

    emb = export_embeddings_and_norm(reader, data, tokens)
    log(f"embeddings/final norm: {emb['embed_bytes']} bytes")

    ref = None
    if not args.skip_ref:
        log(f"python baremetal reference: {args.layers} layers x {len(tokens)} tokens")
        ref = run_python_ref(m2, reader, cfg, data, tokens, args.ctx, args.layers)
        log(f"python reference: {ref['seconds']}s")

    total = time.perf_counter() - t_all
    payload = sum(
        p.stat().st_size
        for p in data.iterdir()
        if p.suffix in (".bin", ".f32", ".npz", ".json")
    )
    fmt = {
        "version": VERSION,
        "config": {
            "name": cfg.name,
            "vocab": cfg.vocab,
            "hidden": cfg.hidden,
            "layers": cfg.layers,
            "q_heads": cfg.q_heads,
            "kv_heads": cfg.kv_heads,
            "head_dim": cfg.head_dim,
            "intermediate": cfg.intermediate,
            "rope_theta": cfg.rope_theta,
            "eps": cfg.eps,
            "group": GROUP,
            "tokens": tokens,
        },
        "byte_order": "little-endian",
        "layer_order": list(LAYER_ORDER),
        "norm_order": list(NORM_ORDER),
        "layer_file_header": (
            "magic[8] 'HBW4L01\\0'; u32 version, u32 ntensors, i32 hidden, "
            "i32 head_dim, i32 q_heads, i32 kv_heads, u32 reserved"
        ),
        "layer_tensor_record": (
            "i32 n, i32 k, i32 kp, i32 group, u64 qbytes, u64 sbytes; "
            "then qbytes packed nibbles (low nibble = even k), then sbytes fp16 scales"
        ),
        "layer_norms": "fp32 attn_norm[hidden], ffn_norm[hidden], q_norm[head_dim], k_norm[head_dim]",
        "lm_head_file": (
            "magic[8] 'HBW4LM1\\0'; u32 version, u32 n, u32 k, u32 kp, u32 group, "
            "u64 qbytes, u64 sbytes; packed nibbles; fp16 scales"
        ),
        "embed_file": (
            "magic[8] 'HBW4EMB\\0'; u32 count, u32 hidden; i32 token[count]; "
            "f32 row[count*hidden]"
        ),
        "layers": layer_reports,
        "lm_head": lm,
        "embeddings": emb,
        "python_ref": ref,
        "export_seconds": round(total, 3),
        "export_bytes": int(payload),
    }
    (data / "format.json").write_text(json.dumps(fmt, indent=2), encoding="utf-8")
    print(
        json.dumps(
            {
                "data": str(data),
                "layers": len(layer_reports),
                "lm_head_bytes": lm.get("bytes"),
                "export_bytes": int(payload),
                "export_seconds": round(total, 3),
                "python_ref_seconds": None if ref is None else ref["seconds"],
            },
            indent=2,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
