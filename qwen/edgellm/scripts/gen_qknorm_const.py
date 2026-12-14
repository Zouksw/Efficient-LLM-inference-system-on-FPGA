#!/usr/bin/env python3
"""Constant-vector QK-Norm stimulus.

With every x equal to c and every weight equal to w, the true RMSNorm output is
y = c * rsqrt(mean(c^2)) * w = c * (1/|c|) * w = w  (for c > 0).
So the expected value is a single fp16 number, which makes the accumulator
scaling factor directly readable from the RTL dump without any internal probe.

k = log2Up(dim)/2 = 3 -> raw sum = 128*c^2/64 = 2*c^2, times 0.5 -> c^2, r = 1/c
k = 4 (the suspected defect) -> raw = 128*c^2/256 = c^2/2, times 0.5 -> c^2/4,
    r = 2/c, y = 2*w.
"""

import argparse
import struct
from pathlib import Path

DIM = 128


def f16(x: float) -> int:
    return struct.unpack("<H", struct.pack("<e", x))[0]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--x", type=float, default=1.0)
    ap.add_argument("--w", type=float, default=1.0)
    ap.add_argument("--dir", default="F:/FPGA/build/qwen3-8b/sim_qknorm_zcu102")
    args = ap.parse_args()

    d = Path(args.dir)
    x = f16(args.x)
    w = f16(args.w)
    # True output is exactly w for constant positive x.
    exp = w

    (d / "qk_x.hex").write_text("".join(f"{x:04x}\n" for _ in range(DIM)))
    (d / "qk_w.hex").write_text("".join(f"{w:04x}\n" for _ in range(DIM)))
    (d / "qk_exp.hex").write_text("".join(f"{exp:04x}\n" for _ in range(DIM)))
    print(
        f"QKCONST_VECTORS c={args.x} w={args.w} x_hex={x:04x} w_hex={w:04x} exp_hex={exp:04x}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
