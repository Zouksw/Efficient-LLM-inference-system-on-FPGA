"""Compare the RTL QK-Norm output (qk_out.hex) against the fp16 emulation (qk_exp.hex).

The RTL computes, per element (dim 128, preShift = 0):
  t = fp16(x); s = fp16(t*t); acc = fp16 sum of 128 s; q = fp16(acc * 2^-7)
  r = fp16(rsqrt(q)); y = fp16(fp16(x*r) * w)      (no epsilon term in the RTL)

preShift is 0 because the fp16 multiplier flushes any product below 2^-14: with the
legacy preShift = 3 the squares were divided by 64 and only the largest two of the
128 terms survived. The 2^-7 post-scale is what turns the raw sum into the mean.

Element-wise differences come from the IP's internal rsqrt rounding and from the
multiplier rounding order, so the gate is a relative error plus an absolute floor.
"""

import sys
from pathlib import Path

import numpy as np

SIM = Path(__file__).resolve().parents[3] / "build" / "qwen3-8b" / "sim_qknorm_zcu102"
REL_TOL = 5e-3
ABS_TOL = 2e-3


def load(name):
    p = SIM / name
    if not p.exists():
        print(f"MISSING {p}")
        sys.exit(2)
    return np.array(
        [int(line, 16) for line in p.read_text().split()], dtype=np.uint16
    ).view(np.float16)


def main():
    got = load("qk_out.hex").astype(np.float32)
    exp = load("qk_exp.hex").astype(np.float32)
    if got.size != exp.size:
        print(f"QKNORM_REAL_FAIL size got={got.size} exp={exp.size}")
        return 1

    diff = np.abs(got - exp)
    denom = np.maximum(np.abs(exp), np.float32(1e-6))
    rel = diff / denom
    ok = (rel <= REL_TOL) | (diff <= ABS_TOL)

    finite = np.isfinite(got).all()
    print(
        f"n={got.size} finite={finite} max_abs={diff.max():.6g} max_rel={rel.max():.6g} "
        f"fail={int((~ok).sum())}"
    )
    if not ok.all():
        idx = np.flatnonzero(~ok)[:8]
        for i in idx:
            print(f"  [{i}] got={got[i]:.6g} exp={exp[i]:.6g} rel={rel[i]:.3g}")
    if ok.all() and finite:
        print("QKNORM_REAL_NUMERIC_OK")
        return 0
    print("QKNORM_REAL_FAIL")
    return 1


if __name__ == "__main__":
    sys.exit(main())
