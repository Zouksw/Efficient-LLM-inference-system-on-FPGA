"""Generate the dim-4096 RMSNorm RTL test vectors and the fp16 expectation.

x : one real Qwen3-8B embedding row (token 1), rescaled to unit RMS
w : the real blk.0.attn_norm.weight (layer-0 input_layernorm, 4096 fp16)
y : x*w*rsqrt(mean(x^2)), emulated bit-exactly the way the RTL computes it

The vector is rescaled to unit RMS on purpose: that is the regime the fp16
pre-shift is calibrated for (see check_rmsnorm4096.py; at the native embedding
rms 0.027 even preShift 3 loses most of the energy).

Emulation of the RTL (SquareSum preShift 3 + RMSLayerNorm):
  SquareSum   : t = Fp16ScaleDown(x, 3); s = fp16(t*t) with FTZ at 2^-14;
                acc = exact sum of the 4096 squares (the Accumulator IP is
                fixed point: C_ACCUM_MSB 32 / C_ACCUM_LSB -24)   = sum/64
  RMSLayerNorm: ssum = fp16(acc * 2^-6)            -> mean(x^2)
                r = fp16rsqrt4(ssum)
                y = fp16(fp16(x * w) * r)         (scale first, then rsqrt)

The RTL run reproduces this expectation bit-exactly (4096/4096 beats).

Writes into build/qwen3-8b/sim_rmsnorm4096_zcu102/:
  rn_x.hex rn_w.hex rn_exp.hex

Usage:
  uv run --no-project --with numpy --with gguf python \
      qwen/edgellm/scripts/gen_rmsnorm4096_vectors.py
"""

import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
GGUF = ROOT / "build" / "sd_candidate" / "pl" / "Qwen3-8B-Q2_K.gguf"
OUT = ROOT / "build" / "qwen3-8b" / "sim_rmsnorm4096_zcu102"
DIM = 4096
TOKEN = 1
PRE_SHIFT = 3
FP16_MIN_NORMAL = 2.0**-14


def scale_down(x, shift):
    bits = np.asarray(x, dtype=np.float16).view(np.uint16).astype(np.uint32)
    expo = (bits >> 10) & 0x1F
    new = np.where(expo > shift, expo - shift, 0).astype(np.uint32)
    out = (bits & 0x8000) | (new << 10) | (bits & 0x03FF)
    return out.astype(np.uint16).view(np.float16)


def mul_fl16(a, b):
    p = np.asarray(a, dtype=np.float32) * np.asarray(b, dtype=np.float32)
    p = np.where(np.abs(p) < FP16_MIN_NORMAL, np.float32(0.0), p)
    return p.astype(np.float16)


def main():
    from gguf import GGUFReader
    from gguf.quants import dequantize

    reader = GGUFReader(str(GGUF))
    tensors = {t.name: t for t in reader.tensors}
    emb = tensors["token_embd.weight"]
    x_raw = (
        dequantize(emb.data, emb.tensor_type)
        .astype(np.float32)
        .reshape(-1, DIM)[TOKEN]
        .copy()
    )
    ln = tensors["blk.0.attn_norm.weight"]
    w = dequantize(ln.data, ln.tensor_type).astype(np.float32).reshape(-1).copy()
    if w.size != DIM or x_raw.size != DIM:
        raise SystemExit(f"unexpected sizes x={x_raw.size} w={w.size}")

    rms_raw = float(np.sqrt(np.mean(x_raw.astype(np.float64) ** 2)))
    x = (x_raw / np.float32(rms_raw)).astype(np.float16)
    w16 = w.astype(np.float16)

    t = scale_down(x, PRE_SHIFT)
    s = mul_fl16(t, t)
    acc = float(np.sum(s.astype(np.float64)))  # fixed-point accumulator
    ssum = np.float16(np.float32(acc) * 2.0 ** (2 * PRE_SHIFT - int(np.log2(DIM))))
    r = np.float16(1.0 / np.sqrt(np.float32(ssum)))
    y = mul_fl16(mul_fl16(x, w16), np.full(DIM, r, dtype=np.float16))

    OUT.mkdir(parents=True, exist_ok=True)
    for name, vec in (("rn_x.hex", x), ("rn_w.hex", w16), ("rn_exp.hex", y)):
        (OUT / name).write_text(
            "\n".join(f"{v:04x}" for v in vec.view(np.uint16)) + "\n"
        )

    mean_true = float(np.mean(x.astype(np.float32).astype(np.float64) ** 2))
    print(
        f"RMSNORM4096_VECTORS token={TOKEN} dim={DIM} preShift={PRE_SHIFT} "
        f"rms_raw={rms_raw:.6f} scale=1/{rms_raw:.4f}"
    )
    print(
        f"x[0:4]={x[:4].tolist()} |x|max={float(np.abs(x.astype(np.float32)).max()):.4f}"
    )
    print(
        f"w[0:4]={w16[:4].tolist()} mean(x^2)={mean_true:.6f} "
        f"ssum={float(ssum):.6f} r={float(r):.6f} r_exact={1 / np.sqrt(mean_true):.6f}"
    )
    print(
        f"y[0:4]={y[:4].tolist()} |y|max={float(np.abs(y.astype(np.float32)).max()):.4f}"
    )
    print("RMSNORM4096_VECTORS_OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
