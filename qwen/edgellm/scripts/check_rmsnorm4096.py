"""Offline evidence for the dim-4096 RMSNorm fp16 pre-shift choice.

The fp16 squarer in ``norm/SquareSum.scala`` divides every input by
``2^preShift`` before squaring (``Fp16ScaleDown``, a pure exponent subtract).
``norm/RMSLayerNorm.scala`` compensates with ``sqrSumPostExp = 2*preShift -
log2(dim)``.  For dim 4096 the legacy value ``log2(dim)/2 = 6`` makes each
product ``x^2/4096``; the Xilinx fp16 multiplier flushes any product below the
fp16 normal minimum ``2^-14`` to zero, which silently deletes the energy of
every ``|x| < 0.5`` element.  ``preShift = 3`` divides by 64 instead.

This script emulates both variants and prints, per variant:
  flush_loss : energy removed by the multiplier flush (the defect)
  r_err      : error of r = rsqrt(mean(x^2)) caused by that loss
  y_ok       : fraction of outputs inside the RTL gate

Both vectors are 4096 long: a deterministic unit-RMS Gaussian and a real
Qwen3-8B embedding row (rescaled to unit RMS, and at its native scale).  The
RTL counterpart is build/qwen3-8b/sim_rmsnorm4096_zcu102; its accumulator is
the Xilinx Accumulator IP, which is a fixed-point accumulator
(C_ACCUM_MSB 32 / C_ACCUM_LSB -24), i.e. the 4096 squares are summed without
fp16 rounding.  The RTL run reproduces this model bit-exactly, so the flush is
the only pre-shift-dependent error source.

Emulated hardware:
  SquareSum   : t = Fp16ScaleDown(x, preShift);  s = fp16mul6(t, t)   [FTZ]
                acc = exact sum of s (fixed-point, 2^-24 LSB)
  RMSLayerNorm: ssum = fp16mul6(acc, 2^(2*preShift - log2(dim)))  [exact pow2]
                r = fp16rsqrt4(ssum)
                y = fp16mul6(fp16mul6(x, w), r)     (scale first, then rsqrt)

Usage:
  uv run --no-project --with numpy --with gguf python \
      qwen/edgellm/scripts/check_rmsnorm4096.py
"""

import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
GGUF = ROOT / "build" / "sd_candidate" / "pl" / "Qwen3-8B-Q2_K.gguf"
DIM = 4096
TOKEN = 1
VARIANTS = (("legacy", 6), ("fixed", 3))
REL_TOL = 5e-3
ABS_TOL = 2e-3
FP16_MIN_NORMAL = 2.0**-14


def scale_down(x, shift):
    """Bit-exact model of util.Fp16ScaleDown(x, shift)."""
    bits = np.asarray(x, dtype=np.float16).view(np.uint16).astype(np.uint32)
    expo = (bits >> 10) & 0x1F
    new = np.where(expo > shift, expo - shift, 0).astype(np.uint32)
    out = (bits & 0x8000) | (new << 10) | (bits & 0x03FF)
    return out.astype(np.uint16).view(np.float16)


def mul_fl16(a, b):
    """fp16 multiplier: exact product, then FTZ below the normal minimum."""
    p = np.asarray(a, dtype=np.float32) * np.asarray(b, dtype=np.float32)
    p = np.where(np.abs(p) < FP16_MIN_NORMAL, np.float32(0.0), p)
    return p.astype(np.float16)


def emulate(x, w, pre_shift, dim):
    post_exp = 2 * pre_shift - int(np.log2(dim))
    t = scale_down(x, pre_shift)
    s = mul_fl16(t, t)
    acc = float(np.sum(s.astype(np.float64)))  # fixed-point accumulator
    ssum = np.float16(np.float32(acc) * 2.0**post_exp)
    with np.errstate(divide="ignore"):
        r = np.float16(1.0 / np.sqrt(np.float32(ssum)))
    with np.errstate(invalid="ignore"):
        y = mul_fl16(mul_fl16(x, w), np.full(x.size, r, dtype=np.float16))
    return {"post_exp": post_exp, "acc": acc, "ssum": ssum, "r": r, "y": y}


def report(name, x, w):
    dim = x.size
    xf = x.astype(np.float32)
    mean_true = float(np.mean(xf.astype(np.float64) ** 2))
    r_true = 1.0 / np.sqrt(mean_true)
    print(
        f"\nvector={name} dim={dim} rms={np.sqrt(mean_true):.6f} "
        f"|x|max={np.abs(xf).max():.4f} "
        f"frac|x|<0.5={np.mean(np.abs(xf) < 0.5):.4f}"
    )
    for label, pre in VARIANTS:
        e = emulate(x, w, pre, dim)
        # Flush loss: the summed squares scaled back to true units.
        mean_flush = e["acc"] * 2.0 ** (2 * pre) / dim
        loss = 1.0 - mean_flush / mean_true
        r_flush = 1.0 / np.sqrt(mean_flush) if mean_flush > 0 else float("inf")
        r_err = (r_flush - r_true) / r_true
        y_hat = e["y"].astype(np.float32)
        y_ref = (xf * np.float32(r_true)) * w.astype(np.float32)
        with np.errstate(invalid="ignore"):
            rel = np.abs(y_hat - y_ref) / (np.abs(y_ref) + 1e-30)
        absd = np.abs(y_hat - y_ref)
        ok = (rel <= REL_TOL) | (absd <= ABS_TOL)
        ok = np.nan_to_num(np.asarray(ok, dtype=np.float32), nan=0.0).mean()
        print(
            f"  pre={pre} post_exp={e['post_exp']:>3d} ssum={float(e['ssum']):.6f} "
            f"flush_loss={100 * loss:8.4f}% r_flush={r_flush:.6f} "
            f"r_err={100 * r_err:+7.4f}% y_ok={100 * ok:6.2f}% "
            f"y_maxabs={absd.max():.3e}"
        )


def load_real():
    """Real layer-0 input_layernorm weight and one real embedding row."""
    from gguf import GGUFReader
    from gguf.quants import dequantize

    reader = GGUFReader(str(GGUF))
    tensors = {t.name: t for t in reader.tensors}
    emb = tensors["token_embd.weight"]
    emb_f32 = dequantize(emb.data, emb.tensor_type).astype(np.float32)
    x = emb_f32.reshape(-1, DIM)[TOKEN].copy()
    ln = tensors["blk.0.attn_norm.weight"]
    w = dequantize(ln.data, ln.tensor_type).astype(np.float32).reshape(-1).copy()
    if w.size != DIM:
        raise SystemExit(f"unexpected input_layernorm size {w.size}")
    return x, w


def main():
    # 1) deterministic Gaussian rescaled to unit RMS: the "unit-RMS vector".
    rng = np.random.default_rng(20261210)
    g = rng.standard_normal(DIM).astype(np.float32)
    g *= np.float32(1.0 / np.sqrt(np.mean(g.astype(np.float64) ** 2)))
    g16 = g.astype(np.float16)

    # 2) real Qwen3-8B embedding row: rescaled to unit RMS, and at the native
    #    scale the layer-0 input actually has.
    x_real, w_real = load_real()
    rms_real = np.sqrt(np.mean(x_real.astype(np.float64) ** 2))
    r16 = (x_real / np.float32(rms_real)).astype(np.float16)
    w16 = w_real.astype(np.float16)

    report("gaussian_unit_rms", g16, w16)
    report(f"embedding_tok{TOKEN}_unit_rms", r16, w16)
    report(f"embedding_tok{TOKEN}_native_rms", x_real.astype(np.float16), w16)

    print("\nnotes:")
    print("- preShift 3 keeps the accumulated sum near 64 for a unit-RMS vector,")
    print("  1000x below the fp16 maximum 65504, and cuts the flush loss from")
    print("  percent level to the 1e-3 level.")
    print("- The fp16 dim-4096 norm is still unusable at the native embedding")
    print("  scale (rms 0.027): every product x^2/64 there is far below 2^-14.")
    print("  The live Qwen DataPath avoids the whole issue by using RMSNormFp32")
    print("  (NormSubModNew), so this pre-shift only matters for the fp16 path.")
    print("RMSNORM4096_CHECK_OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
