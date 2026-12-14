#!/usr/bin/env python3
"""Independent reference model for hb_cmd_split + hb_ddr_model.

Re-implements the address walk and the DDR statistics of SPEC.md sections 1
and 3 without sharing code with the RTL, then compares every MEM line produced
by tb_mem.sv.  Exits non-zero on any mismatch.

Reading of the spec (stated because it is the one ambiguous point):

  * total_bytes is the span of the whole four-port matrix region and the number
    of command groups is ceil(total_bytes/btt) for both modes, so every case
    fully covers the matrix even when btt does not divide it (12/20/24 KiB).
    The aligned base advances by btt; the naive base advances by btt/4 and the
    four ports sit at p*port_stride, so the naive base only walks the first
    quarter.  This is the only reading that sweeps "a 1 MiB matrix" in both
    modes (and it matches addr_model.py, whose naive loop runs over size/4).
  * a beat is 16 bytes; a burst holds at most 4096 bytes (256 beats).

Usage:
  uv run --python 3.12 --no-project python ref_addr.py [--log PATH] [--show]
"""

import argparse
import re
import sys
from pathlib import Path

BASE_ADDR = 0x1000_0000
TOTAL_BYTES = 1 << 20
PORT_STRIDE = 0x0004_0000
BEAT_BYTES = 16
MAX_BURST = 4096
SWEEP = [
    1024,
    2048,
    4096,
    8192,
    12288,
    16384,
    20480,
    24576,
    32768,
    65536,
    131072,
    262144,
]
DEFAULT_LOG = (
    Path(__file__).resolve().parents[3]
    / "build"
    / "repro"
    / "hummingbird"
    / "mem"
    / "mem_sim.log"
)

MEM_RE = re.compile(r"^MEM,(\d+),(\d+),(\d+),(\d+),(\d+),(\d+)$")


def decode(addr):
    """Row[31:16] | Bank[16:14] | Col[14:7] | BG[7:6] | Col[6:3] | Byte[3:0]."""
    row = (addr >> 16) & 0xFFFF
    bank = (addr >> 14) & 0x7
    return (row, bank)


def model(btt, naive):
    per_port = btt // 4
    stride = PORT_STRIDE if naive else per_port
    advance = per_port if naive else btt
    groups = (TOTAL_BYTES + btt - 1) // btt
    n_bursts = (per_port + MAX_BURST - 1) // MAX_BURST

    beats = 0
    changes = 0
    commands = 0
    shared = 0
    prev = [None] * 4

    for g in range(groups):
        base = BASE_ADDR + g * advance
        for b in range(n_bursts):
            off = b * MAX_BURST
            nbytes = min(MAX_BURST, per_port - off)
            nbeats = nbytes // BEAT_BYTES
            first = []
            for p in range(4):
                start = base + p * stride + off
                for j in range(nbeats):
                    key = decode(start + j * BEAT_BYTES)
                    if prev[p] is not None and key != prev[p]:
                        changes += 1
                    prev[p] = key
                    if j == 0:
                        first.append(key)
                beats += nbeats
            commands += 1
            if len(set(first)) == 1:
                shared += 1

    assert groups * (btt // BEAT_BYTES) == beats
    assert groups * btt >= TOTAL_BYTES, (btt, naive, beats)
    assert (groups - 1) * btt < TOTAL_BYTES, (btt, naive, beats)
    return beats, changes, commands, shared


def expected_rows():
    rows = {}
    for nv in (0, 1):
        for btt in SWEEP:
            rows[(btt, nv)] = model(btt, bool(nv))
    return rows


def parse_log(path):
    got = {}
    done = False
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = line.strip()
        if line == "MEM_DONE":
            done = True
            continue
        m = MEM_RE.match(line)
        if not m:
            continue
        btt, nv, beats, changes, commands, shared = (int(x) for x in m.groups())
        got[(btt, nv)] = (beats, changes, commands, shared)
    return got, done


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--log", type=Path, default=DEFAULT_LOG)
    ap.add_argument(
        "--show", action="store_true", help="print the expected table as well"
    )
    args = ap.parse_args()

    exp = expected_rows()
    if args.show:
        for (btt, nv), (beats, changes, commands, shared) in sorted(exp.items()):
            print(f"MEM,{btt},{nv},{beats},{changes},{commands},{shared}")

    log = args.log
    if not log.is_file():
        print(f"REF_ADDR: FAIL cannot read simulator log {log}", file=sys.stderr)
        return 2

    got, saw_done = parse_log(log)
    failures = []
    if not saw_done:
        failures.append("MEM_DONE marker missing (simulation did not finish)")

    for key in sorted(exp):
        btt, nv = key
        if key not in got:
            failures.append(f"btt={btt} naive={nv}: missing MEM line")
            continue
        if got[key] != exp[key]:
            failures.append(f"btt={btt} naive={nv}: sim={got[key]} ref={exp[key]}")

    extra = sorted(set(got) - set(exp))
    for key in extra:
        failures.append(f"btt={key[0]} naive={key[1]}: unexpected MEM line")

    for btt, nv in sorted(exp):
        if (btt, nv) in got:
            e = exp[(btt, nv)]
            g = got[(btt, nv)]
            mark = "ok " if e == g else "BAD"
            print(
                f"{mark} btt={btt:6d} naive={nv} "
                f"beats={g[0]:6d} changes={g[1]:5d} "
                f"commands={g[2]:5d} shared={g[3]:5d}"
            )

    if failures:
        print(f"REF_ADDR: FAIL ({len(failures)} problem(s))", file=sys.stderr)
        for f in failures:
            print("  " + f, file=sys.stderr)
        return 1

    print(f"REF_ADDR: OK {len(exp)} cases match {log}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
