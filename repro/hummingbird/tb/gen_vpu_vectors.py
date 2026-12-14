#!/usr/bin/env python3
"""Deterministic vector generator for tb_vpu.sv (Hummingbird VPU lane).

Writes flat $readmemh files for the DOT and AXPY acceptance cases and models
the reference arithmetic exactly (unbounded Python integers, then checked to
fit in the 48-bit engine output).

  DOT : 16 rows.  tree[r] = sum_l x[r][l] * w[r][l]
        dot[r]          = tree[r] + acc[sel[r]]
        acc[sel[r]]    += tree[r]
        The ring is modelled across all 16 rows, so rows that reuse a slot
        carry the earlier contribution (rows 0 and 1 are the explicit
        two-segment case).
  AXPY: 8 vectors, yacc[l] += s[v] * w[v][l], acc_clear between vectors.

Usage (host has no usable python; use uv):
  uv run --frozen --no-sync --project hls4ml python \
      repro/hummingbird/tb/gen_vpu_vectors.py <outdir>
"""

import os
import random
import sys

LANES = 128
ACT_W = 24
W_W = 8
OUT_W = 48
NDOT = 16
NAXPY = 8

MASK24 = (1 << 24) - 1
MASK8 = (1 << 8) - 1
MASK48 = (1 << 48) - 1

# Ring accumulator slot per DOT row.  Rows 0 and 1 share slot 0 on purpose
# (two-segment accumulation); the rest walk the ring twice.
SEL = [0, 0, 1, 1, 2, 2, 3, 3, 0, 1, 2, 3, 0, 1, 2, 3]

# acc_clear before AXPY vector v?
CLR = [1, 0, 0, 0, 1, 0, 0, 0]

SEED = 20261128


def hexw(value, bits):
    return format(int(value) & ((1 << bits) - 1), "0%dx" % (bits // 4))


def write_words(path, words, per_line=LANES):
    with open(path, "w", encoding="ascii", newline="\n") as fh:
        for i in range(0, len(words), per_line):
            fh.write(" ".join(words[i : i + per_line]) + "\n")


def main():
    outdir = (
        sys.argv[1]
        if len(sys.argv) > 1
        else os.path.join("build", "repro", "hummingbird", "vpu", "vectors")
    )
    os.makedirs(outdir, exist_ok=True)
    rng = random.Random(SEED)

    lx = 1 << 20  # |x| <= 2^20
    dot_x, dot_w = [], []
    dot_tree, dot_exp = [], []
    acc = [0, 0, 0, 0]

    for r in range(NDOT):
        xrow, wrow = [], []
        for lane in range(LANES):
            xv = rng.randint(-lx, lx)
            wv = rng.randint(-128, 127)
            xrow.append(xv)
            wrow.append(wv)
        # deterministic corner lanes: full-scale operands and a zero weight
        xrow[0], wrow[0] = lx, -128
        xrow[1], wrow[1] = -lx, 127
        xrow[2], wrow[2] = lx, 127
        xrow[3], wrow[3] = 0, -128
        xrow[LANES - 1], wrow[LANES - 1] = -1, 0

        tree = sum(x * w for x, w in zip(xrow, wrow))
        sel = SEL[r]
        acc[sel] += tree
        dot_x.extend(xrow)
        dot_w.extend(wrow)
        dot_tree.append(tree)
        dot_exp.append(acc[sel])

    # Two-segment case must be visible in the reference data.
    assert dot_exp[1] == dot_tree[1] + dot_exp[0], "row 1 is not a 2nd segment"
    assert dot_exp[1] != dot_tree[1]

    ax_s, ax_w, ax_y, ax_clr = [], [], [], []
    yacc = [0] * LANES
    for v in range(NAXPY):
        sv = rng.randint(-(1 << 15), 1 << 15)
        if v == 0:
            sv = 1 << 15
        row = []
        for lane in range(LANES):
            wv = rng.randint(-128, 127)
            row.append(wv)
        row[0], row[1] = -128, 127
        row[LANES - 1] = 0
        if CLR[v]:
            yacc = [0] * LANES
        for lane in range(LANES):
            yacc[lane] += sv * row[lane]
        ax_s.append(sv)
        ax_w.extend(row)
        ax_y.extend(yacc)
        ax_clr.append(CLR[v])

    # 48-bit exactness check
    worst = max(
        max(abs(v) for v in dot_exp),
        max(abs(v) for v in dot_tree),
        max(abs(v) for v in ax_y),
    )
    assert worst < (1 << 47), "value does not fit a signed 48-bit result"

    write_words(os.path.join(outdir, "vpu_dot_x.hex"), [hexw(v, ACT_W) for v in dot_x])
    write_words(os.path.join(outdir, "vpu_dot_w.hex"), [hexw(v, W_W) for v in dot_w])
    write_words(
        os.path.join(outdir, "vpu_dot_sel.hex"),
        [hexw(v, 2) for v in SEL],
        per_line=NDOT,
    )
    write_words(
        os.path.join(outdir, "vpu_dot_tree.hex"),
        [hexw(v, OUT_W) for v in dot_tree],
        per_line=NDOT,
    )
    write_words(
        os.path.join(outdir, "vpu_dot_exp.hex"),
        [hexw(v, OUT_W) for v in dot_exp],
        per_line=NDOT,
    )
    write_words(
        os.path.join(outdir, "vpu_axpy_s.hex"),
        [hexw(v, ACT_W) for v in ax_s],
        per_line=NAXPY,
    )
    write_words(
        os.path.join(outdir, "vpu_axpy_clr.hex"),
        [hexw(v, 1) for v in ax_clr],
        per_line=NAXPY,
    )
    write_words(os.path.join(outdir, "vpu_axpy_w.hex"), [hexw(v, W_W) for v in ax_w])
    write_words(
        os.path.join(outdir, "vpu_axpy_exp.hex"), [hexw(v, OUT_W) for v in ax_y]
    )

    print("VPU_VECTORS outdir=%s" % outdir)
    print(
        "VPU_VECTORS dot_rows=%d dot_values=%d axpy_vecs=%d axpy_values=%d"
        % (NDOT, len(dot_exp), NAXPY, len(ax_y))
    )
    print("VPU_VECTORS max_abs=%d (limit %d)" % (worst, (1 << 47) - 1))
    print(
        "VPU_VECTORS two_segment row0=%d row1=%d row1_tree=%d"
        % (dot_exp[0], dot_exp[1], dot_tree[1])
    )


if __name__ == "__main__":
    main()
