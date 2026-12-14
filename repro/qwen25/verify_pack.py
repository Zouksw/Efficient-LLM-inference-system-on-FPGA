#!/usr/bin/env python3
"""Verify an AWQ_MACRO pack against its manifest.

Checks the invariants that matter for the HLS kernel:
  * file size == manifest total_bytes
  * tensor offsets are contiguous and cover the file
  * macros == ceil(out/8) * ceil(in/gs) and nbytes == macros * 288
  * every tensor is inside the file
  * fp16 embedding size matches the declared shape

Usage:
  python verify_pack.py <pack.bin> <pack.bin.json>
"""

import json
import math
import os
import struct
import sys

MACRO_BYTES = 288


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    bin_path, man_path = sys.argv[1], sys.argv[2]
    with open(man_path, "r", encoding="utf-8") as f:
        man = json.load(f)

    errors = []
    warnings = []
    if man.get("format") != "AWQ_MACRO":
        errors.append(f"format={man.get('format')!r}, want 'AWQ_MACRO'")
    if man.get("version") != 1:
        errors.append(f"version={man.get('version')!r}, want 1")
    if man.get("macro_bytes") != MACRO_BYTES:
        errors.append(f"macro_bytes={man.get('macro_bytes')}, want {MACRO_BYTES}")

    gs = man.get("gs")
    total_bytes = man.get("total_bytes")
    size = os.path.getsize(bin_path)
    if size != total_bytes:
        errors.append(f"file size {size:,} != total_bytes {total_bytes:,}")

    tensors = man.get("tensors", [])
    if not tensors:
        errors.append("manifest has no tensors")

    ordered = sorted(tensors, key=lambda t: t.get("offset", -1))
    expected_off = 0
    sum_bytes = 0
    for i, t in enumerate(ordered):
        name = t.get("name", f"#{i}")
        out_f = t.get("out_features")
        in_f = t.get("in_features")
        tgs = t.get("gs")
        macros = t.get("macros")
        nbytes = t.get("nbytes")
        off = t.get("offset")
        for key in ("out_features", "in_features", "gs", "macros", "nbytes", "offset"):
            if not isinstance(t.get(key), int):
                errors.append(f"{name}: {key} is not an int ({t.get(key)!r})")
        if not all(
            isinstance(t.get(k), int)
            for k in ("out_features", "in_features", "gs", "macros", "nbytes", "offset")
        ):
            continue
        if tgs != gs:
            errors.append(f"{name}: gs={tgs}, manifest gs={gs}")
        if in_f % tgs != 0:
            errors.append(f"{name}: in_features {in_f} not divisible by gs {tgs}")
        want_macros = ((out_f + 7) // 8) * ((in_f + tgs - 1) // tgs)
        if macros != want_macros:
            errors.append(f"{name}: macros={macros}, want {want_macros}")
        if nbytes != macros * MACRO_BYTES:
            errors.append(f"{name}: nbytes={nbytes}, want {macros * MACRO_BYTES}")
        if off != expected_off:
            errors.append(f"{name}: offset={off}, want {expected_off}")
        if off < 0 or off + nbytes > size:
            errors.append(f"{name}: [{off}, {off + nbytes}) outside file of {size}")
        expected_off = off + nbytes
        sum_bytes += nbytes

    if sum_bytes != total_bytes:
        errors.append(f"sum(nbytes)={sum_bytes:,} != total_bytes {total_bytes:,}")
    if expected_off != size:
        errors.append(f"coverage ends at {expected_off:,}, file is {size:,}")

    emb = man.get("embed_tokens", {})
    shape = emb.get("shape")
    if shape:
        want_emb = shape[0] * shape[1] * 2
        if emb.get("bytes_fp16") != want_emb:
            errors.append(
                f"embed bytes {emb.get('bytes_fp16'):,} != {want_emb:,} for shape {shape}"
            )

    for t in ordered:
        max_e = t.get("max_abs_err")
        mean_e = t.get("mean_abs_err")
        if not isinstance(max_e, (int, float)) or not math.isfinite(max_e):
            errors.append(f"{t.get('name')}: bad max_abs_err {max_e!r}")
        if (
            not isinstance(mean_e, (int, float))
            or not math.isfinite(mean_e)
            or mean_e < 0
        ):
            errors.append(f"{t.get('name')}: bad mean_abs_err {mean_e!r}")

    # A cheap sanity check: the first and last macro must not be all zero.
    with open(bin_path, "rb") as f:
        f.seek(0)
        head = f.read(MACRO_BYTES)
        f.seek(max(0, size - MACRO_BYTES))
        tail = f.read(MACRO_BYTES)
    if not any(head):
        warnings.append("first macro is all zero")
    if not any(tail):
        warnings.append("last macro is all zero")

    print(f"pack: {bin_path}")
    print(f"size: {size:,} bytes")
    print(f"tensors: {len(tensors)}")
    print(f"macro stream: {total_bytes:,} bytes ({total_bytes / 1e6:.2f} MB)")
    if shape:
        print(
            f"fp16 embedding: {emb['bytes_fp16']:,} bytes ({emb['bytes_fp16'] / 1e6:.2f} MB)"
        )
        print(
            f"total footprint: {total_bytes + emb['bytes_fp16']:,} bytes "
            f"({(total_bytes + emb['bytes_fp16']) / 1e6:.2f} MB)"
        )
    for w in warnings:
        print(f"WARN: {w}")
    for e in errors:
        print(f"FAIL: {e}")
    print("OK" if not errors else "FAILED")
    return 0 if not errors else 1


if __name__ == "__main__":
    sys.exit(main())
