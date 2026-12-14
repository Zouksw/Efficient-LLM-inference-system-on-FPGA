"""Check the dim-4096 RMSNorm RTL dump against the fp16 expectation.

Reads build/qwen3-8b/sim_rmsnorm4096_zcu102/rn_out.hex (RTL, one 16-bit hex
word per beat, written by tb_rmsnorm4096.v) and rn_exp.hex (bit-exact fp16
emulation of SquareSum preShift 3 + RMSLayerNorm, written by
gen_rmsnorm4096_vectors.py).

Gate, identical to the QK-Norm test:
    ok = rel <= 5e-3 | abs <= 2e-3

Prints RMSNORM4096_NUMERIC_OK or RMSNORM4096_NUMERIC_FAIL.

Usage:
  uv run --no-project --with numpy python \
      qwen/edgellm/scripts/check_rmsnorm4096_rtl.py
"""

import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
SIM = ROOT / "build" / "qwen3-8b" / "sim_rmsnorm4096_zcu102"
REL_TOL = 5e-3
ABS_TOL = 2e-3


def load(name):
    path = SIM / name
    if not path.exists():
        raise SystemExit(f"missing {path}")
    words = [int(line, 16) for line in path.read_text().split()]
    return np.array(words, dtype=np.uint16).view(np.float16)


def main():
    rtl = load("rn_out.hex")
    exp = load("rn_exp.hex")
    if rtl.size != exp.size:
        raise SystemExit(f"beat count mismatch rtl={rtl.size} exp={exp.size}")

    r = rtl.astype(np.float32)
    e = exp.astype(np.float32)
    rel = np.abs(r - e) / (np.abs(e) + 1e-30)
    absd = np.abs(r - e)
    ok = (rel <= REL_TOL) | (absd <= ABS_TOL)
    bad = int(np.count_nonzero(~ok))

    print(
        f"RMSNORM4096_RTL beats={rtl.size} rtl={rtl[:4].tolist()} exp={exp[:4].tolist()}"
    )
    print(
        f"RMSNORM4096_RTL max_rel={rel.max():.3e} max_abs={absd.max():.3e} "
        f"mean_abs={absd.mean():.3e} bit_exact={int(np.count_nonzero(absd == 0))}/{rtl.size} "
        f"gate_fail={bad}"
    )

    ssum_path = SIM / "rn_ssum.hex"
    if ssum_path.exists():
        words = [int(line, 16) for line in ssum_path.read_text().split()]
        if words:
            ssum = np.array(words, dtype=np.uint16).view(np.float16)[0]
            acc = float(ssum) * 2.0**6  # preShift 3: raw sum, before the 2^-6 scale
            print(
                f"RMSNORM4096_RTL sum={float(ssum):.6f} (scaled) "
                f"raw_sum={acc:.4f} dim={rtl.size} mean={acc / rtl.size:.6f}"
            )

    if bad == 0:
        print("RMSNORM4096_NUMERIC_OK")
        return 0
    print("RMSNORM4096_NUMERIC_FAIL")
    return 1


if __name__ == "__main__":
    sys.exit(main())
