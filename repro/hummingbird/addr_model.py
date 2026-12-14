#!/usr/bin/env python3
"""L1 model of Hummingbird's column-aligned 4-port DDR access.

This reproduces the *addressing mechanism* from Fig. 9A of arXiv:2507.03308v2,
not the board's real DDR geometry or bandwidth.  Paper's illustrative 32-bit
byte-address fields (MSB..LSB):

    Row[31:16] | Bank[16:14] | Col[14:7] | BG[7:6] | Col[6:3] | Byte[3:0]

The model compares two ways for four AXI ports to read one 1 MiB weight matrix:

  naive          each port owns a contiguous quarter of the matrix
  column_aligned four ports read four interleaved slices of the same row/bank,
                 with the command base aligned to a column group

It counts row/bank transitions per 32-byte AXI beat.  A transition is a proxy
for a DDR activate/precharge or bank conflict; it is NOT a measured bandwidth.
"""

import argparse
import json
from dataclasses import dataclass


@dataclass(frozen=True)
class Addr:
    row: int
    bank: int
    col: int
    bg: int


def decode(addr: int) -> Addr:
    """Decode the paper's illustrative 32-bit mapping."""
    row = (addr >> 16) & 0xFFFF
    bank = (addr >> 14) & 0x7
    col = ((addr >> 7) & 0xFF) | (((addr >> 3) & 0xF) << 8)
    bg = (addr >> 6) & 0x3
    return Addr(row=row, bank=bank, col=col, bg=bg)


def beats_per_command(btt: int) -> int:
    """32-byte AXI beats in one command; BTT is the whole 4-port command."""
    return max(1, btt // 32)


def trace_naive(base: int, size: int, btt: int, ports: int = 4):
    """Each port reads one contiguous quarter; the four ports advance in lockstep."""
    quarter = size // ports
    per_port = max(32, btt // ports // 32 * 32)
    out = []
    for cmd in range(0, quarter, per_port):
        for j in range(0, per_port, 32):
            for port in range(ports):
                addr = base + port * quarter + cmd + j
                if addr < base + size:
                    out.append((port, addr, cmd))
    return out


def trace_column_aligned(
    base: int, size: int, btt: int, ports: int = 4, column_group: int = 4096
):
    """Four ports read four column slices of the same row/bank per command."""
    per_port = max(32, btt // ports // 32 * 32)
    command = ports * per_port
    out = []
    for cmd in range(0, size, command):
        for j in range(0, per_port, 32):
            for port in range(ports):
                addr = base + cmd + port * per_port + j
                if addr < base + size:
                    out.append((port, addr, cmd))
    return out


def count_transitions(trace):
    """Metric in true issue order, plus how often all 4 ports share row/bank."""
    prev = None
    global_changes = 0
    groups = {}
    for port, a, cmd in trace:
        d = decode(a)
        key = (d.row, d.bank)
        if prev is not None and key != prev:
            global_changes += 1
        prev = key
        groups.setdefault(cmd, []).append(key)

    shared = 0
    for keys in groups.values():
        if len(set(keys)) == 1:
            shared += 1
    return global_changes, shared, len(groups)


def run(size_mib: int, sweep):
    size = size_mib << 20
    base = 0x10000000  # arbitrary, aligned
    rows = []
    for btt in sweep:
        n = trace_naive(base, size, btt)
        c = trace_column_aligned(base, size, btt)
        ng, ns, nc = count_transitions(n)
        cg, cs, cc = count_transitions(c)
        mb = size / (1 << 20)
        rows.append(
            dict(
                btt=btt,
                naive_global_transitions=ng,
                naive_shared_commands=ns,
                naive_commands=nc,
                naive_per_mb=ng / mb,
                column_global_transitions=cg,
                column_shared_commands=cs,
                column_commands=cc,
                column_per_mb=cg / mb,
                beats=len(n),
            )
        )
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--size-mib", type=int, default=1)
    ap.add_argument("--out", default="")
    ap.add_argument("--json", action="store_true")
    ap.add_argument(
        "--sweep", default="1024,2048,4096,8192,16384,32768,65536,131072,262144"
    )
    args = ap.parse_args()
    sweep = [int(x) for x in args.sweep.split(",") if x.strip()]
    rows = run(args.size_mib, sweep)

    if args.json:
        txt = json.dumps(dict(size_mib=args.size_mib, rows=rows), indent=2)
    else:
        txt = (
            "BTT(B)  naive_row_bank  col_row_bank  naive/MB  col/MB  "
            "naive_shared  col_shared  col_vs_naive\n"
        )
        for r in rows:
            ns = r["naive_shared_commands"] / max(1, r["naive_commands"])
            cs = r["column_shared_commands"] / max(1, r["column_commands"])
            txt += (
                f"{r['btt']:7d}  {r['naive_global_transitions']:14d}  "
                f"{r['column_global_transitions']:12d}  "
                f"{r['naive_per_mb']:8.1f}  {r['column_per_mb']:6.1f}  "
                f"{ns:12.1%}  {cs:10.1%}  "
                f"{r['naive_global_transitions'] / max(1, r['column_global_transitions']):5.2f}x\n"
            )
    print(txt, end="")
    if args.out:
        with open(args.out, "w", encoding="utf-8") as f:
            f.write(
                txt
                if not args.json
                else json.dumps(dict(size_mib=args.size_mib, rows=rows), indent=2)
            )


if __name__ == "__main__":
    main()
