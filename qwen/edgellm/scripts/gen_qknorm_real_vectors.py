"""Generate real-weight QK-Norm vectors and the fp16-emulated expectation.

x  = one 128-element slice of a real token embedding row (GGUF)
w  = the packed attn_q_norm weight for layer 0 / core 0, read from qwen_core0.bin
y  = x * rsqrt(mean(x^2)) * w, emulated in fp16 the way SquareSum/RMSLayerNorm do it

Emulation of the RTL:
  SquareSum: t = fp16(x / 8); s = fp16(t*t); acc = fp16 sequential sum of 128 s;
             sqrSum = fp16(acc * 0.5)            [sqrSumNeedScale is true for dim 128]
  norm:      r = fp16(rsqrt(sqrSum))             -> mean(x^2) recovered exactly, no eps
  output:    y = fp16(fp16(x * r) * w)
"""

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
PACK = ROOT / "build" / "qwen3-8b" / "pack"
GGUF = ROOT / "build" / "sd_candidate" / "pl" / "Qwen3-8B-Q2_K.gguf"
OUT = ROOT / "build" / "qwen3-8b" / "sim_qknorm_zcu102"
TOKEN = 1
HEAD = 0
ATTR_QNORM_OFF = 4096 + 8192  # layer 0 base + attnQNormW


def f16(a):
    return np.asarray(a, dtype=np.float16)


def main():
    from gguf import GGUFReader
    from gguf.quants import dequantize

    reader = GGUFReader(str(GGUF))
    emb = next(t for t in reader.tensors if t.name == "token_embd.weight")
    emb_f32 = dequantize(emb.data, emb.tensor_type).astype(np.float32).reshape(-1, 4096)
    x = f16(emb_f32[TOKEN, HEAD * 128 : (HEAD + 1) * 128])

    img = (PACK / "qwen_core0.bin").read_bytes()
    w = np.frombuffer(img[ATTR_QNORM_OFF : ATTR_QNORM_OFF + 256], dtype="<f2").copy()

    t = f16(x.astype(np.float32) / 8.0)
    s = f16(t.astype(np.float32) * t.astype(np.float32))
    acc = np.float16(0)
    for v in s:
        acc = np.float16(acc + v)
    sqr_sum = np.float16(acc * np.float16(0.5))
    r = np.float16(1.0 / np.sqrt(np.float32(sqr_sum)))  # rsqrt on a positive fp16
    y = f16(
        f16(x.astype(np.float32) * np.float32(r)).astype(np.float32)
        * w.astype(np.float32)
    )

    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "qk_x.hex").write_text(
        "\n".join(f"{v:04x}" for v in x.view(np.uint16)) + "\n"
    )
    (OUT / "qk_w.hex").write_text(
        "\n".join(f"{v:04x}" for v in w.view(np.uint16)) + "\n"
    )
    (OUT / "qk_exp.hex").write_text(
        "\n".join(f"{v:04x}" for v in y.view(np.uint16)) + "\n"
    )

    mean_ref = float(np.mean(x.astype(np.float32) ** 2))
    print(f"QKREAL_VECTORS token={TOKEN} head={HEAD}")
    print(
        f"x[0:4]={x[:4].tolist()} |x|max={float(np.abs(x.astype(np.float32)).max()):.4f}"
    )
    print(
        f"w[0:4]={w[:4].tolist()} mean(x^2)={mean_ref:.6f} sqrSum={float(sqr_sum):.6f} r={float(r):.6f}"
    )
    print(
        f"y[0:4]={y[:4].tolist()} |y|max={float(np.abs(y.astype(np.float32)).max()):.4f}"
    )
    print("QKREAL_VECTORS_OK")


if __name__ == "__main__":
    sys.exit(main())
