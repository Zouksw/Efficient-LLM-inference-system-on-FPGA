"""Probe Qwen3-8B GGUF layer-0 tensors and verify real dequantization.

Run:
  uv run --no-project --with gguf python qwen/edgellm/scripts/gguf_layer0_probe.py
"""

import sys

import numpy as np
import gguf
from gguf.quants import dequantize

PATH = r"F:\FPGA\build\sd_candidate\pl\Qwen3-8B-Q2_K.gguf"

NAMES = [
    "token_embd.weight",
    "blk.0.attn_norm.weight",
    "blk.0.attn_q.weight",
    "blk.0.attn_k.weight",
    "blk.0.attn_v.weight",
    "blk.0.attn_output.weight",
    "blk.0.attn_q_norm.weight",
    "blk.0.attn_k_norm.weight",
    "blk.0.ffn_norm.weight",
    "blk.0.ffn_gate.weight",
    "blk.0.ffn_up.weight",
    "blk.0.ffn_down.weight",
]


def main() -> int:
    reader = gguf.GGUFReader(PATH)
    by_name = {t.name: t for t in reader.tensors}
    print(f"GGUF tensors: {len(reader.tensors)}")

    for name in NAMES:
        t = by_name.get(name)
        if t is None:
            print(f"MISSING {name}")
            return 1
        tt = t.tensor_type
        if tt.name in ("F32", "F16"):
            data = np.asarray(t.data, dtype=np.float32)
        else:
            data = dequantize(t.data, tt)
        data = np.asarray(data, dtype=np.float32)
        print(
            f"{name:28s} type={tt.name:6s} shape={tuple(t.shape)} n={data.size} "
            f"min={data.min():+.5f} max={data.max():+.5f} "
            f"mean={data.mean():+.6f} std={data.std():.6f}"
        )

    print("GGUF_LAYER0_PROBE_OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
