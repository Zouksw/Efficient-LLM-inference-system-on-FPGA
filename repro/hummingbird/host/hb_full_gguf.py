#!/usr/bin/env python3
"""M2 smoke: run 36 real layers by quantizing each GGUF layer to W4 on the fly.

The layer-by-layer W4 files are useful for repeated runs, but packing all 36
takes a long time. This entry point patches hb_full.load_layer_w4 so `run`
still sees the same interface, while each real Q8_0 layer is read from the
GGUF, RTN-quantized to W4 g128, and materialized for the BLAS reference.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import hb_full
from hb_format import W4Tensor
from hb_gguf import GGUFReader
from hb_model import layer_suffixes


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument(
        "--gguf", default=r"F:\FPGA\build\qwen3-8b\dl\q8_0\Qwen3-8B-Q8_0.gguf"
    )
    ap.add_argument("--tokens", default="151643")
    ap.add_argument("--ctx", type=int, default=8)
    ap.add_argument("--layers", type=int, default=36)
    ap.add_argument("--group", type=int, default=128)
    ap.add_argument(
        "--out", default=r"F:\FPGA\build\repro\hummingbird\m2\logits_gguf.npz"
    )
    args = ap.parse_args()

    r = GGUFReader(args.gguf)
    suffixes = layer_suffixes(r)

    def load_gguf_w4(_root, layer: int):
        w = {}
        for suffix in suffixes:
            name = f"blk.{layer}.{suffix}"
            t = r.read_tensor(name)
            key = suffix[:-7] if suffix.endswith(".weight") else suffix
            if t.ndim == 2:
                w[key] = W4Tensor.from_float(t, args.group)
            else:
                w[key] = t.astype("float32")
        return w

    hb_full.load_layer_w4 = load_gguf_w4
    sys.argv = [
        sys.argv[0],
        "--gguf",
        args.gguf,
        "--tokens",
        args.tokens,
        "--ctx",
        str(args.ctx),
        "--layers",
        str(args.layers),
        "--out",
        args.out,
        "--ref",
    ]
    print(
        json.dumps(
            {
                "on_the_fly_w4": True,
                "layers": args.layers,
                "tokens": args.tokens,
                "ctx": args.ctx,
                "suffixes": suffixes,
            },
            ensure_ascii=False,
        )
    )
    return hb_full.main()


if __name__ == "__main__":
    raise SystemExit(main())
